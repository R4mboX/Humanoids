//! Coordinate conventions shared by the live simulation and the development world.
pub mod atlas;
pub mod flow;
pub mod grove;
pub mod ship;
pub mod stream;
pub mod target;
use crate::CATALOG;
use serde_json::Value;
use std::{collections::BTreeMap, sync::Arc};

pub type Key = [i32; 2];
pub type Cell = [i32; 3];
pub type Position = [f64; 3];

pub struct Chunk {
    /// Loaded from the existing edits table, including re-placed natural blocks.
    pub edited: std::collections::BTreeSet<usize>,
    pub current: [[i8; 2]; 9],
    pub parts: Vec<grove::Part>,
    pub growing: bool,
    pub obstacles: Vec<[f64; 5]>,
    pub blocks: Arc<[u16]>,
    pub objects: Vec<Value>,
    pub rev: u64,
}

pub struct World {
    pub ships: BTreeMap<String, ship::Ship>,
    pub rivers: Option<crate::generator::Generator>,
    pub sea: u8,
    pub name: String,
    pub id: String,
    pub chunks: BTreeMap<Key, Chunk>,
    pub spawn: Position,
    pub flow: flow::Flow,
    pub workshops: crate::crafting::Workshops,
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
        let chunk = self.chunks.get(&key)?;
        if self.workshops.cells.contains_key(&cell) {
            Some(CATALOG.ids["workbench"])
        } else {
            Some(chunk.blocks[index])
        }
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
        chunk.edited.insert(index);
        Arc::make_mut(&mut chunk.blocks)[index] = id;
        chunk.rev += 1;
        Some((key, index, chunk.rev))
    }
}

impl Chunk {
    pub fn new(blocks: Arc<[u16]>, objects: Vec<Value>, rev: u64) -> Self {
        let mut chunk = Self {
            edited: Default::default(),
            current: [[0; 2]; 9],
            blocks,
            objects,
            rev,
            obstacles: Vec::new(),
            parts: Vec::new(),
            growing: false,
        };
        chunk.rebuild_obstacles();
        chunk
    }
}
