use super::*;
use crate::{
    items::item,
    storage::Stack,
    world::{
        Position, address,
        target::{Hit, touches},
    },
};

pub(super) struct Turn<'a> {
    pub world: &'a mut World,
    pub drops: &'a mut Drops,
    pub now: i64,
    pub positions: Vec<Position>,
    pub changes: Vec<(Key, Value)>,
}

pub(super) struct Mine {
    pub uid: String,
    pub hit: Hit,
    slot: u8,
    tool: u16,
    end: i64,
}

impl Player {
    pub(super) fn result(&mut self, uid: String, outcome: Result<(), &str>) {
        let reply = json!({"t":"result","uid":uid,"ok":outcome.is_ok(),"reason":outcome.err().unwrap_or("")});
        self.replies.push(reply.clone());
        self.state.results.push_back((uid, reply));
        if self.state.results.len() > 64 {
            self.state.results.pop_front();
        }
    }

    pub(super) fn cancel(&mut self, reason: &str) {
        if let Some(task) = self.mining.take() {
            self.result(task.uid, Err(reason));
        }
    }

    pub(super) fn action(&mut self, t: &mut Turn, uid: String, kind: &str, a: &Value) {
        if let Some((_, reply)) = self.state.results.iter().find(|(k, _)| *k == uid) {
            self.replies.push(reply.clone());
            return;
        }
        if self.mining.as_ref().is_some_and(|m| m.uid == uid) {
            return;
        }
        if kind == "cancel" {
            if self.mining.as_ref().is_some_and(|m| m.uid == a["target"]) {
                self.cancel("")
            }
            self.result(uid, Ok(()));
            return;
        }
        let outcome = if self.state.pain_until > t.now
            && matches!(
                kind,
                "build" | "mine" | "pickup" | "drop" | "eat" | "collect" | "harvest"
            ) {
            Err("Deine Hand schmerzt noch.")
        } else if matches!(kind, "use" | "craft" | "withdraw" | "cancel_job") {
            self.workshop(t, kind, a)
        } else if kind == "collect" {
            self.collect_stone(t, a)
        } else if matches!(kind, "build" | "mine") {
            self.block_action(t, &uid, kind, a)
        } else {
            self.inventory_action(t.world, t.drops, kind, a, t.now)
        };
        if self.mining.as_ref().is_none_or(|m| m.uid != uid) {
            self.result(uid, outcome)
        }
    }

    pub(super) fn aimed(&self, world: &World) -> Option<Hit> {
        if !self.clock.keys.active {
            return None;
        }
        let hit = world.target(&self.body)?;
        self.known
            .contains_key(&address(hit.cell)?.0)
            .then_some(hit)
    }

