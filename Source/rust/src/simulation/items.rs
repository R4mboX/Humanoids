use super::*;
use crate::{
    items::{Drops, Loose, clear, distance, item},
    storage::Stack,
    world::{Position, stream::center},
};
use std::collections::HashMap;
use uuid::Uuid;

const MERGE_RADIUS: f64 = 2.0;

fn bucket(p: Position) -> [i32; 3] {
    p.map(|x| (x / MERGE_RADIUS).floor() as i32)
}

fn neighbors([x, y, z]: [i32; 3]) -> impl Iterator<Item = [i32; 3]> {
    (x - 1..=x + 1).flat_map(move |i| {
        (y - 1..=y + 1).flat_map(move |j| (z - 1..=z + 1).map(move |k| [i, j, k]))
    })
}

impl World {
    fn record_drop(&mut self, id: &str, item: Option<Loose>) {
        if let Some(stream) = &mut self.stream {
            stream.dirty.drops.insert(id.into(), item);
        }
    }

    pub fn spawn_drop(&mut self, drops: &mut Drops, p: Position, stack: Stack, now: i64) -> String {
        self.spawn_stack(drops, p, stack, now, false)
    }

    pub(super) fn spawn_stack(
        &mut self,
        drops: &mut Drops,
        p: Position,
        stack: Stack,
        now: i64,
        mined: bool,
    ) -> String {
        let id = Uuid::new_v4().to_string();
        let item = Loose {
            mined,
            merge_checked: false,
            p,
            stack,
            ready: None,
            velocity: 1.55,
            until: now + CATALOG.timing.drop_ms,
        };
        self.record_drop(&id, Some(item));
        drops.insert(id.clone(), item);
        id
    }

    pub(super) fn step_drops(&mut self, drops: &mut Drops, now: i64) {
        let mut landed = Vec::new();
        drops.retain(|id, d| {
            if d.until <= now {
                self.record_drop(id, None);
                return false;
            }
            if d.fall(self, now) {
                self.record_drop(id, Some(*d))
            }
            if d.mined && !d.merge_checked && d.available(now) && clear(self, d.p) {
                landed.push(id.clone());
            }
            true
        });
        if !landed.is_empty() {
            self.merge_drops(drops, landed, now);
        }
    }

    fn merge_drops(&mut self, drops: &mut Drops, landed: Vec<String>, now: i64) {
        // Only build the spatial index on landings. Bucket coordinates are
        // world-relative, including across chunk boundaries and negative axes.
        let mut bins: HashMap<_, Vec<String>> = HashMap::new();
        for (id, d) in drops.iter() {
            if d.mined
                && d.merge_checked
                && d.available(now)
                && item(d.stack.id).is_some_and(|def| d.stack.n < def.stack)
            {
                bins.entry((d.stack.id, bucket(d.p)))
                    .or_default()
                    .push(id.clone());
            }
        }
        for id in landed {
            let mut source = drops[&id];
            let limit = item(source.stack.id).unwrap().stack;
            let home = bucket(source.p);
            'search: for cell in neighbors(home) {
                let Some(candidates) = bins.get_mut(&(source.stack.id, cell)) else {
                    continue;
                };
                let mut n = 0;
                while n < candidates.len() {
                    let key = &candidates[n];
                    let dest = drops.get_mut(key).unwrap();
                    if distance(source.p, dest.p) > MERGE_RADIUS || !dest.clear_path(source.p, self)
                    {
                        n += 1;
                        continue;
                    }
                    let moved = source.stack.n.min(limit - dest.stack.n);
                    dest.stack.n += moved;
                    source.stack.n -= moved;
                    dest.until = dest.until.max(source.until);
                    self.record_drop(key, Some(*dest));
                    if dest.stack.n == limit {
                        candidates.swap_remove(n);
                    }
                    if source.stack.n == 0 {
                        break 'search;
                    }
                }
            }
            if source.stack.n == 0 {
                drops.remove(&id);
                self.record_drop(&id, None);
            } else {
                if source.stack.n != drops[&id].stack.n {
                    self.record_drop(&id, Some(source));
                }
                source.merge_checked = true;
                *drops.get_mut(&id).unwrap() = source;
                if source.stack.n < limit {
                    bins.entry((source.stack.id, home)).or_default().push(id);
                }
            }
        }
    }
}

impl Player {
    pub(super) fn publish(&mut self) {
        if !self.ready {
            return;
        }
        let state = &self.state;
        if self.sent_rev != Some(state.inv_rev) {
            self.peer.send(
                json!({"t":"inventory","quests":state.quests,"researched":state.researched,"now":now_ms(),"xp":state.xp,"mining_xp":state.mining_xp,
                "fishing_level":state.fishing_level,"fishing_xp":state.fishing_xp,"armor":state.armor(),"rev":state.inv_rev,"selected":state.selected,
                "slots":state.slots,"gear":state.gear,"jobs":state.jobs}),
            );
            self.sent_rev = Some(state.inv_rev);
        }
        for reply in self.replies.drain(..) {
            self.peer.send(reply)
        }
    }

    pub(super) fn local_drops(&self, drops: &Drops, now: i64) -> Vec<Value> {
        let mut list: Vec<_> = drops
            .iter()
            .filter_map(|(id, d)| {
                let range = distance(d.p, self.body.p);
                (range < 40. && self.known.contains_key(&center(d.p))).then_some((range, id, d))
            })
            .collect();
        list.sort_by(|a, b| a.0.total_cmp(&b.0));
        list.into_iter()
            .take(128)
            .map(|(_, id, d)| json!({"id":id,"p":d.p,"stack":d.stack,"ready":d.available(now)}))
            .collect()
    }

