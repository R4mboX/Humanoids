//! Water sources are generated blocks. Only derived water has a depth of 1..4.
//! Defer a boundary cell until the required neighbours are resident again.
use super::*;
use std::collections::{BTreeSet, VecDeque};

const LIMIT: usize = 2048;
const FEED: [Cell; 5] = [[1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1], [0, 1, 0]];

#[derive(Default)]
pub struct Flow {
    pub depth: BTreeMap<Cell, u8>,
    pub queue: VecDeque<Cell>,
    queued: BTreeSet<Cell>,
    changed: bool,
}

impl Flow {
    pub fn enqueue(&mut self, c: Cell) {
        if c[1] > 0
            && c[1] < CATALOG.world.height as i32
            && self.queue.len() < LIMIT
            && self.queued.insert(c)
        {
            self.queue.push_back(c);
            self.changed = true;
        }
    }
    pub fn wake(&mut self, [x, y, z]: Cell) {
        self.enqueue([x, y, z]);
        self.enqueue([x, y - 1, z]);
        for [dx, dy, dz] in FEED {
            self.enqueue([x + dx, y + dy, z + dz]);
        }
    }
}

impl World {
    fn level(&self, cell: Cell) -> Option<u8> {
        if cell[1] >= CATALOG.world.height as i32 {
            return Some(5);
        }
        if self.get(cell)? == CATALOG.ids["water"] {
            Some(*self.flow.depth.get(&cell).unwrap_or(&0))
        } else {
            Some(5)
        }
    }

    fn desired(&self, cell: Cell) -> Option<u8> {
        let id = self.get(cell)?;
        if id != 0 && id != CATALOG.ids["water"] {
            return Some(5);
        }
        if self.level(cell)? == 0 {
            return Some(0);
        }
        let [x, y, z] = cell;
        let mut best = 5;
        for [dx, dy, dz] in FEED {
            best = best.min(self.level([x + dx, y + dy, z + dz])? + 1);
        }
        Some(best)
    }

    fn update_depth(&mut self, cell: Cell, depth: u8) {
        let old = if depth == 0 {
            self.flow.depth.remove(&cell)
        } else {
            self.flow.depth.insert(cell, depth)
        };
        if (depth > 0 || old.is_some())
            && let Some(s) = &mut self.stream
        {
            s.dirty.depth.insert(cell, depth);
        }
        self.flow.wake(cell);
    }

    pub fn change(&mut self, c: Cell, block: u16, changes: &mut Vec<(Key, Value)>) -> bool {
        if !self.delta(c, block, changes) {
            return false;
        }
        self.update_depth(c, 0);
        true
    }

    fn delta(&mut self, c: Cell, id: u16, changes: &mut Vec<(Key, Value)>) -> bool {
        let Some((at, index, rev)) = self.edit(c, id) else {
            return false;
        };
        changes.push((at,serde_json::json!({"t":"block","world":self.id,"at":at,"rev":rev,"changes":[{"index":index,"block":id}]})));
        true
    }

    pub fn water(&mut self, changes: &mut Vec<(Key, Value)>) {
        for _ in 0..24.min(self.flow.queue.len()) {
            let c = self.flow.queue.pop_front().unwrap();
            let Some(depth) = self.desired(c) else {
                self.flow.queue.push_back(c);
                continue;
            };
            self.flow.queued.remove(&c);
            self.flow.changed = true;
            if self.level(c) == Some(depth) {
                continue;
            }
            let wet = depth <= 4;
            self.delta(c, if wet { CATALOG.ids["water"] } else { 0 }, changes);
            self.update_depth(c, if wet { depth } else { 0 });
        }
    }

    pub fn save_flow(&mut self) {
        if self.flow.changed
            && let Some(s) = &mut self.stream
        {
            s.dirty.flow = Some(self.flow.queue.clone());
            self.flow.changed = false;
        }
    }
}
