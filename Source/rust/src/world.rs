//! Coordinate conventions shared by the live simulation and the development world.
pub mod stream;
use crate::{CATALOG, protocol::Input};
use serde_json::Value;
use std::{collections::BTreeMap, sync::Arc};

pub type Key = [i32; 2];
pub type Cell = [i32; 3];
pub type Position = [f64; 3];

pub struct Chunk {
    pub blocks: Arc<[u16]>,
    pub objects: Vec<Value>,
    pub rev: u64,
}

pub struct World {
    pub name: String,
    pub id: String,
    pub chunks: BTreeMap<Key, Chunk>,
    pub spawn: Position,
    pub stream: Option<stream::Stream>,
}

pub fn address([x, y, z]: Cell) -> Option<(Key, usize)> {
    let w = CATALOG.world.width as i32;
    if !(0..CATALOG.world.height as i32).contains(&y) {
        return None;
    }
    Some((
        [x.div_euclid(w), z.div_euclid(w)],
        (x.rem_euclid(w) + w * (z.rem_euclid(w) + w * y)) as usize,
    ))
}

impl World {
    pub fn get(&self, cell: Cell) -> Option<u16> {
        let (key, index) = address(cell)?;
        Some(self.chunks.get(&key)?.blocks[index])
    }

    pub fn edit(&mut self, cell: Cell, id: u16) -> Option<(Key, usize, u64)> {
        let (key, index) = address(cell)?;
        let chunk = self.chunks.get_mut(&key)?;
        if chunk.blocks[index] == id {
            return None;
        }
        if let Some(stream) = &self.stream
            && !stream.record(key, index, id, chunk.rev + 1)
        {
            return None;
        }
        Arc::make_mut(&mut chunk.blocks)[index] = id;
        chunk.rev += 1;
        Some((key, index, chunk.rev))
    }

    // The local prototype stays on a level patch. Collision and vertical
    // motion in generated terrain are separate from transport.
    pub fn walk(&self, p: &mut Position, input: &Input) {
        if !input.active {
            return;
        }
        let (x, z) = (f64::from(input.x), f64::from(input.z));
        let (sin, cos) = input.yaw.sin_cos();
        let scale = CATALOG.motion.walk * f64::from(input.span_ms) / 1000.0 / x.hypot(z).max(1.0);
        let at = [
            p[0] + (x * cos + z * sin) * scale,
            p[1],
            p[2] + (z * cos - x * sin) * scale,
        ];
        let [cx, cy, cz] = at.map(|n| n.floor() as i32);
        if matches!(self.get([cx,cy-1,cz]),Some(b) if b!=0 && b!=5)
            && self.get([cx, cy, cz]) == Some(0)
            && self.get([cx, cy + 1, cz]) == Some(0)
        {
            *p = at;
        }
    }
}
