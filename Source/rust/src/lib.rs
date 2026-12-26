//! Shared simulation definitions, independent of the window system and transport.
pub const VERSION: &str = include_str!("../../VERSION").trim_ascii();
pub mod crafting;
pub mod items;
pub mod movement;
pub mod protocol;
pub mod research;

use serde::Deserialize;
use std::sync::LazyLock;

#[derive(Deserialize)]
pub struct Item {
    pub id: u16,
    pub name: String,
    pub stack: u16,
    pub block: bool,
    pub place: bool,
    pub hits: std::collections::HashMap<u16, u16>,
    pub color: String,
    pub drop: Option<u16>,
    pub food: Option<u8>,
    #[serde(default)]
    pub raw_fish: bool,
    #[serde(default)]
    pub crafted_hotbar: bool,
    pub tool_base: Option<u16>,
}

#[derive(Deserialize)]
pub struct Smelt {
    #[serde(default)]
    pub mining: u8,
    #[serde(default)]
    pub level: u8,
    pub out: u16,
    pub cost: Vec<[u16; 2]>,
}

#[derive(Clone, Deserialize, serde::Serialize)]
pub struct Recipe {
    #[serde(default)]
    pub station: Option<u16>,
    #[serde(default)]
    pub mining: u8,
    pub code: u16,
    pub out: u16,
    pub n: u16,
    pub cost: Vec<[u16; 2]>,
    pub hand_ms: u32,
    pub bench_ms: u32,
    pub level: u8,
}

#[derive(Deserialize)]
pub struct Quest {
    pub id: String,
    #[serde(flatten)]
    pub target: QuestTarget,
    pub goal: u32,
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum QuestTarget {
    Recipe(u16),
    Output(u16),
    Research(String),
}

#[derive(Deserialize)]
pub struct Research {
    pub duration_ms: u32,
    pub level: u8,
    pub fishing_height: Option<f64>,
    pub id: String,
    pub requires: Vec<String>,
    pub cost: Vec<[u16; 2]>,
    pub recipes: Vec<u16>,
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
    pub regrow_ms: i64,
    pub rod_cast_ms: i64,
    pub rod_pull_ms: i64,
    pub roast_ms: i64,
    pub eat_ms: u32,
    pub food_ms: u64,
    pub heal_ms: u64,
    pub hand_lock_ms: i64,
    pub drop_ms: i64,
    pub forecast_ms: u64,
    pub tree_ms: [u64; 2],
}

#[derive(Deserialize)]
pub struct Motion {
    pub walk: f64,
    pub run: f64,
    pub slow: f64,
    pub swim: f64,
    pub hunger: f64,
    pub jump: f64,
    pub swim_jump: f64,
    pub gravity: f64,
    pub water_gravity: f64,
    pub fall: f64,
    pub sink: f64,
    pub step: f64,
    pub precision: f64,
    pub bank_speed: f64,
    pub bank_distance: f64,
    pub vertical_slice: f64,
    pub ledge: f64,
    pub air_steps: u64,
    pub air_cost: f64,
    pub air_recovery: f64,
}

#[derive(Deserialize)]
pub struct PlayerShape {
    pub radius: f64,
    pub height: f64,
    pub eye: f64,
    pub reach: f64,
}

#[derive(Deserialize)]
pub struct Shapes {
    pub pod_door: [f64; 6],
    pub terminal: [f64; 6],
    pub ship: Vec<[f64; 6]>,
    pub workbench: [[i32; 2]; 4],
    pub objects: std::collections::HashMap<String, Vec<f64>>,
    pub player: PlayerShape,
    pub tree: [[f64; 2]; 3],
    pub stump: [f64; 2],
    pub log: LogShape,
}

#[derive(Deserialize)]
pub struct LogShape {
    pub length: f64,
    pub segments: u8,
    pub offset: f64,
    pub centers: Vec<f64>,
    pub part: [f64; 2],
}

#[derive(Deserialize)]
pub struct Inventory {
    pub slots: usize,
    pub empty_hand: u8,
    pub hotbar: usize,
    pub jobs: usize,
    pub output: usize,
}

#[derive(Deserialize)]
pub struct ArmorPiece {
    pub slot: usize,
    pub id: u16,
    pub points: u8,
}

#[derive(Deserialize)]
pub struct Crop {
    pub kind: u8,
    pub fruit: u16,
    pub seed: u16,
    #[serde(rename = "yield")]
    pub count: u16,
}

#[derive(Deserialize)]
pub struct Catalog {
    pub cut_hits: std::collections::HashMap<String, u16>,
    pub crops: Vec<Crop>,
    pub armor: Vec<ArmorPiece>,
    pub logging_level_one: u32,
    pub mining_xp: [u32; 3],
    pub fishing_height: f64,
    pub seed_chance: std::collections::HashMap<String, f64>,
    pub inventory: Inventory,
    pub motion: Motion,
    pub shapes: Shapes,
    pub schema: u16,
    pub ids: std::collections::HashMap<String, u16>,
    pub items: Vec<Item>,
    pub quests: Vec<Quest>,
    pub research: Vec<Research>,
    pub recipes: Vec<Recipe>,
    pub smelts: Vec<Smelt>,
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
pub mod climate;
pub mod generator;
#[cfg(feature = "reference")]
pub mod reference;
pub mod simulation;
pub mod storage;
pub mod transport;
pub mod world;
