//! Changes to one world travel to a single SQLite writer in submission order.
//! Serialization and the transaction run exclusively on that worker.
use super::{PlayerState, WorldDb};
use crate::crafting::{Bench, Workshops};
use crate::{
    items::Loose,
    world::{Cell, Key},
};
use anyhow::{Result, ensure};
use rusqlite::params;
use std::collections::BTreeMap;

#[derive(Default)]
pub struct Changes {
    pub objects: BTreeMap<(Key, String), Option<serde_json::Value>>,
    pub benches: BTreeMap<String, Option<Bench>>,
    pub depth: BTreeMap<Cell, u8>,
    pub flow: Option<std::collections::VecDeque<Cell>>,
    pub drops: BTreeMap<String, Option<Loose>>,
    pub exploration: BTreeMap<(String, Key), Vec<u8>>,
    pub clear_map: std::collections::BTreeSet<String>,
    pub players: BTreeMap<String, PlayerState>,
    pub blocks: BTreeMap<(Key, usize), u16>,
    pub revisions: BTreeMap<Key, u64>,
}

impl Changes {
    pub fn is_empty(&self) -> bool {
        self.exploration.is_empty()
            && self.clear_map.is_empty()
            && self.benches.is_empty()
            && self.objects.is_empty()
            && self.depth.is_empty()
            && self.flow.is_none()
            && self.drops.is_empty()
            && self.players.is_empty()
            && self.blocks.is_empty()
            && self.revisions.is_empty()
    }
    pub fn write(&self, world: &mut WorldDb) -> Result<()> {
        if self.is_empty() {
            return Ok(());
        }
        let tx = world.db.transaction()?;
        for (id, bench) in &self.benches {
            if let Some(b) = bench {
                tx.execute(
                    "INSERT OR REPLACE INTO workbenches VALUES(?,?)",
                    params![id, serde_json::to_string(b)?],
                )?;
            } else {
                tx.execute("DELETE FROM workbenches WHERE id=?", [id])?;
            }
        }
        for (([x, z], id), object) in &self.objects {
            let state = object.as_ref().map(serde_json::to_string).transpose()?;
            tx.execute(
                "INSERT OR REPLACE INTO objects VALUES(?,?,?,?)",
                params![x, z, id, state],
            )?;
        }
        if let Some(queue) = &self.flow {
            tx.execute(
                "INSERT OR REPLACE INTO flowqueue VALUES(1,?)",
                [serde_json::to_string(queue)?],
            )?;
        }
        for (&[x, y, z], &depth) in &self.depth {
            if depth == 0 {
                tx.execute(
                    "DELETE FROM flood WHERE x=? AND y=? AND z=?",
                    params![x, y, z],
                )?;
            } else {
                tx.execute(
                    "INSERT OR REPLACE INTO flood VALUES(?,?,?,?)",
                    params![x, y, z, depth],
                )?;
            }
        }
        for (id, item) in &self.drops {
            if let Some(item) = item {
                tx.execute(
                    "INSERT OR REPLACE INTO drops(id,data) VALUES(?,?)",
                    params![id, serde_json::to_string(item)?],
                )?;
            } else {
                tx.execute("DELETE FROM drops WHERE id=?1", [id])?;
            }
        }
        for id in &self.clear_map {
            tx.execute("DELETE FROM exploration WHERE player=?1", [id])?;
        }
        for ((owner, at), bits) in &self.exploration {
            crate::world::atlas::write(&tx, owner, *at, bits)?;
        }
        for (id, player) in &self.players {
            tx.execute(
                "INSERT INTO players(id,state) VALUES(?1,?2)
                ON CONFLICT(id) DO UPDATE SET state=excluded.state",
                params![id, serde_json::to_string(player)?],
            )?;
        }
        for (&[x, z], &rev) in &self.revisions {
            ensure!(
                tx.execute(
                    "INSERT INTO revisions(x,z,rev) VALUES(?1,?2,?3)
                ON CONFLICT(x,z) DO UPDATE SET rev=excluded.rev WHERE excluded.rev>=revisions.rev",
                    params![x, z, i64::try_from(rev)?]
                )? == 1,
                "Weltstand bereits neuer als der Schreibauftrag"
            );
        }
        for (&([x, z], idx), block) in &self.blocks {
            tx.execute(
                "INSERT OR REPLACE INTO edits VALUES(?,?,?,?)",
                params![x, z, i64::try_from(idx)?, block],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
}

impl WorldDb {
    pub fn drops(&self) -> Result<BTreeMap<String, Loose>> {
        let mut drops = BTreeMap::new();
        let mut query = self.db.prepare("SELECT id,data FROM drops")?;
        let mut rows = query.query([])?;
        while let Some(row) = rows.next()? {
            let item: Loose = serde_json::from_str(&row.get::<_, String>(1)?)?;
            ensure!(item.stack.valid(), "Ungültiger Gegenstand");
            drops.insert(row.get(0)?, item);
        }
        Ok(drops)
    }
}

impl WorldDb {
    pub fn load_flow(&self) -> Result<crate::world::flow::Flow> {
        self.db.execute_batch("CREATE TABLE IF NOT EXISTS flood(
            x INTEGER NOT NULL,y INTEGER NOT NULL,z INTEGER NOT NULL,depth INTEGER NOT NULL CHECK(depth BETWEEN 1 AND 4),
            PRIMARY KEY(x,y,z)) STRICT, WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS flowqueue(row INTEGER PRIMARY KEY CHECK(row=1),data TEXT NOT NULL CHECK(json_valid(data))) STRICT;")?;
        let mut f = crate::world::flow::Flow::default();
        let mut query = self.db.prepare("SELECT x,y,z,depth FROM flood")?;
        let mut rows = query.query([])?;
        while let Some(row) = rows.next()? {
            f.depth
                .insert([row.get(0)?, row.get(1)?, row.get(2)?], row.get(3)?);
        }
        let mut q = self.db.prepare("SELECT data FROM flowqueue")?;
        if let Some(row) = q.query([])?.next()? {
            for c in serde_json::from_str::<Vec<Cell>>(&row.get::<_, String>(0)?)? {
                f.enqueue(c)
            }
        }
        Ok(f)
    }
}

impl WorldDb {
    pub fn load_benches(&self) -> Result<Workshops> {
        self.db.execute_batch("CREATE TABLE IF NOT EXISTS workbenches(id TEXT PRIMARY KEY,data TEXT NOT NULL CHECK(json_valid(data))) STRICT;")?;
        let mut all = Workshops::default();
        let mut q = self.db.prepare("SELECT id,data FROM workbenches")?;
        let mut rows = q.query([])?;
        while let Some(r) = rows.next()? {
            let mut b: Bench = serde_json::from_str(&r.get::<_, String>(1)?)?;
            let table = b.kiln.is_none() && b.fire.is_none();
            if table && b.input.is_empty() {
                b.input.resize(8, None);
            }
            let spec = &crate::CATALOG.inventory;
            ensure!(
                b.id == r.get::<_, String>(0)?
                    && b.turn < 4
                    && (!b.mason || table)
                    && b.input.iter().flatten().all(|s| s.valid())
                    && b.kiln
                        .as_ref()
                        .map_or(b.input.len() == if table { 8 } else { 0 }, |k| b
                            .fire
                            .is_none()
                            && b.jobs.is_empty()
                            && b.input.len() == 4
                            && k.valid(&b.input))
                    && b.output.iter().flatten().all(|s| s.valid())
                    && b.output.len()
                        == if b.mason || b.fire.is_some() || b.kiln.is_some() {
                            4
                        } else {
                            spec.output
                        }
                    && b.fire.as_ref().is_none_or(|f| f.wood <= 20
                        && (1..=180000).contains(&f.left)
                        && f.waiting.len() <= 2
                        && (f.waiting.is_empty() || f.meal.is_some())
                        && f.meal
                            .iter()
                            .chain(&f.waiting)
                            .all(|m| crate::items::item(m.raw)
                                .is_some_and(|i| i.raw_fish && (1..=i.stack).contains(&m.count))
                                && (0..=crate::CATALOG.timing.roast_ms).contains(&m.left))
                        && b.jobs.is_empty())
                    && b.jobs.len() <= spec.jobs
                    && b.footprint().iter().all(|c| !all.cells.contains_key(c)),
                "Ungültige Werkbank"
            );
            all.insert(b);
        }
        Ok(all)
    }
}
