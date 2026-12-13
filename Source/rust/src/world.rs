//! Coordinate conventions shared by the live simulation and the development world.
pub mod flow;
pub mod stream;
pub mod target;
use crate::CATALOG;
use serde_json::Value;
use std::{collections::BTreeMap, sync::Arc};

pub type Key = [i32; 2];
pub type Cell = [i32; 3];
pub type Position = [f64; 3];

pub struct Chunk {
    pub obstacles: Vec<[f64; 5]>,
    pub blocks: Arc<[u16]>,
    pub objects: Vec<Value>,
    pub rev: u64,
}

pub struct World {
    pub name: String,
    pub id: String,
    pub chunks: BTreeMap<Key, Chunk>,
    pub spawn: Position,
    pub flow: flow::Flow,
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
        if let Some(stream) = &mut self.stream {
            stream.record(key, index, id, chunk.rev + 1);
        }
        Arc::make_mut(&mut chunk.blocks)[index] = id;
        chunk.rev += 1;
        Some((key, index, chunk.rev))
    }
}

impl Chunk {
    pub fn new(blocks: Arc<[u16]>, objects: Vec<Value>, rev: u64) -> Self {
        let mut chunk = Self {
            blocks,
            objects,
            rev,
            obstacles: Vec::new(),
        };
        chunk.rebuild_obstacles();
        chunk
    }

    /// Cache trunk cylinders on object changes instead of decoding JSON for every footstep.
    pub fn rebuild_obstacles(&mut self) {
        let c = &CATALOG.shapes;
        self.obstacles.clear();
        for object in &self.objects {
            if object["kind"] != 0 {
                continue;
            }
            let Some([x, y, z]) = serde_json::from_value::<Position>(object["p"].clone()).ok()
            else {
                continue;
            };
            let t = &object["state"];
            let size = t["size"].as_f64().unwrap_or(1.);
            if t["fallen"].as_f64().unwrap_or(0.) == 0. {
                let age = t["age"].as_u64().unwrap_or(u64::MAX);
                let stage = CATALOG
                    .timing
                    .tree_ms
                    .iter()
                    .filter(|&&ms| age >= ms)
                    .count();
                let [r, h] = c.tree[stage];
                self.obstacles.push([x, y, z, r * size, h * size]);
                continue;
            }
            if t["stump"] == true {
                self.obstacles
                    .push([x, y, z, c.stump[0] * size, c.stump[1] * size]);
            }
            let (sin, cos) = t["angle"].as_f64().unwrap_or(0.).sin_cos();
            let slope = t["slope"].as_f64().unwrap_or(0.);
            let cuts = t["cuts"].as_u64().unwrap_or(0);
            for i in 0..c.log.segments {
                if cuts & (1 << i) != 0 {
                    continue;
                }
                let d = (c.log.offset + (f64::from(i) + 0.5) * c.log.length) * size;
                for mark in &c.log.centers {
                    let reach = d + mark * size;
                    self.obstacles.push([
                        x + cos * reach,
                        y + 0.09 * size + slope * d,
                        z + sin * reach,
                        c.log.part[0] * size,
                        c.log.part[1] * size,
                    ]);
                }
            }
        }
    }
}
