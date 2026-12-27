use super::*;
use crate::world::stream::{self, CACHE_LIMIT, FIRST};
use std::collections::BTreeSet;

impl Player {
    fn queue(&mut self, packet: Packet, stats: &Stats) -> bool {
        if self.peer.bulk.try_send(packet).is_err() {
            stats.deferred.fetch_add(1, Relaxed);
            return false;
        }
        let size = self.peer.bulk.max_capacity() - self.peer.bulk.capacity();
        stats.queue_max.fetch_max(size as u64, Relaxed);
        true
    }

    fn send_part(&mut self, world: &World, stats: &Stats) {
        let remove: Vec<_> = self
            .known
            .keys()
            .copied()
            .filter(|key| !self.view.contains(key))
            .collect();
        for at in remove {
            if !self.queue(
                Packet::Json(json!({"t":"forget","at":at,"world":world.id})),
                stats,
            ) {
                return;
            }
            self.known.remove(&at);
        }
        let mut budget = 2;
        for i in 0..self.view.len() {
            let at = self.view[i];
            let Some(chunk) = world.chunks.get(&at) else {
                continue;
            };
            if self.known.get(&at) == Some(&chunk.rev) {
                continue;
            }
            if self.peer.bulk.capacity() == 0 {
                stats.deferred.fetch_add(1, Relaxed);
                break;
            }
            if !self.queue(
                Packet::Terrain {
                    world: world.id.clone(),
                    at,
                    rev: chunk.rev,
                    blocks: chunk.blocks.clone(),
                    current: chunk.current,
                    objects: chunk.objects.clone(),
                },
                stats,
            ) {
                break;
            }
            self.known.insert(at, chunk.rev);
            budget -= 1;
            if budget == 0 {
                break;
            }
        }
    }

    // A missing delta or full queue leaves the old revision in known. The next
    // pass replaces it with a complete snapshot, ordered after any older parts.
    pub(super) fn delta(&mut self, at: Key, message: &Value, stats: &Stats) {
        let Some(&known) = self.known.get(&at) else {
            return;
        };
        let revision = message["rev"].as_u64().unwrap();
        if known + 1 == revision && self.queue(Packet::Json(message.clone()), stats) {
            self.known.insert(at, revision);
        }
    }
}

impl Game {
    pub(super) fn landscape(&mut self, stats: &Stats) {
        let Some(world) = self.world.as_mut() else {
            return;
        };
        let limit = (CACHE_LIMIT - FIRST) / self.players.len().max(1);
        let mut demand = BTreeMap::new();
        for player in self.players.values_mut() {
            if player.state.needs_ship || player.pending_respawn.is_some() {
                if let Some(keys) = player.landing_area(world) {
                    for key in keys {
                        demand.insert(key, (-2, 0));
                    }
                }
                if player.state.needs_ship {
                    continue;
                }
            }
            let center = stream::center(player.body.p);
            let r = if player.ready { player.radius } else { 1 };
            let sector = (player.body.yaw * 8.).round() as i32;
            let plan = (center, r, limit, sector);
            if Some(plan) != player.plan {
                player.view = stream::around(center, r, player.body.yaw, limit);
                player.plan = Some(plan);
            }
            for &at in &player.view {
                let score = stream::priority(center, at, player.body.yaw);
                let best = demand.entry(at).or_insert(score);
                *best = (*best).min(score);
            }
        }
        // The spawn neighborhood must be ready even if everyone is far away.
        if !self.players.is_empty() && world.stream.is_some() {
            for at in stream::around(stream::center(world.spawn), 1, 0., FIRST) {
                demand.insert(at, (-1, 0));
            }
        }
        if let Some(worker) = &mut world.stream {
            let wanted: BTreeSet<_> = demand.keys().copied().collect();
            let mut order: Vec<_> = demand
                .keys()
                .copied()
                .filter(|at| !world.chunks.contains_key(at))
                .collect();
            order.sort_by_key(|key| demand[key]);
            match worker.update(&mut world.chunks, &world.ships, self.tick, &wanted, &order) {
                Ok(n) => stats.jobs.store(n as u64, Relaxed),
                Err(err) => {
                    stats.fail(err);
                    return;
                }
            }
        }
        stats.chunks.store(world.chunks.len() as u64, Relaxed);
        for player in self.players.values_mut() {
            if !player.state.needs_ship {
                player.send_ships(world);
                player.send_part(world, stats);
            }
        }
    }
}

pub(super) fn entry_loaded(p: &Player) -> bool {
    p.known.len() >= FIRST
        && p.view
            .iter()
            .take(FIRST)
            .all(|key| p.known.get(key).is_some_and(|&n| n > 0))
}
