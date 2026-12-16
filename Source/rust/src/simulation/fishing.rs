//! A cast belongs to the equipped slot and the current connection only.
use super::*;
use crate::world::Position;
use serde::Serialize;

#[derive(Default)]
pub(super) struct Fishing {
    slot: u8,
    charging: Option<i64>,
    pub line: Option<Cast>,
    pub haul: Option<Haul>,
}

// A short-lived visual in player snapshots. The reward is already committed.
#[derive(Serialize)]
pub(super) struct Haul {
    at: i64,
    start: Position,
    item: u16,
    drop_id: Option<String>,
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
    fight: Option<Fight>,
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
    let thrown = now + CATALOG.timing.rod_cast_ms / 2;
    let landed = thrown + (duration * fraction) as i64;
    Cast {
        start,
        end,
        cell,
        water,
        arc: 4. * rise * fraction * fraction,
        thrown,
        landed,
        next: landed + wait_ms(),
        bite: 0,
        fight: None,
    }
}

// Normalized heights, measured from the bottom. Only the server integrates
// the fixed world steps and decides how much of the fish overlaps the net.
#[derive(Serialize)]
struct Fight {
    fish: f64,
    bar: f64,
    height: f64,
    progress: f64,
    #[serde(skip)]
    pressed: bool,
    #[serde(skip)]
    velocity: f64,
    #[serde(skip)]
    target: f64,
    #[serde(skip)]
    speed: f64,
    #[serde(skip)]
    change_in: f64,
}

impl Fight {
    fn new(level: u8) -> Self {
        Self {
            fish: 0.36,
            bar: 0.36,
            height: CATALOG.fishing_height[usize::from(level).min(CATALOG.fishing_xp.len())],
            progress: 0.36,
            pressed: false,
            velocity: 0.,
            target: 0.36,
            speed: 0.,
            change_in: 0.65,
        }
    }
    fn advance(&mut self) -> Option<bool> {
        let dt = CATALOG.timing.step_ms as f64 / 1000.;
        self.change_in -= dt;
        if self.change_in <= 0. {
            self.target = 0.045 + grove::random() * 0.91;
            self.speed = 0.17 + grove::random() * 0.36;
            self.change_in = 0.62 + grove::random() * 1.23;
        }
        let step = self.speed * dt;
        self.fish += (self.target - self.fish).clamp(-step, step);
        self.velocity =
            (self.velocity * 0.92 + if self.pressed { 3.4 } else { -2.7 } * dt).clamp(-0.88, 0.88);
        self.bar += self.velocity * dt;
        let half = self.height * 0.5;
        if self.bar <= half || self.bar >= 1. - half {
            self.velocity = 0.;
            self.bar = self.bar.clamp(half, 1. - half);
        }
        let inside = (self.fish - self.bar).abs() <= half + 0.035;
        self.progress += if inside { 0.19 } else { -0.14 } * dt;
        if self.progress >= 1. {
            Some(true)
        } else if self.progress <= 0. {
            Some(false)
        } else {
            None
        }
    }
}
impl Fishing {
    pub fn locked(&self) -> bool {
        self.line.as_ref().is_some_and(|c| c.fight.is_some())
    }
}

impl PlayerState {
    pub(super) fn record_fish(&mut self) {
        self.fishing_xp = self.fishing_xp.saturating_add(1);
        if let Some(&goal) = CATALOG.fishing_xp.get(usize::from(self.fishing_level))
            && self.fishing_xp >= goal
        {
            self.fishing_level += 1;
            self.fishing_xp = 0;
        }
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
            "raise" | "lower" => {
                if let Some(c) = &mut f.line
                    && c.thrown == bite
                    && let Some(round) = &mut c.fight
                {
                    round.pressed = op == "raise";
                }
            }
            "hook" if f.slot == self.state.selected => {
                if let Some(c) = &mut f.line
                    && c.fight.is_none()
                    && c.bite != 0
                    && bite == c.bite
                    && ms <= 1000
                    && (i64::from(ms) - 50..=i64::from(ms) + 500).contains(&(t.now - bite))
                    && t.world.get(c.cell) == Some(CATALOG.ids["water"])
                {
                    c.fight = Some(Fight::new(self.state.fishing_level));
                    c.bite = 0;
                }
            }
            "hold" if f.line.is_none() && f.charging.is_none() => {
                f.slot = self.state.selected;
                f.haul = None;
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
    pub(super) fn update_fishing(&mut self, t: &mut Turn) {
        let f = &self.fishing;
        if let Some(haul) = &f.haul {
            if t.now - haul.at >= CATALOG.timing.rod_pull_ms
                || f.slot != self.state.selected
                || !self.rod_ready(t.now)
            {
                self.fishing.haul = None;
            }
            return;
        }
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
        if let Some(round) = &mut c.fight {
            if let Some(caught) = round.advance() {
                let start = c.end;
                self.fishing.line = None;
                let mut item = 0;
                let mut dropped = false;
                if caught {
                    item = CATALOG.ids[if grove::random() < 0.5 {
                        "salmon"
                    } else {
                        "trout"
                    }];
                    let fish = crate::storage::Stack { id: item, n: 1 };
                    let drop_id = (!self.state.give(fish))
                        .then(|| t.world.spawn_drop(t.drops, self.body.p, fish, t.now));
                    dropped = drop_id.is_some();
                    self.fishing.haul = Some(Haul {
                        at: t.now,
                        start,
                        item,
                        drop_id,
                    });
                    self.state.record_fish();
                    self.state.inv_rev += 1;
                }
                self.peer
                    .send(json!({"t":"catch","caught":caught,"item":item,"dropped":dropped,"haul":self.fishing.haul}));
            }
            return;
        }
        if !c.water {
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
