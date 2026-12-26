use super::*;
use crate::{movement, world::Position};

fn vacant(t: &Turn, p: Position) -> bool {
    let shape = &CATALOG.shapes.player;
    let [x, y, z] = p;
    let cell_x = x.floor() as i32;
    let cell_z = z.floor() as i32;
    let ground = t.world.get([cell_x, (y - 0.05).floor() as i32, cell_z]);
    (t.world
        .ships
        .values()
        .any(|s| (s.footing(x, z, y - 0.04, y, shape.radius) - y).abs() < 0.001)
        || ground.is_some_and(|id| id != 0 && id != CATALOG.ids["water"]))
        && y + shape.height < CATALOG.world.height as f64
        && t.world
            .get([cell_x, (y + shape.eye).floor() as i32, cell_z])
            == Some(0)
        && movement::free(t.world, p)
        && !t.positions.iter().any(|q| {
            (x - q[0]).abs() < shape.radius * 2.
                && (z - q[2]).abs() < shape.radius * 2.
                && (y - q[1]).abs() < shape.height
        })
}

/// Search only already loaded terrain. Blocks and trees built around the original
/// spawn must never put a returning player inside a solid object or over a void.
fn safe(t: &Turn) -> Option<Position> {
    let [cx, cy, cz] = t.world.spawn;
    for i in 0..640 {
        let n = f64::from(i);
        let x = (cx + n.sqrt() * (n * 2.4).cos()).floor() as i32;
        let z = (cz + n.sqrt() * (n * 2.4).sin()).floor() as i32;
        for y in (2..CATALOG.world.height as i32).rev() {
            match t.world.get([x, y - 1, z]) {
                Some(0) => continue,
                Some(1..=4 | 6 | 7 | 17)
                    if (f64::from(y) - cy).abs() < if i < 320 { 5. } else { 10. } =>
                {
                    let p = [f64::from(x) + 0.5, f64::from(y), f64::from(z) + 0.5];
                    if vacant(t, p) && !t.world.occupied([x, y, z]) {
                        return Some(p);
                    }
                }
                _ => {}
            }
            break;
        }
    }
    None
}

#[derive(Default)]
pub(super) struct Survival {
    protected_until: i64,
    pub(super) teleport: Option<bool>,
    healing_ms: u64,
    last: Option<(u8, f64, u8, String)>,
}

impl Player {
    pub(super) fn enter(&mut self, t: &mut Turn) {
        if self.state.death.is_empty() {
            if !vacant(t, self.body.p) {
                let Some(p) = safe(t) else {
                    self.peer.send(reject(
                        "spawn",
                        "Kein freier Startplatz. Bitte später erneut versuchen.",
                    ));
                    return;
                };
                self.body.p = p;
                self.survival.teleport = Some(false);
            }
            self.survival.protected_until = t.now + 9500;
            t.positions.push(self.body.p);
        }
        self.ready = true;
    }

