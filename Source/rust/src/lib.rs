//! Shared simulation definitions, independent of the window system and transport.
pub const VERSION: &str = include_str!("../../VERSION").trim_ascii();
pub mod protocol;

use serde::Deserialize;
use std::sync::LazyLock;

#[derive(Deserialize)]
pub struct Item {
    pub id: u16,
    pub name: String,
    pub stack: u16,
    pub block: bool,
    pub place: bool,
    pub break_ms: u32,
    pub color: String,
    pub drop: Option<u16>,
    pub food: Option<u8>,
}

#[derive(Deserialize)]
pub struct Recipe {
    pub code: u16,
    pub out: u16,
    pub n: u16,
    pub cost: Vec<[u16; 2]>,
    pub hand_ms: u32,
    pub bench_ms: u32,
    pub level: u8,
}

#[derive(Deserialize)]
pub struct WorldSpec {
    pub width: usize,
    pub height: usize,
    pub tile: usize,
    pub explore: i32,
    pub zone: String,
}

#[derive(Deserialize)]
pub struct Timing {
    pub step_ms: u64,
    pub snapshot_ms: u64,
    pub max_backlog_ms: u64,
    pub save_ticks: u64,
}

#[derive(Deserialize)]
pub struct Motion {
    pub walk: f64,
}

#[derive(Deserialize)]
pub struct Inventory {
    pub slots: usize,
    pub hotbar: usize,
    pub jobs: usize,
    pub output: usize,
}

#[derive(Deserialize)]
pub struct Catalog {
    pub inventory: Inventory,
    pub motion: Motion,
    pub schema: u16,
    pub ids: std::collections::HashMap<String, u16>,
    pub items: Vec<Item>,
    pub recipes: Vec<Recipe>,
    pub world: WorldSpec,
    pub timing: Timing,
}

pub static CATALOG: LazyLock<Catalog> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../../contracts/catalog.json")).expect("Spielkatalog")
});

pub fn chunk_len() -> usize {
    let w = &CATALOG.world;
    w.width * w.width * w.height
}

pub fn encode_blocks(blocks: &[u16]) -> Vec<u16> {
    let mut runs = Vec::new();
    let mut start = 0;
    while start < blocks.len() {
        let id = blocks[start];
        let mut end = start + 1;
        while end < blocks.len() && end - start < u16::MAX as usize && blocks[end] == id {
            end += 1;
        }
        runs.extend([id, (end - start) as u16]);
        start = end;
    }
    runs
}

pub mod auth;
pub mod generator;
#[cfg(feature = "reference")]
pub mod reference;
pub mod simulation;
pub mod storage;
pub mod transport;
pub mod world;
