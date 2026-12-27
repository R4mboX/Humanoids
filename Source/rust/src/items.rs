//! Slot indices 0..hotbar are storage. The empty-hand selection is never a bag index.
use crate::{
    CATALOG, Item,
    movement::Body,
    storage::{PlayerState, Stack},
    world::{Position, World},
};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

pub type Drops = BTreeMap<String, Loose>;
pub fn item(id: u16) -> Option<&'static Item> {
    CATALOG.items.iter().find(|i| i.id == id)
}

impl Stack {
    pub fn valid(self) -> bool {
        self.id != 0 && item(self.id).is_some_and(|i| (1..=i.stack).contains(&self.n))
    }
}

/// Fill matching stacks before empty cells. Return the number still in the source.
pub fn deposit(slots: &mut [Option<Stack>], mut stack: Stack) -> u16 {
    let Some(def) = item(stack.id) else {
        return stack.n;
    };
    for s in slots.iter_mut().flatten().filter(|s| s.id == stack.id) {
        let n = stack.n.min(def.stack.saturating_sub(s.n));
        s.n += n;
        stack.n -= n;
        if stack.n == 0 {
            return 0;
        }
    }
    for slot in slots.iter_mut().filter(|s| s.is_none()) {
        if stack.n == 0 {
            break;
        }
        let n = stack.n.min(def.stack);
        *slot = Some(Stack { id: stack.id, n });
        stack.n -= n;
    }
    stack.n
}

fn food(id: u16) -> bool {
    item(id).is_some_and(|i| i.food.unwrap_or_default() > 0)
}

fn belt_first(id: u16) -> bool {
    id == CATALOG.ids["torch"] || food(id)
}

fn receive(slots: &mut [Option<Stack>], mut stack: Stack) -> u16 {
    let (belt, bag) = slots.split_at_mut(CATALOG.inventory.hotbar);
    if belt_first(stack.id) {
        stack.n = deposit(belt, stack);
    }
    deposit(bag, stack)
}

pub fn crafted(slots: &mut [Option<Stack>], stack: Stack) -> u16 {
    if food(stack.id) {
        return receive(slots, stack);
    }
    let (quick, bag) = slots.split_at_mut(CATALOG.inventory.hotbar);
    if stack.n == 1
        && item(stack.id).is_some_and(|i| i.crafted_hotbar)
        && let Some(place) = quick.iter_mut().find(|s| s.is_none())
    {
        *place = Some(stack);
        return 0;
    }
    deposit(bag, stack)
}

impl PlayerState {
    pub fn hand(&self) -> u16 {
        if self.selected == CATALOG.inventory.empty_hand {
            0
        } else {
            self.slots[self.selected as usize].map_or(0, |s| s.id)
        }
    }
    pub fn take(&mut self, from: usize, count: u16) -> Option<Stack> {
        let stack = self.slots.get(from).copied()??;
        if count == 0 || stack.n < count {
            return None;
        }
        self.slots[from] = (stack.n > count).then(|| Stack {
            n: stack.n - count,
            ..stack
        });
        Some(Stack { n: count, ..stack })
    }
    pub fn rearrange(&mut self, from: usize, to: usize, count: u16) -> bool {
        let Some(Some(stack)) = self.slots.get(from).copied() else {
            return false;
        };
        if from == to || to >= self.slots.len() || count == 0 || count > stack.n {
            return false;
        }
        if self.slots[to].is_some_and(|dest| dest.id != stack.id) {
            if count != stack.n {
                return false;
            }
            self.slots.swap(from, to);
            return true;
        }
        let left = deposit(&mut self.slots[to..=to], Stack { n: count, ..stack });
        self.take(from, count - left).is_some()
    }
    pub fn shift(&mut self, from: usize) -> bool {
        let Some(Some(stack)) = self.slots.get(from).copied() else {
            return false;
        };
        let (quick, bag) = self.slots.split_at_mut(CATALOG.inventory.hotbar);
        let left = deposit(if from < quick.len() { bag } else { quick }, stack);
        self.take(from, stack.n - left).is_some()
    }
    pub fn room(&self, stack: Stack) -> bool {
        let Some(def) = item(stack.id) else {
            return false;
        };
        let mut missing = stack.n;
        let start = if belt_first(stack.id) {
            0
        } else {
            CATALOG.inventory.hotbar
        };
        for slot in &self.slots[start..] {
            match slot {
                None => missing = missing.saturating_sub(def.stack),
                Some(s) if s.id == stack.id => {
                    missing = missing.saturating_sub(def.stack.saturating_sub(s.n))
                }
                _ => {}
            }
            if missing == 0 {
                return true;
            }
        }
        false
    }

    pub fn give(&mut self, stack: Stack) -> bool {
        if !self.room(stack) {
            return false;
        }
        self.pickup(stack) == 0
    }

    pub fn pickup(&mut self, stack: Stack) -> u16 {
        receive(&mut self.slots, stack)
    }
}

impl Body {
    pub fn eye(&self) -> Position {
        let [x, y, z] = self.p;
        [x, y + CATALOG.shapes.player.eye, z]
    }
    pub fn look(&self) -> Position {
        let (s, c) = self.yaw.sin_cos();
        let (v, h) = self.pitch.sin_cos();
        [-s * h, v, -c * h]
    }
}

pub fn distance(a: Position, b: Position) -> f64 {
    (a[0] - b[0]).hypot(a[1] - b[1]).hypot(a[2] - b[2])
}
pub fn clear(world: &World, p: Position) -> bool {
    world
        .get(p.map(|v| v.floor() as i32))
        .is_some_and(|n| n == 0 || n == CATALOG.ids["water"])
}

