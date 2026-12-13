//! Changes to one world travel to a single SQLite writer in submission order.
//! Serialization and the transaction run exclusively on that worker.
use super::{PlayerState, WorldDb};
use crate::{items::Loose, world::Key};
use anyhow::{Result, ensure};
use rusqlite::params;
use std::collections::BTreeMap;

#[derive(Default)]
pub struct Changes {
    pub drops: BTreeMap<String, Option<Loose>>,
    pub players: BTreeMap<String, PlayerState>,
    pub blocks: BTreeMap<(Key, usize), u16>,
    pub revisions: BTreeMap<Key, u64>,
}

impl Changes {
    pub fn is_empty(&self) -> bool {
        self.drops.is_empty()
            && self.players.is_empty()
            && self.blocks.is_empty()
            && self.revisions.is_empty()
    }
    pub fn write(&self, world: &mut WorldDb) -> Result<()> {
        if self.is_empty() {
            return Ok(());
        }
        let tx = world.db.transaction()?;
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
