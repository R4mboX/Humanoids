use super::{SCHEMA, Store, WORLD_DB, connect, now_ms};
use crate::{
    CATALOG,
    world::{Key, Position},
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::Path;
use uuid::Uuid;

pub const GENERATOR: u32 = 13;

#[derive(Clone, Deserialize, Serialize)]
pub struct Map {
    pub id: String,
    pub name: String,
    pub schema: i32,
    pub generator: u32,
    pub seed: i32,
    pub scale: f64,
    pub sea: u8,
    pub created_ms: i64,
    pub calendar_ms: Option<i64>,
    #[serde(default)]
    pub season_shift: Option<usize>,
    pub spawn: Position,
}

impl Map {
    pub fn new(name: &str, seed: i32, scale: f64, sea: u8, spawn: Position) -> Result<Self> {
        let map = Self {
            id: Uuid::new_v4().to_string(),
            name: name.trim().to_owned(),
            schema: SCHEMA,
            generator: GENERATOR,
            seed,
            scale,
            sea,
            created_ms: now_ms(),
            calendar_ms: None,
            season_shift: None,
            spawn,
        };
        map.validate()?;
        Ok(map)
    }

    pub fn validate(&self) -> Result<()> {
        ensure!(
            self.calendar_ms
                .is_none_or(|t| (0..=253402300799000).contains(&t))
                && self.season_shift.is_none_or(|s| s < 4),
            "Ungültiger Kalender"
        );
        ensure!(self.schema == SCHEMA, "Unbekanntes Weltformat");
        ensure!(
            (1..=GENERATOR).contains(&self.generator),
            "Unbekannte Generatorversion {}. Die Welt bleibt unverändert.",
            self.generator
        );
        ensure!(
            !self.name.is_empty() && self.name.chars().count() <= 48,
            "Ungültiger Weltname"
        );
        ensure!(
            (0.7..=2.0).contains(&self.scale) && (21..=36).contains(&self.sea),
            "Ungültige Weltparameter"
        );
        let [x, y, z] = self.spawn;
        ensure!(
            x.abs() <= 100000. && z.abs() <= 100000. && (1.0..94.0).contains(&y),
            "Ungültiger Startort"
        );
        Ok(())
    }
}

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
pub struct Stack {
    #[serde(deserialize_with = "super::saved_item")]
    pub id: u16,
    pub n: u16,
}

#[derive(Clone, PartialEq, Deserialize, Serialize)]
pub struct PlayerState {
    #[serde(default)]
    pub needs_ship: bool,
    #[serde(default)]
    pub ship: Option<crate::world::ship::Ship>,
    pub p: Position,
    #[serde(default)]
    pub yaw: f64,
    #[serde(default)]
    pub pitch: f64,
    pub hp: u8,
    pub air: f64,
    pub food: u8,
    #[serde(default)]
    pub food_ms: u64,
    pub death: String,
    #[serde(default)]
    pub death_at: Option<[i32; 3]>,
    #[serde(default)]
    pub pain_until: i64,
    #[serde(default)]
    pub selected: u8,
    #[serde(default)]
    pub inv_rev: u64,
    #[serde(default)]
    pub results: std::collections::VecDeque<(String, Value)>,
    pub slots: Vec<Option<Stack>>,
    pub gear: [Option<Stack>; 4],
    pub jobs: Vec<crate::crafting::Job>,
    pub xp: u32,
    #[serde(default)]
    pub quests: std::collections::BTreeMap<String, u32>,
    #[serde(default)]
    pub researched: std::collections::BTreeSet<String>,
    #[serde(default)]
    pub mining_xp: u32,
    #[serde(default)]
    pub research: Option<crate::research::Project>,
    #[serde(
        default,
        rename = "fishing_level",
        skip_serializing_if = "Option::is_none"
    )]
    pub(crate) legacy_fishing_level: Option<u8>,
}

