//! Deterministic substeps. Y up, forward along -Z. All positions are foot points.
use crate::{
    CATALOG,
    protocol::{Input, WIRE},
    world::{Position, World, stream},
};
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;

#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Body {
    pub p: Position,
    pub yaw: f64,
    pub pitch: f64,
    pub vy: f64,
    pub ground: bool,
    pub landed: bool,
    pub shore: Option<f64>,
    pub starving: bool,
}

impl Body {
    pub fn from_position(p: Position) -> Self {
        Self {
            p,
            pitch: -0.18,
            ..Self::default()
        }
    }

    pub fn underwater(&self, world: &World) -> bool {
        let [x, y, z] = self.p;
        world.get([
            x.floor() as i32,
            (y + CATALOG.shapes.player.eye).floor() as i32,
            z.floor() as i32,
        ]) == Some(CATALOG.ids["water"])
    }

    pub fn advance(&mut self, world: &World, input: &Input, mut ms: f64) -> f64 {
        let mut landing = 0_f64;
        while ms > 0.000001 {
            let slice = ms.min(CATALOG.timing.step_ms as f64);
            landing = landing.max(self.slide(world, input, slice * 0.001));
            ms -= slice;
        }
        landing
    }

    fn slide(&mut self, world: &World, i: &Input, dt: f64) -> f64 {
        if !world.chunks.contains_key(&stream::center(self.p)) {
            return 0.;
        }
        let m = &CATALOG.motion;
        let h = CATALOG.shapes.player.height;
        let [x, y, z] = self.p.map(|n| n.floor() as i32);
        let wet = |level| world.get([x, level, z]) == Some(CATALOG.ids["water"]);
        let dive = wet(y + 1);
        if !i.jump || dive {
            self.landed = false
        }
        let line = if i.jump {
            self.shore
                .or_else(|| (!dive && wet(y)).then_some(f64::from(y + 1)))
        } else {
            None
        };
        self.shore = None;
        if i.jump && !self.landed && (self.ground || dive) {
            self.vy = if dive || line.is_some() {
                m.swim_jump
            } else {
                m.jump
            };
        }
        self.vy = if dive {
            (self.vy - dt * m.water_gravity).max(-m.sink)
        } else {
            (self.vy - dt * m.gravity).max(-m.fall)
        };
        let (s, c) = i.yaw.sin_cos();
        let (x, z) = (f64::from(i.x), f64::from(i.z));
        let pace = if dive {
            m.swim
        } else if i.slow {
            m.slow
        } else if i.run {
            m.run
        } else {
            m.walk
        };
        let speed = pace * dt * if self.starving { m.hunger } else { 1. } / x.hypot(z).max(1.);
        for (axis, direction) in [(0, x * c + z * s), (2, z * c - x * s)] {
            let old = self.p[axis];
            self.p[axis] += speed * direction;
            let y = self.p[1];
            let top = footing(world, self.p, y, y + h);
            if top == f64::NEG_INFINITY {
                if i.slow
                    && self.ground
                    && !dive
                    && footing(world, self.p, y - m.ledge, y + 0.1) == f64::NEG_INFINITY
                {
                    self.p[axis] = old
                }
                continue;
            }
            if let Some(level) = line
                && self.p[axis] != old
                && y >= level - 1.
                && y < level + 1.
                && let Some(bank) = bank(world, self.p, axis, old, level)
            {
                if bank - y <= dt * m.bank_speed + 0.001 {
                    self.p[1] = bank;
                    self.vy = 0.;
                    self.landed = true;
                    self.shore = None;
                } else {
                    // Keep the last free point on the bank, even for partial render steps.
                    contact(world, &mut self.p, axis, old);
                    self.shore = line;
                    self.vy = m.bank_speed;
                }
            } else if (self.ground || dive)
                && top <= y + m.step
                && footing(world, self.p, top, top + h) == f64::NEG_INFINITY
            {
                self.p[1] = top;
            } else {
                contact(world, &mut self.p, axis, old);
            }
        }
        self.ground = false;
        let landing = self.vy;
        let n = (self.vy * dt / m.vertical_slice).abs().ceil().max(1.) as u32;
        for _ in 0..n {
            let y = self.p[1] + self.vy * dt / f64::from(n);
            let top = footing(world, self.p, y, y + h);
            if top != f64::NEG_INFINITY {
                if self.vy < 0. && top.is_finite() {
                    self.p[1] = top;
                    self.ground = true;
                }
                self.vy = 0.;
                break;
            }
            if y <= CATALOG.world.height as f64 + 5. {
                self.p[1] = y
            }
        }
        if self.ground && !dive { -landing } else { 0. }
    }
}

fn bank(world: &World, p: Position, axis: usize, old: f64, line: f64) -> Option<f64> {
    let h = CATALOG.shapes.player.height;
    let top = footing(world, p, p[1], line + 1.);
    if !(line..=line + 1.).contains(&top) || footing(world, p, top, top + h) != f64::NEG_INFINITY {
        return None;
    }
    let mut approach = p;
    approach[axis] = old;
    if footing(world, approach, p[1], top + h) != f64::NEG_INFINITY {
        return None;
    }
    approach[axis] += (p[axis] - old).signum() * CATALOG.motion.bank_distance;
    approach[1] = top;
    (free(world, approach) && footing(world, approach, top - 0.12, top + 0.001) == top)
        .then_some(top)
}