    fn collect(&mut self, world: &mut World, drops: &mut Drops, id: &str) -> bool {
        let Some(mut d) = drops.get(id).copied() else {
            return false;
        };
        let left = self.state.pickup(d.stack);
        if left == d.stack.n {
            return false;
        }
        self.replies
            .push(json!({"t":"picked","id":id,"player":self.owner,"p":d.p}));
        drops.remove(id);
        world.record_drop(id, None);
        if left > 0 {
            // The flight animation owns the old ID. Keep the remainder on the
            // ground under a fresh ID without resetting its age or pickup delay.
            d.stack.n = left;
            let rest = Uuid::new_v4().to_string();
            world.record_drop(&rest, Some(d));
            drops.insert(rest, d);
        }
        true
    }

    pub(super) fn nearby(&mut self, world: &mut World, drops: &mut Drops, now: i64) {
        if !self.state.death.is_empty() || now < self.pickup_after {
            return;
        }
        let target = drops
            .iter()
            .find(|(_, d)| {
                d.available(now)
                    && distance(d.p, self.body.p) < 1.9
                    && self.known.contains_key(&center(d.p))
                    && d.visible(&self.body, world)
                    && self.state.room(Stack { n: 1, ..d.stack })
            })
            .map(|(id, _)| id.clone());
        if let Some(id) = target
            && self.collect(world, drops, &id)
        {
            self.state.inv_rev += 1;
        }
    }

    pub(super) fn inventory_action(
        &mut self,
        world: &mut World,
        drops: &mut Drops,
        kind: &str,
        a: &Value,
        now: i64,
    ) -> Result<(), &'static str> {
        if a["rev"] != self.state.inv_rev {
            return Err("Inventar wurde inzwischen geändert.");
        }
        let number = |key: &str| {
            a[key]
                .as_u64()
                .and_then(|n| u16::try_from(n).ok())
                .ok_or("Ungültige Menge oder Platznummer.")
        };
        let index = |k: &str| number(k).map(usize::from);
        let ok = match kind {
            "equip" | "equip_all" => {
                let remove = a["remove"]
                    .as_bool()
                    .ok_or("Ungültige Ausrüstungsaktion.")?;
                if kind == "equip_all" {
                    self.state.equip_all(remove)
                } else {
                    self.state.equip(index("slot")?, index("place")?, remove)
                }
            }
            "select" => {
                let slot = number("slot")?;
                if slot > u16::from(CATALOG.inventory.empty_hand) {
                    return Err("Ungültiger Schnellplatz.");
                }
                self.state.selected = slot as u8;
                true
            }
            "move" => self
                .state
                .rearrange(index("from")?, index("to")?, number("count")?),
            "shift" => self.state.shift(index("from")?),
            "drop" => {
                let slot = index("slot")?;
                let [x, y, z] = self.body.p;
                // Looking down must not put a discarded stack back in pickup range.
                let (dx, dz) = (-self.body.yaw.sin(), -self.body.yaw.cos());
                let p = [x + dx * 2.1, y + 0.4, z + dz * 2.1];
                if !self.known.contains_key(&center(p))
                    || !(1..=21).all(|n| {
                        let k = f64::from(n) * 0.1;
                        clear(world, [x + dx * k, y + 0.4, z + dz * k])
                    })
                {
                    return Err("Kein Platz zum Ablegen.");
                }
                let stack = self
                    .state
                    .take(slot, number("count")?)
                    .ok_or("Der Platz ist leer.")?;
                world.spawn_drop(drops, p, stack, now);
                self.pickup_after = now + 1500;
                true
            }
            "pickup" => {
                let target = a["target"].as_str().ok_or("Kein Gegenstand ausgewählt.")?;
                let aimed = drops
                    .iter()
                    .filter(|(_, d)| d.available(now) && self.known.contains_key(&center(d.p)))
                    .filter_map(|(id, d)| Some((d.aim(&self.body)?, id, d)))
                    .filter(|(_, _, d)| d.visible(&self.body, world))
                    .min_by(|a, b| a.0.total_cmp(&b.0));
                if !aimed.is_some_and(|(_, id, _)| id == target) {
                    return Err("Gegenstand nicht erreichbar.");
                }
                if !self.collect(world, drops, target) {
                    return Err("Inventar voll.");
                }
                true
            }
            _ => return Err("Unbekannte Aktion."),
        };
        if !ok {
            return Err("Kein passender Platz im Inventar.");
        }
        self.state.inv_rev += 1;
        Ok(())
    }
}

impl Game {
    /// Notify nearby observers after the save. The collector already receives
    /// the ordered confirmation alongside their inventory revision.
    pub(super) fn share_pickups(&mut self) {
        let events: Vec<_> = self
            .players
            .values()
            .flat_map(|player| {
                player
                    .replies
                    .iter()
                    .filter(|m| m["t"] == "picked")
                    .map(|m| (player.body.p, m.clone()))
            })
            .collect();
        for (pos, message) in events {
            for other in self.players.values_mut() {
                if other.ready
                    && message["player"] != other.owner
                    && distance(other.body.p, pos) < 40.
                    && other.known.contains_key(&center(pos))
                    && other.peer.ordered.capacity() > 5
                {
                    other.peer.send(message.clone());
                }
            }
        }
    }
}