impl PlayerState {
    pub fn fresh(spawn: Position) -> Self {
        Self {
            p: spawn,
            needs_ship: false,
            ship: None,
            yaw: 0.,
            pitch: -0.18,
            hp: 100,
            air: 100.,
            food: 100,
            food_ms: 0,
            death: String::new(),
            death_at: None,
            pain_until: 0,
            selected: 0,
            inv_rev: 1,
            results: Default::default(),
            slots: vec![None; CATALOG.inventory.slots],
            gear: [const { None }; 4],
            jobs: Vec::new(),
            xp: 0,
            quests: Default::default(),
            researched: Default::default(),
            mining_xp: 0,
            legacy_fishing_level: None,
            research: None,
        }
    }
}

pub struct WorldDb {
    pub info: Map,
    pub db: Connection,
}

impl WorldDb {
    pub(super) fn open(path: &Path, id: &str) -> Result<Self> {
        let db = connect(path, WORLD_DB, false)?;
        let data: String =
            db.query_row("SELECT data FROM info WHERE row=1", [], |row| row.get(0))?;
        let info: Map = serde_json::from_str(&data)?;
        ensure!(info.id == id, "Welt-ID gehört zu einer anderen Datei");
        info.validate()?;
        Ok(Self { db, info })
    }

    pub fn enter(&mut self, player: &str) -> Result<PlayerState> {
        let tx = self.db.transaction()?;
        let saved: Option<String> = tx
            .query_row("SELECT state FROM players WHERE id=?1", [player], |r| {
                r.get(0)
            })
            .optional()?;
        let state = if let Some(saved) = saved {
            serde_json::from_str(&saved)?
        } else {
            let mut fresh = PlayerState::fresh(self.info.spawn);
            fresh.needs_ship = true;
            tx.execute(
                "INSERT INTO players VALUES(?1,?2)",
                params![player, serde_json::to_string(&fresh)?],
            )?;
            fresh
        };
        ensure!(
            state.selected <= CATALOG.inventory.empty_hand
                && state
                    .gear
                    .iter()
                    .enumerate()
                    .all(|(i, s)| s
                        .is_none_or(|s| PlayerState::piece(i, s.id).is_some() && s.n == 1))
                && state.slots.len() == CATALOG.inventory.slots
                && state
                    .slots
                    .iter()
                    .chain(&state.gear)
                    .flatten()
                    .all(|s| s.valid()),
            "Ungültiger Inventarstand"
        );
        tx.commit()?;
        Ok(state)
    }

    pub fn save_edit(
        &mut self,
        [x, z]: Key,
        index: usize,
        block: Option<u16>,
        rev: u64,
    ) -> Result<()> {
        ensure!(index < crate::chunk_len(), "Ungültiger Blockindex");
        let (index, rev) = (i64::try_from(index)?, i64::try_from(rev)?);
        let tx = self.db.transaction()?;
        if let Some(b) = block {
            ensure!(
                CATALOG.items.iter().any(|i| i.block && i.id == b),
                "Unbekannter Block"
            );
            tx.execute(
                "INSERT OR REPLACE INTO edits VALUES(?,?,?,?)",
                params![x, z, index, b],
            )?;
        } else {
            tx.execute(
                "DELETE FROM edits WHERE x=? AND z=? AND idx=?",
                params![x, z, index],
            )?;
        }
        tx.execute(
            "INSERT OR REPLACE INTO revisions VALUES(?,?,?)",
            params![x, z, rev],
        )?;
        tx.commit()?;
        Ok(())
    }
}

impl Store {
    pub fn create_world(&mut self, map: Map) -> Result<WorldDb> {
        map.validate()?;
        let path = self.world_file(&map.id)?;
        let mut db = connect(&path, WORLD_DB, true)?;
        let tx = db.transaction()?;
        tx.execute(
            "INSERT INTO info VALUES(1,?)",
            [serde_json::to_string(&map)?],
        )?;
        tx.commit()?;
        let tx = self.server.transaction()?;
        tx.execute("INSERT OR REPLACE INTO meta VALUES('world',?)", [&map.id])?;
        tx.commit()?;
        Ok(WorldDb { info: map, db })
    }

