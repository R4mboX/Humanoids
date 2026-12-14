use super::*;

impl Store {
    pub fn requested(&self) -> Result<bool> {
        let v: Option<String> = self
            .server
            .query_row("SELECT v FROM meta WHERE k='requested'", [], |r| r.get(0))
            .optional()?;
        Ok(v.as_deref() == Some("start"))
    }

    pub fn request(&self, running: bool) -> Result<()> {
        self.server.execute(
            "INSERT OR REPLACE INTO meta VALUES('requested',?)",
            [if running { "start" } else { "stop" }],
        )?;
        Ok(())
    }

    pub fn worlds(&self) -> Result<Vec<Map>> {
        let mut maps = Vec::new();
        for entry in self.root.join("worlds").read_dir()? {
            let item = entry?;
            let path = item.path();
            if !item.file_type()?.is_file() || path.extension().is_none_or(|s| s != "sqlite") {
                continue;
            }
            let id = path
                .file_stem()
                .and_then(|s| s.to_str())
                .context("Ungültige Weltkennung")?;
            self.world_file(id)?;
            maps.push(WorldDb::open(&path, id)?.info);
        }
        maps.sort_by_key(|m| std::cmp::Reverse(m.created_ms));
        Ok(maps)
    }

    pub fn activate(&self, id: Option<&str>) -> Result<()> {
        if let Some(id) = id {
            WorldDb::open(&self.world_file(id)?, id)?;
            self.server
                .execute("INSERT OR REPLACE INTO meta VALUES('world',?)", [id])?;
        } else {
            self.server
                .execute("DELETE FROM meta WHERE k='world'", [])?;
        }
        Ok(())
    }

    pub fn remove_inactive(&self, id: &str) -> Result<()> {
        ensure!(
            self.active_id()?.as_deref() != Some(id),
            "Aktive Welt ist gesperrt"
        );
        let file = self.world_file(id)?;
        let db = WorldDb::open(&file, id)?;
        db.db
            .execute_batch("PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode=DELETE;")?;
        drop(db);
        fs::remove_file(file)?;
        Ok(())
    }
}