    pub(super) fn restart(
        &mut self,
        t: &mut Turn,
        reset: bool,
        a: &Value,
    ) -> Result<(), &'static str> {
        if reset {
            if !self.state.death.is_empty()
                || a["confirmed"] != true
                || a["rev"] != self.state.inv_rev
            {
                return Err("Zurücksetzen abgebrochen. Prüfe deinen Rucksack.");
            }
        } else if self.state.death.is_empty() {
            return Err("Du lebst noch.");
        }
        // Exclude the current live body from the occupancy test.
        let prior = if reset {
            t.positions
                .iter()
                .position(|q| *q == self.body.p)
                .map(|i| t.positions.swap_remove(i))
        } else {
            None
        };
        let Some(p) = safe(t) else {
            if let Some(q) = prior {
                t.positions.push(q)
            }
            return Err("Kein freier Startplatz. Bitte später erneut versuchen.");
        };
        t.positions.push(p);
        if reset {
            let rev = self.state.inv_rev + 1;
            let ship = self.state.ship.take();
            self.state = PlayerState::fresh(p);
            self.state.ship = ship;
            self.state.inv_rev = rev;
            if let Some(stream) = &mut t.world.stream {
                self.atlas.reset();
                stream
                    .dirty
                    .exploration
                    .retain(|(owner, _), _| owner != &self.owner);
                stream.dirty.clear_map.insert(self.owner.clone());
            }
        } else {
            self.state.hp = 100;
            self.state.air = 100.;
            self.state.food = 100;
            self.state.food_ms = 0;
            self.state.death.clear();
        }
        self.state.pain_until = 0;
        self.relocate(p, reset, t.now);
        Ok(())
    }

    pub(super) fn recall(&mut self, t: &Turn) -> Result<(), &'static str> {
        if !self.state.death.is_empty() {
            return Err("Diese Figur muss zuerst wieder einsteigen.");
        }
        let p = safe(t).ok_or("Kein freier Startplatz gefunden.")?;
        self.relocate(p, false, t.now);
        Ok(())
    }

    fn relocate(&mut self, p: Position, reset: bool, now: i64) {
        self.fishing = Default::default();
        self.cancel("");
        self.gesture = Default::default();
        self.incarnation += 1;
        self.body = Body::from_position(p);
        self.station = Default::default();
        self.bench = None;
        self.pickup_after = now + 1500;
        self.stop_motion();
        self.survival = Survival {
            protected_until: now + 12000,
            teleport: Some(reset),
            ..Default::default()
        };
        self.snapshot();
    }

    fn stop_motion(&mut self) {
        let seq = self.clock.keys.seq;
        self.clock = Clock::default();
        self.clock.confirmed = seq;
        self.clock.discarded = seq;
        self.clock.keys.seq = seq;
        self.clock.keys.yaw = self.body.yaw;
        self.clock.keys.pitch = self.body.pitch;
        self.body.vy = 0.;
        self.body.shore = None;
    }

    pub(super) fn damage(&mut self, now: i64, amount: u8, cause: &str) {
        if now < self.survival.protected_until || !self.state.death.is_empty() {
            return;
        }
        self.survival.protected_until = now + 650;
        self.survival.healing_ms = 0;
        self.state.hp = self.state.hp.saturating_sub(amount);
        if self.state.hp == 0 {
            let [x, y, z] = self.body.p.map(|n| n.floor() as i32);
            self.fishing = Default::default();
            self.state.death = format!("{cause}  ·  {x} / {y} / {z}");
            self.cancel("");
            self.bench = None;
            self.stop_motion();
        }
        self.replies
            .push(json!({"t":"damage","amount":amount,"cause":cause}));
    }

    /// Only live simulation ticks count. Persist fractions of the 15 second interval.
    pub(super) fn hunger(&mut self) {
        let s = &mut self.state;
        let timing = &CATALOG.timing;
        if s.food > 0 {
            s.food_ms += timing.step_ms;
            if s.food_ms >= timing.food_ms {
                s.food -= 1;
                s.food_ms %= timing.food_ms;
            }
        }
        self.body.starving = s.food == 0;
    }

    pub(super) fn regenerate(&mut self, now: i64) {
        let s = &mut self.state;
        if now < self.survival.protected_until
            || s.hp >= 100
            || s.air <= 0.
            || s.food == 0
            || !s.death.is_empty()
        {
            self.survival.healing_ms = 0;
            return;
        }
        self.survival.healing_ms += CATALOG.timing.step_ms;
        if self.survival.healing_ms >= CATALOG.timing.heal_ms {
            s.hp += 1;
            self.survival.healing_ms = 0;
        }
    }

    pub(super) fn vitals(&mut self, world: &World, tick: u64, now: i64) {
        if !self.ready {
            return;
        }
        let s = &self.state;
        if let Some(reset) = self.survival.teleport.take() {
            self.peer
                .send(json!({"t":"teleport","world":world.id,"body":self.body,
                "seq":self.clock.confirmed,"tick":tick,"reset":reset,"epoch":self.atlas.epoch}));
        }
        let values = (s.hp, s.air, s.food, s.death.clone());
        if self.survival.last.as_ref() != Some(&values) {
            self.peer
                .send(json!({"t":"vitals","protection":(self.survival.protected_until-now).max(0),"hp":s.hp,"air":s.air,"food":s.food,"death":s.death}));
            self.survival.last = Some(values);
        }
    }
}