    pub fn enter(&self, db: &mut WorldDb, id: &str) -> Result<PlayerState> {
        self.server
            .query_row("SELECT 1 FROM users WHERE id=?", [id], |_| Ok(()))
            .context("Unbekanntes Spielerkonto")?;
        db.enter(id)
    }
}

impl WorldDb {
    /// The base is regenerated each time. The database only contains deviations.
    pub fn overlay(
        &self,
        [x, z]: Key,
        mut chunk: crate::world::Chunk,
    ) -> Result<crate::world::Chunk> {
        let mut edits = self
            .db
            .prepare_cached("SELECT idx,block FROM edits WHERE x=? AND z=?")?;
        let mut changes = edits.query(params![x, z])?;
        while let Some(row) = changes.next()? {
            let index = usize::from(row.get::<_, u16>(0)?);
            let block: u16 = row.get(1)?;
            ensure!(
                index < chunk.blocks.len()
                    && CATALOG.items.iter().any(|i| i.block && i.id == block),
                "Ungültige Blockänderung"
            );
            chunk.edited.insert(index);
            std::sync::Arc::make_mut(&mut chunk.blocks)[index] = block;
        }
        let mut objects = self
            .db
            .prepare_cached("SELECT id,state FROM objects WHERE x=? AND z=? ORDER BY id")?;
        let mut updates = objects.query(params![x, z])?;
        while let Some(row) = updates.next()? {
            let id: String = row.get(0)?;
            chunk.objects.retain(|v| v["id"] != id);
            if let Some(data) = row.get::<_, Option<String>>(1)? {
                let object: Value = serde_json::from_str(&data)?;
                ensure!(object["id"] == id, "Objektkennung stimmt nicht");
                // Retired ground props were never owned inventory.
                if object["kind"] != 6 {
                    chunk.objects.push(object);
                }
            }
        }
        let rev: Option<i64> = self
            .db
            .query_row(
                "SELECT rev FROM revisions WHERE x=? AND z=?",
                params![x, z],
                |row| row.get(0),
            )
            .optional()?;
        chunk.rev = u64::try_from(rev.unwrap_or(1))?;
        chunk.rebuild_obstacles();
        Ok(chunk)
    }

    pub fn chunk(&self, key: Key) -> Result<crate::world::Chunk> {
        let generator = crate::generator::Generator::from_map(&self.info)?;
        self.overlay(key, generator.chunk(key))
    }

    fn load_ships(&self) -> Result<std::collections::BTreeMap<String, crate::world::ship::Ship>> {
        // A ship shares its owner's world save, including deletion and backup.
        let mut ships = std::collections::BTreeMap::new();
        let mut query=self.db.prepare("SELECT id,json_extract(state,'$.ship') FROM players WHERE json_type(state,'$.ship')='object'")?;
        let mut rows = query.query([])?;
        while let Some(row) = rows.next()? {
            ships.insert(
                row.get(0)?,
                serde_json::from_str(&row.get::<_, String>(1)?)?,
            );
        }
        Ok(ships)
    }

    pub fn start(self) -> Result<crate::world::World> {
        Ok(crate::world::World {
            ships: self.load_ships()?,
            rivers: if self.info.generator >= 2 {
                Some(crate::generator::Generator::from_map(&self.info)?)
            } else {
                None
            },
            sea: self.info.sea,
            name: self.info.name.clone(),
            id: self.info.id.clone(),
            spawn: self.info.spawn,
            chunks: Default::default(),
            workshops: self.load_benches()?,
            flow: self.load_flow()?,
            stream: Some(crate::world::stream::Stream::new(self)?),
        })
    }
}