#[derive(Clone, Copy, Serialize, Deserialize)]
pub struct Loose {
    #[serde(default)]
    pub mined: bool,
    #[serde(skip)]
    pub merge_checked: bool,
    pub p: Position,
    pub stack: Stack,
    pub until: i64,
    pub ready: Option<i64>,
    pub velocity: f64,
}

impl Loose {
    pub fn available(&self, now: i64) -> bool {
        self.until > now && self.ready.is_some_and(|t| t <= now)
    }
    pub fn visible(&self, body: &Body, world: &World) -> bool {
        self.clear_path(body.eye(), world)
    }
    pub fn clear_path(&self, o: Position, world: &World) -> bool {
        let n = (distance(o, self.p) * 20.).ceil() as i32;
        (1..=n).all(|k| {
            clear(
                world,
                std::array::from_fn(|i| o[i] + (self.p[i] - o[i]) * f64::from(k) / f64::from(n)),
            )
        })
    }
    pub fn aim(&self, body: &Body) -> Option<f64> {
        let o = body.eye();
        let v = body.look();
        let dot = (0..3).map(|i| (self.p[i] - o[i]) * v[i]).sum::<f64>();
        (dot > 0.
            && dot < CATALOG.shapes.player.reach
            && distance(self.p, o).powi(2) - dot * dot <= 0.22_f64.powi(2))
        .then_some(dot)
    }

    /// Sleep outside the resident world. Recheck support before anyone can pick up.
    pub fn fall(&mut self, world: &World, now: i64) -> bool {
        let [x, y, z] = self.p;
        let h = CATALOG.world.height as i32;
        let (x, z) = (x.floor() as i32, z.floor() as i32);
        let solid = |iy| {
            iy < 0
                || world
                    .get([x, iy, z])
                    .is_some_and(|b| b != 0 && b != CATALOG.ids["water"])
        };
        if world.get([x, 0, z]).is_none() {
            return false;
        }
        let mut top = y.floor() as i32;
        if self.ready.is_some() && solid(top - 1) && !solid(top) {
            return false;
        }
        self.ready = None;
        self.merge_checked = false;
        while top < h && solid(top) {
            top += 1
        }
        if top > y.floor() as i32 {
            self.p[1] = f64::from(top) + 0.25;
            self.velocity = 0.;
        }
        let dt = CATALOG.timing.step_ms as f64 / 1000.;
        self.velocity = (self.velocity - 18. * dt).max(-32.);
        let next = self.p[1] + self.velocity * dt;
        if self.velocity > 0. && solid((next + 0.2).floor() as i32) {
            self.velocity = 0.;
            return true;
        }
        if self.velocity <= 0. {
            for iy in ((next - 0.25).floor() as i32..=top).rev() {
                if solid(iy) {
                    self.velocity = 0.;
                    self.p[1] = f64::from(iy) + 1.25;
                    self.ready = Some(now + 350);
                    return true;
                }
            }
        }
        self.p[1] = next;
        // Loose items drift only while sinking. Use the same tangent as the
        // water mesh, and never drift onto dry land or into unloaded chunks.
        let level = next.floor() as i32;
        let wet = |x, z| world.get([x, level, z]) == Some(CATALOG.ids["water"]);
        if let Some(rivers) = world.rivers
            && wet(x, z)
        {
            let [dx, dz] = rivers.current(x, z);
            let u = self.p[0] + f64::from(dx) * 0.01 * dt;
            let v = self.p[2] + f64::from(dz) * 0.01 * dt;
            if wet(u.floor() as i32, v.floor() as i32) {
                self.p[0] = u;
                self.p[2] = v;
            }
        }
        true
    }
}

impl PlayerState {
    pub fn level(&self) -> u8 {
        u8::from(self.xp >= CATALOG.logging_level_one)
    }

    pub fn piece(slot: usize, id: u16) -> Option<&'static crate::ArmorPiece> {
        CATALOG.armor.iter().find(|p| p.slot == slot && p.id == id)
    }

    pub fn armor(&self) -> u8 {
        self.gear
            .iter()
            .enumerate()
            .filter_map(|(slot, s)| Self::piece(slot, s.as_ref()?.id))
            .map(|piece| piece.points)
            .sum()
    }

    pub fn equip(&mut self, slot: usize, place: usize, remove: bool) -> bool {
        let Some(gear) = self.gear.get_mut(slot) else {
            return false;
        };
        let Some(stack) = self.slots.get_mut(place) else {
            return false;
        };
        let matching =
            |s: Option<Stack>| s.is_some_and(|s| Self::piece(slot, s.id).is_some() && s.n == 1);
        let allowed = if remove {
            matching(*gear) && (stack.is_none() || matching(*stack))
        } else {
            matching(*stack) && (gear.is_none() || matching(*gear))
        };
        if !allowed {
            return false;
        }
        std::mem::swap(gear, stack);
        true
    }

    pub fn equip_all(&mut self, remove: bool) -> bool {
        let mut changed = false;
        for i in 0..self.gear.len() {
            if self.gear[i].is_some() != remove {
                continue;
            }
            let place = self.slots.iter().position(|s| {
                if remove {
                    s.is_none()
                } else {
                    s.is_some_and(|s| Self::piece(i, s.id).is_some())
                }
            });
            if let Some(j) = place {
                changed |= self.equip(i, j, remove)
            }
        }
        changed
    }
}
