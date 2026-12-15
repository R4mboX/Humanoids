use super::*;
use crate::{
    items::{Drops, Loose, clear, distance},
    storage::Stack,
    world::{Position, stream::center},
};
use uuid::Uuid;

impl World {
    fn record_drop(&mut self, id: &str, item: Option<Loose>) {
        if let Some(stream) = &mut self.stream {
            stream.dirty.drops.insert(id.into(), item);
        }
    }

    pub fn spawn_drop(&mut self, drops: &mut Drops, p: Position, stack: Stack, now: i64) -> String {
        let id = Uuid::new_v4().to_string();
        let item = Loose {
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
        drops.retain(|id, d| {
            if d.until <= now {
                self.record_drop(id, None);
                return false;
            }
            if d.fall(self, now) {
                self.record_drop(id, Some(*d))
            }
            true
        });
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
                json!({"t":"inventory","now":now_ms(),"xp":state.xp,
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
        let Some(d) = drops.get(id) else { return false };
        if !self.state.give(d.stack) {
            return false;
        }
        self.replies
            .push(json!({"t":"picked","id":id,"player":self.owner,"p":d.p}));
        drops.remove(id);
        world.record_drop(id, None);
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
                    && self.state.room(d.stack)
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