    fn block_action(
        &mut self,
        t: &mut Turn,
        uid: &str,
        kind: &str,
        a: &Value,
    ) -> Result<(), &'static str> {
        if self.mining.is_some() {
            return Err("Der Abbau läuft bereits.");
        }
        if a["rev"] != self.state.inv_rev {
            return Err("Inventar wurde inzwischen geändert.");
        }
        let cell: Cell =
            serde_json::from_value(a["cell"].clone()).map_err(|_| "Kein gültiges Ziel.")?;
        let Some(hit) = self.aimed(t.world).filter(|h| {
            h.cell == cell
                && h.block == a["block"]
                && match &h.object {
                    Some(obj) => a["target"] == obj.id && a["part"] == obj.part,
                    None => a.get("target").is_none(),
                }
        }) else {
            if let Some((at, _)) = address(cell)
                && let Some(rev) = self.known.get_mut(&at)
            {
                *rev = 0;
            }
            return Err("Ziel hat sich geändert.");
        };
        if kind == "build" {
            let turn = a["turn"]
                .as_u64()
                .filter(|n| *n < 4)
                .ok_or("Ungültige Ausrichtung.")?;
            if self.state.hand() == CATALOG.ids["workbench"] && hit.object.is_none() {
                return self.place_bench(t, hit, turn as usize);
            }
            if turn != self.body.turn() {
                return Err("Ausrichtung hat sich geändert.");
            }
            if hit.object.is_some() {
                return Err("Der Platz ist belegt.");
            }
            if self.state.hand() == CATALOG.ids["beech_seed"] {
                return self.plant(t, hit, 0);
            }
            return self.place(t, hit);
        }
        let tool = self.state.hand();
        let duration = if let Some(obj) = &hit.object {
            self.cutting_time(t, obj, tool)?
        } else {
            let duration = item(hit.block).ok_or("Unbekannter Block.")?.break_ms;
            if duration == 0 || hit.cell[1] < 1 {
                return Err("Grundgestein ist unzerstörbar.");
            }
            if hit.block == CATALOG.ids["rock"] && tool != CATALOG.ids["pick"] {
                if tool == 0 {
                    self.injure(t.now)
                }
                return Err("Für Fels brauchst du eine Spitzhacke.");
            }
            duration
        };
        self.mining = Some(Mine {
            uid: uid.into(),
            hit,
            slot: self.state.selected,
            tool,
            end: t.now + i64::from(duration),
        });
        self.peer
            .send(json!({"t":"progress","uid":uid,"duration":duration}));
        Ok(())
    }

    pub(super) fn injure(&mut self, now: i64) {
        self.state.pain_until = now + CATALOG.timing.hand_lock_ms;
        self.peer
            .send(json!({"t":"hurt","remaining":CATALOG.timing.hand_lock_ms}));
    }

    fn place(&mut self, t: &mut Turn, hit: Hit) -> Result<(), &'static str> {
        let id = self.state.hand();
        if !item(id).is_some_and(|i| i.block && i.place) {
            return Err("Wähle einen Baublock.");
        }
        let c = hit.before;
        let [x, y, z] = c;
        if y <= 0
            || y >= CATALOG.world.height as i32 - 1
            || !address(c).is_some_and(|(key, _)| self.known.contains_key(&key))
            || !t
                .world
                .get(c)
                .is_some_and(|b| b == 0 || b == CATALOG.ids["water"])
            || t.world.occupied(c)
            || t.world.get([x, y - 1, z]) == Some(CATALOG.ids["workbench"])
        {
            return Err("Der Platz ist belegt.");
        }
        if t.positions.iter().any(|&p| touches(p, c)) {
            return Err("Hier steht jemand.");
        }
        if !t.world.change(c, id, &mut t.changes) {
            return Err("Platz hat sich geändert.");
        }
        let under = [x, y - 1, z];
        if t.world.get(under) == Some(CATALOG.ids["grass"]) {
            t.world.change(under, CATALOG.ids["soil"], &mut t.changes);
        }
        self.state.take(self.state.selected.into(), 1);
        self.state.inv_rev += 1;
        Ok(())
    }

    pub(super) fn finish_mine(&mut self, t: &mut Turn) {
        let Some(m) = &self.mining else { return };
        if m.slot != self.state.selected
            || m.tool != self.state.hand()
            || t.now - self.last_input > 750
            || self.aimed(t.world).as_ref() != Some(&m.hit)
        {
            self.cancel("");
            return;
        }
        if t.now < m.end {
            return;
        }
        let m = self.mining.take().unwrap();
        if let Some(obj) = m.hit.object {
            let outcome = self.cut(t, &obj);
            self.result(m.uid, outcome);
            return;
        }
        if m.hit.block == CATALOG.ids["workbench"] {
            self.result(m.uid, t.remove_bench(m.hit.cell));
            return;
        }
        let [x, y, z] = m.hit.cell;
        if t.world.occupied([x, y + 1, z]) || !t.world.change(m.hit.cell, 0, &mut t.changes) {
            self.result(m.uid, Err("Der Block ist belegt."));
            return;
        }
        let stack = Stack {
            id: item(m.hit.block)
                .and_then(|i| i.drop)
                .unwrap_or(m.hit.block),
            n: 1,
        };
        t.world.spawn_drop(
            t.drops,
            [f64::from(x) + 0.5, f64::from(y) + 0.45, f64::from(z) + 0.5],
            stack,
            t.now,
        );
        self.result(m.uid, Ok(()));
    }
}

impl Body {
    pub fn turn(&self) -> u64 {
        (self.yaw / std::f64::consts::FRAC_PI_2 + 0.5)
            .floor()
            .rem_euclid(4.) as u64
    }
}
