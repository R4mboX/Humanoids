//! A cast belongs to the equipped slot and the current connection only.
use super::*;
use crate::world::Position;
use serde::Serialize;

#[derive(Default)]
pub(super) struct Fishing {
    slot: u8,
    charging: Option<i64>,
    pub line: Option<Cast>,
}

#[derive(Serialize)]
pub(super) struct Cast {
    start: Position,
    end: Position,
    arc: f64,
    thrown: i64,
    landed: i64,
    water: bool,
    #[serde(skip)]
    cell: Cell,
    #[serde(skip)]
    next: i64,
    bite: i64,
    hooked: bool,
}

// Traverse every grid plane of one short chord, including diagonal corner crossings.
fn contact(world: &World, a: Position, b: Position) -> Option<(Position, Cell, bool)> {
    let mut cell = a.map(|x| x.floor() as i32);
    let d: Position = std::array::from_fn(|i| b[i] - a[i]);
    let mut u = 0.;
    loop {
        let block = if world.occupied(cell) {
            None
        } else if cell[1] >= CATALOG.world.height as i32 {
            Some(0)
        } else {
            world.get(cell)
        };
        if block != Some(0) {
            return Some((
                std::array::from_fn(|i| a[i] + d[i] * u),
                cell,
                block == Some(CATALOG.ids["water"]),
            ));
        }
        let mut next = f64::INFINITY;
        let mut axis = 0;
        for i in 0..3 {
            if d[i].abs() < 1e-10 {
                continue;
            }
            let at = (f64::from(cell[i] + i32::from(d[i] > 0.)) - a[i]) / d[i];
            if at < next {
                next = at;
                axis = i;
            }
        }
        if next > 1. {
            return None;
        }
        cell[axis] += if d[axis] > 0. { 1 } else { -1 };
        u = next;
    }
}

fn wait_ms() -> i64 {
    4000 + (grove::random() * 8000.) as i64
}

fn cast(world: &World, body: &Body, ms: u16, now: i64) -> Cast {
    let charge = f64::from(ms.clamp(500, 3000) - 500) / 2500.;
    let reach = 4. + 16. * charge;
    let start = body.eye();
    let dir = body.look();
    let rise = 1.1 + charge * 1.6;
    let duration = 530. + 540. * charge;
    let mut previous = start;
    let mut end = start;
    let mut cell = [0; 3];
    let mut water = false;
    let mut fraction = 1.;
    for i in 1..=96 {
        let t = f64::from(i) / 96.;
        let mut p: Position = std::array::from_fn(|j| start[j] + dir[j] * reach * t);
        p[1] += 4. * rise * t * (1. - t) - 3.4 * t;
        if let Some((hit, c, wet)) = contact(world, previous, p) {
            let distance = |x: Position, y: Position| {
                (0..3).map(|k| (x[k] - y[k]).powi(2)).sum::<f64>().sqrt()
            };
            fraction = (f64::from(i - 1)
                + distance(previous, hit) / distance(previous, p).max(1e-9))
                / 96.;
            end = hit;
            cell = c;
            water = wet;
            break;
        }
        previous = p;
        end = p;
    }
    let landed = now + (duration * fraction) as i64;
    Cast {
        start,
        end,
        cell,
        water,
        arc: 4. * rise * fraction * fraction,
        thrown: now,
        landed,
        next: landed + wait_ms(),
        bite: 0,
        hooked: false,
    }
}

impl Player {
    fn rod_ready(&self, now: i64) -> bool {
        self.state.hand() == CATALOG.ids["rod"]
            && self.task.is_none()
            && self.state.pain_until <= now
            && self.state.death.is_empty()
            && self.clock.keys.active
            && self.bench.is_none()
    }
    pub(super) fn fish_input(&mut self, t: &Turn, op: &str, ms: u16, bite: i64) {
        if op == "reel" || !self.rod_ready(t.now) {
            self.fishing = Fishing::default();
            return;
        }
        let f = &mut self.fishing;
        match op {
            "hook" if f.slot == self.state.selected => {
                if let Some(c) = &mut f.line
                    && !c.hooked
                    && c.bite != 0
                    && bite == c.bite
                    && ms <= 1000
                    && (i64::from(ms) - 50..=i64::from(ms) + 500).contains(&(t.now - bite))
                    && t.world.get(c.cell) == Some(CATALOG.ids["water"])
                {
                    c.hooked = true;
                    c.bite = 0;
                }
            }
            "hold" if f.line.is_none() && f.charging.is_none() => {
                f.slot = self.state.selected;
                f.charging = Some(t.now);
            }
            "release" if f.slot == self.state.selected => {
                let Some(start) = f.charging.take() else {
                    return;
                };
                if ms < 500 {
                    self.gesture = ("swing".into(), t.now);
                } else if i64::from(ms) <= t.now - start + 150 {
                    self.gesture = ("cast".into(), t.now);
                    f.line = Some(cast(t.world, &self.body, ms, t.now));
                }
            }
            _ => {}
        }
    }
    pub(super) fn update_fishing(&mut self, t: &Turn) {
        let f = &self.fishing;
        if f.line.is_none() && f.charging.is_none() {
            return;
        }
        if !self.rod_ready(t.now)
            || f.slot != self.state.selected
            || f.line.as_ref().is_some_and(|c| {
                (!c.water && t.now > c.landed + 550)
                    || (c.water && t.world.get(c.cell) != Some(CATALOG.ids["water"]))
                    || (0..3)
                        .map(|i| (self.body.p[i] - c.end[i]).powi(2))
                        .sum::<f64>()
                        > 25. * 25.
            })
        {
            self.fishing = Fishing::default();
            return;
        }
        let Some(c) = &mut self.fishing.line else {
            return;
        };
        if !c.water || c.hooked {
            return;
        }
        if c.bite == 0 && t.now >= c.next {
            c.bite = t.now;
        } else if c.bite != 0 && t.now > c.bite + 1500 {
            // Reserve half a second for snapshot delivery and the return trip.
            c.next = c.bite + 1000 + wait_ms();
            c.bite = 0;
        }
    }
}
