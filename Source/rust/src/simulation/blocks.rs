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
    pub messages: Vec<Value>,
    pub positions: Vec<Position>,
    pub changes: Vec<(Key, Value)>,
}

pub(super) enum Work {
    Break(Hit),
    Eat(u8),
}

pub(super) struct Task {
    pub uid: String,
    pub work: Work,
    slot: u8,
    tool: u16,
    due: i64,
    interval: i64,
    hits: u16,
    required: u16,
    contacted: bool,
}

#[derive(Deserialize)]
struct Stroke {
    duration: i64,
    contact: f64,
}

static STROKES: std::sync::LazyLock<BTreeMap<u16, Stroke>> = std::sync::LazyLock::new(|| {
    serde_json::from_str(include_str!("../../../contracts/grips.json")).expect("Schlagrhythmus")
});

impl Task {
    pub(super) fn contact(&mut self, uid: &str, strike: u16) {
        if self.uid == uid && self.hits < self.required && strike == self.hits + 1 {
            self.contacted = true;
        }
    }

    fn progress(&self) -> Value {
        json!({"t":"progress","uid":self.uid,"duration":self.interval,"hits":self.hits,"required":self.required})
    }

    pub(super) fn valid(&self, player: &Player, world: &World) -> bool {
        self.slot == player.state.selected
            && self.tool == player.state.hand()
            && match &self.work {
                Work::Break(hit) => player.aimed(world).is_some_and(|aim| {
                    aim.cell == hit.cell && aim.block == hit.block && aim.object == hit.object
                }),
                Work::Eat(_) => {
                    player.clock.keys.active && player.state.food < 100 && player.bench.is_none()
                }
            }
    }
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
        if let Some(task) = self.task.take() {
            self.result(task.uid, Err(reason));
        }
    }

    pub(super) fn action(&mut self, t: &mut Turn, uid: String, kind: &str, a: &Value) {
        if let Some((_, reply)) = self.state.results.iter().find(|(k, _)| *k == uid) {
            self.replies.push(reply.clone());
            return;
        }
        if self.task.as_ref().is_some_and(|m| m.uid == uid) {
            return;
        }
        if let Some((id, _)) = &self.pending_respawn {
            if id != &uid {
                self.result(uid, Err("Dein Schiff wird bereits geladen."));
            }
            return;
        }
        if kind == "open_pod" || (self.in_pod() && kind != "reset") {
            let outcome = if kind == "open_pod" {
                self.open_pod(t)
            } else {
                Err("Öffne zuerst deinen Kryopod.")
            };
            self.result(uid, outcome);
            return;
        }
        if self.fishing.locked() {
            if kind == "select" {
                self.fishing = Default::default();
            } else {
                self.result(uid, Err("Beende zuerst das Angeln."));
                return;
            }
        }
        if kind == "cancel" {
            if self.task.as_ref().is_some_and(|m| m.uid == a["target"]) {
                self.cancel("")
            }
            self.result(uid, Ok(()));
            return;
        }
        let reason = match kind {
            "reset" if a["confirmed"] == true && a["rev"] == self.state.inv_rev => {
                Some(landing::Respawn::Reset {
                    rev: self.state.inv_rev,
                })
            }
            "reset" => {
                self.result(uid, Err("Zurücksetzen abgebrochen. Prüfe deinen Rucksack."));
                return;
            }
            "respawn" => Some(landing::Respawn::Death),
            _ => None,
        };
        if let Some(reason) = reason {
            self.pending_respawn = Some((uid, reason));
            return;
        }
        let outcome = if !self.state.death.is_empty() {
            Err("Steige zuerst wieder ein.")
        } else if self.state.pain_until > t.now
            && matches!(
                kind,
                "build" | "mine" | "pickup" | "drop" | "eat" | "collect" | "harvest"
            )
        {
            Err("Deine Hand schmerzt noch.")
        } else if matches!(
            kind,
            "research"
                | "use"
                | "craft"
                | "withdraw"
                | "cancel_job"
                | "ignite"
                | "extinguish"
                | "transfer"
        ) {
            self.workshop(t, kind, a)
        } else if kind == "eat" {
            self.eat(t, &uid, a)
        } else if kind == "harvest" {
            self.harvest(t, a)
        } else if kind == "collect" {
            self.collect_object(t, a)
        } else if matches!(kind, "build" | "mine") {
            self.block_action(t, &uid, kind, a)
        } else {
            self.inventory_action(t.world, t.drops, kind, a, t.now)
        };
        if outcome.is_ok()
            && matches!(
                kind,
                "collect" | "pickup" | "build" | "harvest" | "drop" | "mine" | "eat"
            )
        {
            self.gesture = (kind.into(), t.now);
        }
        if self.task.as_ref().is_none_or(|m| m.uid != uid) {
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

    fn eat(&mut self, t: &Turn, uid: &str, a: &Value) -> Result<(), &'static str> {
        let tool = self.state.hand();
        if self.task.is_some()
            || !self.clock.keys.active
            || self.bench.is_some()
            || self.state.inv_rev != a["rev"]
            || self.state.selected != a["slot"]
            || tool != a["item"]
        {
            return Err("Der Bissen wurde abgebrochen.");
        }
        if self.state.food >= 100 {
            return Err("Du bist satt.");
        }
        let food = item(tool)
            .and_then(|i| i.food)
            .ok_or("Wähle etwas Essbares.")?;
        self.begin(t.now, uid, Work::Eat(food), 0);
        Ok(())
    }

    fn begin(&mut self, now: i64, uid: &str, work: Work, required: u16) {
        let tool = self.state.hand();
        let (interval, delay) = match work {
            Work::Eat(_) => (
                i64::from(CATALOG.timing.eat_ms),
                i64::from(CATALOG.timing.eat_ms),
            ),
            Work::Break(_) => STROKES.get(&tool).map_or((330, 185), |s| {
                (s.duration, (s.duration as f64 * s.contact).round() as i64)
            }),
        };
        self.task = Some(Task {
            uid: uid.into(),
            work,
            slot: self.state.selected,
            tool,
            due: now + delay,
            interval,
            hits: 0,
            required,
            contacted: false,
        });
        self.peer.send(self.task.as_ref().unwrap().progress());
    }

    fn block_action(
        &mut self,
        t: &mut Turn,
        uid: &str,
        kind: &str,
        a: &Value,
    ) -> Result<(), &'static str> {
        if self.task.is_some() {
            return Err("Der Abbau läuft bereits.");
        }
        if kind == "mine" {
            // Pickups and XP also bump the revision. Only a change of hand
            // invalidates a swing. Older clients sent just the revision.
            let same_hand = match (a.get("slot"), a.get("item")) {
                (Some(slot), Some(item)) => {
                    *slot == self.state.selected && *item == self.state.hand()
                }
                (None, None) => a["rev"] == self.state.inv_rev,
                _ => false,
            };
            if !same_hand {
                return Err("");
            }
        } else if a["rev"] != self.state.inv_rev {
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
            // A lateral step can cross the ray between input and server tick.
            // Only resend terrain if the expected block actually changed.
            let retarget = kind == "mine";
            let changed_block =
                a.get("target").is_none() && t.world.get(cell).is_none_or(|id| id != a["block"]);
            if (!retarget || changed_block)
                && let Some((at, _)) = address(cell)
                && let Some(rev) = self.known.get_mut(&at)
            {
                *rev = 0;
            }
            // The same silent cancellation as an in-progress swing losing
            // its target. A held button retries with a fresh, validated ray.
            return Err(if retarget {
                ""
            } else {
                "Ziel hat sich geändert."
            });
        };
        if kind == "build" {
            let turn = a["turn"]
                .as_u64()
                .filter(|n| *n < 4)
                .ok_or("Ungültige Ausrichtung.")?;
            if [
                CATALOG.ids["workbench"],
                CATALOG.ids["campfire"],
                CATALOG.ids["hearth"],
                CATALOG.ids["kiln"],
                CATALOG.ids["mason"],
                CATALOG.ids["carpenter"],
            ]
            .contains(&self.state.hand())
                && hit.object.is_none()
            {
                return self.place_bench(t, hit, turn as usize);
            }
            if turn != self.body.turn() {
                return Err("Ausrichtung hat sich geändert.");
            }
            if hit.object.is_some() {
                return Err("Der Platz ist belegt.");
            }
            if self.state.hand() == CATALOG.ids["torch"] {
                return self.place_torch(t, hit);
            }
            if [CATALOG.ids["beech_seed"], CATALOG.ids["spruce_seed"]].contains(&self.state.hand())
            {
                return self.plant(t, hit, 0);
            }
            if let Some(c) = CATALOG.crops.iter().find(|c| self.state.hand() == c.seed) {
                return self.plant(t, hit, c.kind);
            }
            return self.place(t, hit);
        }
        let tool = self.state.hand();
        let required = if let Some(obj) = &hit.object {
            self.cutting_hits(t, obj, tool)?
        } else {
            let hits = &item(hit.block).ok_or("Unbekannter Block.")?.hits;
            if hits.is_empty() || hit.cell[1] < 1 {
                return Err("Grundgestein ist unzerstörbar.");
            }
            let Some(&required) = hits.get(&tool) else {
                if tool == 0 {
                    self.injure(t.now);
                }
                return Err(if hits.contains_key(&CATALOG.ids["shovel"]) {
                    "Benutze die Schaufel oder die leere Hand."
                } else if hits.contains_key(&0) {
                    "Benutze die Spitzhacke oder die leere Hand."
                } else {
                    "Hier brauchst du eine Spitzhacke."
                });
            };
            required
        };
        self.begin(t.now, uid, Work::Break(hit), required);
        Ok(())
    }

    pub(super) fn injure(&mut self, now: i64) {
        self.gesture = ("swing".to_string(), now);
        self.state.pain_until = now + CATALOG.timing.hand_lock_ms;
        self.peer
            .send(json!({"t":"hurt","remaining":CATALOG.timing.hand_lock_ms,"fresh":true}));
    }

    fn place_torch(&mut self, t: &mut Turn, hit: Hit) -> Result<(), &'static str> {
        let c = hit.before;
        let normal: Cell = std::array::from_fn(|i| c[i] - hit.cell[i]);
        let key = address(c).ok_or("Kein Platz für die Fackel.")?.0;
        if normal[1] < 0
            || c == hit.cell
            || hit.block == CATALOG.ids["workbench"]
            || !self.known.contains_key(&key)
            || t.world.get(c) != Some(0)
            || t.world.occupied(c)
        {
            return Err("Wähle die Oberseite oder eine freie Blockseite.");
        }
        let [x, y, z] = c.map(f64::from);
        let id = uuid::Uuid::new_v4().to_string();
        let pos = [
            x + 0.5 - 0.34 * f64::from(normal[0]),
            y + if normal[1] == 1 { 0.0 } else { 0.14 },
            z + 0.5 - 0.34 * f64::from(normal[2]),
        ];
        let value = json!({"id":id,"kind":8,"p":pos,"state":{"normal":normal,"support":hit.cell,"form":0,"size":1,"angle":0}});
        t.world.set_object(key, &id, Some(value), &mut t.changes);
        self.state.take(self.state.selected.into(), 1);
        self.state.inv_rev += 1;
        Ok(())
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

    pub(super) fn finish_task(&mut self, t: &mut Turn) {
        let Some(m) = &self.task else { return };
        if !m.valid(self, t.world) || t.now - self.last_input > 750 || self.peer.input.is_closed() {
            self.cancel("");
            return;
        }
        if t.now < m.due {
            return;
        }
        if let Work::Break(_) = m.work {
            if !m.contacted {
                return;
            }
            let task = self.task.as_mut().unwrap();
            task.contacted = false;
            task.hits += 1;
            self.peer.send(task.progress());
            if task.hits < task.required {
                // Keep the cadence independent of tick rounding, without banking missed swings.
                task.due = task.due.max(t.now - CATALOG.timing.step_ms as i64) + task.interval;
                self.gesture = ("mine".into(), t.now);
                return;
            }
        }
        let m = self.task.take().unwrap();
        let hit = match m.work {
            Work::Eat(points) => {
                if self.state.take(m.slot.into(), 1).is_none() {
                    self.result(m.uid, Err("Der Vorrat ist leer."));
                    return;
                }
                self.state.food = (self.state.food + points).min(100);
                self.body.starving = false;
                self.state.inv_rev += 1;
                self.result(m.uid, Ok(()));
                return;
            }
            Work::Break(hit) => hit,
        };
        if let Some(obj) = hit.object {
            let outcome = self.cut(t, &obj);
            self.result(m.uid, outcome);
            return;
        }
        if hit.block == CATALOG.ids["workbench"] {
            self.result(m.uid, t.remove_bench(hit.cell));
            return;
        }
        let [x, y, z] = hit.cell;
        // The support can be across a chunk boundary from its wall torch.
        for cell in [
            [x + 1, y, z],
            [x - 1, y, z],
            [x, y, z + 1],
            [x, y, z - 1],
            [x, y + 1, z],
        ] {
            if let Some(chunk) = address(cell).and_then(|(key, _)| t.world.chunks.get(&key))
                && chunk
                    .objects
                    .iter()
                    .any(|o| o["kind"] == 8 && o["state"]["support"] == json!(hit.cell))
            {
                self.result(m.uid, Err("Nimm zuerst die Fackel ab."));
                return;
            }
        }
        let natural = address(hit.cell).is_some_and(|(key, index)| {
            t.world
                .chunks
                .get(&key)
                .is_some_and(|c| !c.edited.contains(&index))
        });
        if t.world.workshops.cells.contains_key(&[x, y + 1, z])
            || t.world.occupied([x, y + 1, z])
            || !t.world.change(hit.cell, 0, &mut t.changes)
        {
            self.result(m.uid, Err("Der Block ist belegt."));
            return;
        }
        if natural {
            let gain = match hit.block {
                1 | 7 | 21 => 1,
                8 => 2,
                19 => 3,
                20 => 4,
                _ => 0,
            };
            let xp = &mut self.state.mining_xp;
            if gain > 0 && *xp < CATALOG.mining_xp[2] {
                *xp = (*xp + gain).min(CATALOG.mining_xp[2]);
                self.state.inv_rev += 1;
            }
        }
        let stack = Stack {
            id: item(hit.block).and_then(|i| i.drop).unwrap_or(hit.block),
            n: if hit.block == CATALOG.ids["coal_ore"] {
                5 + (super::grove::random() * 6.) as u16
            } else {
                1
            },
        };
        t.world.spawn_stack(
            t.drops,
            [f64::from(x) + 0.5, f64::from(y) + 0.45, f64::from(z) + 0.5],
            stack,
            t.now,
            true,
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