fn contact(world: &World, p: &mut Position, axis: usize, old: f64) {
    let delta = p[axis] - old;
    if delta == 0. {
        return;
    }
    let unit = delta.signum() * CATALOG.motion.precision;
    let (mut safe, mut blocked) = (0, (delta / unit).ceil() as i32);
    while blocked - safe > 1 {
        let probe = if safe == 0 { 1 } else { (safe + blocked) / 2 };
        p[axis] = old + f64::from(probe) * unit;
        if free(world, *p) {
            safe = probe
        } else {
            blocked = probe
        }
    }
    p[axis] = old + f64::from(safe) * unit;
}

pub fn free(world: &World, p: Position) -> bool {
    footing(world, p, p[1], p[1] + CATALOG.shapes.player.height) == f64::NEG_INFINITY
}

fn footing(world: &World, p: Position, feet: f64, head: f64) -> f64 {
    let mut top = f64::NEG_INFINITY;
    let r = CATALOG.shapes.player.radius;
    let (low, high) = (feet + 0.0001, head - 0.0001);
    for ship in world.ships.values() {
        top = top.max(ship.footing(p[0], p[2], low, high, r));
    }
    for x in (p[0] - r).floor() as i32..=(p[0] + r).floor() as i32 {
        for z in (p[2] - r).floor() as i32..=(p[2] + r).floor() as i32 {
            if !world
                .chunks
                .contains_key(&[x.div_euclid(16), z.div_euclid(16)])
            {
                return f64::INFINITY;
            }
            for y in low.floor() as i32..high.ceil() as i32 {
                if y < 0
                    || world
                        .get([x, y, z])
                        .is_some_and(|id| id != 0 && id != CATALOG.ids["water"])
                {
                    top = top.max(f64::from(y + 1));
                }
            }
        }
    }
    let [cx, cz] = stream::center(p);
    for x in cx - 1..=cx + 1 {
        for z in cz - 1..=cz + 1 {
            let Some(chunk) = world.chunks.get(&[x, z]) else {
                continue;
            };
            for cylinder in &chunk.obstacles {
                let [a, b, c, radius, height] = *cylinder;
                if b < high
                    && b + height > low
                    && (p[0] - a).powi(2) + (p[2] - c).powi(2) < (r + radius).powi(2)
                {
                    top = top.max(b + height);
                }
            }
        }
    }
    top
}

#[derive(Default)]
pub struct Clock {
    due: VecDeque<(Input, f64, u64)>,
    queued: f64,
    credit: f64,
    interrupted: bool,
    pub keys: Input,
    pub confirmed: u64,
    pub discarded: u64,
}

impl Clock {
    // Acknowledge and discard movement accumulated during a fishing round.
    pub fn freeze(&mut self) {
        let keys = Input {
            x: 0,
            z: 0,
            jump: false,
            run: false,
            slow: false,
            ..self.keys
        };
        *self = Self {
            keys,
            confirmed: keys.seq,
            discarded: keys.seq,
            ..Default::default()
        };
    }

    pub fn record(&mut self, new: Input) {
        if new.seq <= self.keys.seq {
            return;
        }
        let prior = if self.keys.active {
            self.keys
        } else {
            Input::default()
        };
        self.keys = new;
        self.queued += new.span_ms;
        self.due.push_back((prior, new.span_ms, new.seq));
        if self.interrupted
            || new.reset
            || self.queued > CATALOG.timing.max_backlog_ms as f64 + 0.0001
            || self.due.len() > WIRE.limits.input_window
        {
            self.due.clear();
            self.queued = 0.;
            self.confirmed = new.seq;
            self.discarded = new.seq;
            self.interrupted = true;
        }
    }

    pub fn step(&mut self, body: &mut Body, world: &World, elapsed_ms: f64) -> f64 {
        let tick = CATALOG.timing.step_ms as f64;
        let backlog = CATALOG.timing.max_backlog_ms as f64;
        self.credit = (self.credit + elapsed_ms).min(backlog + tick);
        let mut landing = 0_f64;
        while let Some(&(keys, span, seq)) = self.due.front() {
            if span > self.credit + 0.0001 {
                break;
            }
            self.due.pop_front();
            self.queued -= span;
            self.credit -= span;
            landing = landing.max(body.advance(world, &keys, span));
            self.confirmed = seq;
        }
        if self.interrupted || self.credit > backlog {
            let ms = (self.credit - tick * 2.).max(0.);
            landing = landing.max(body.advance(world, &Input::default(), ms));
            self.credit -= ms;
        }
        self.interrupted = false;
        if self.keys.seq != 0 {
            body.yaw = self.keys.yaw;
            body.pitch = self.keys.pitch
        }
        landing
    }
}
