//! Exclusive ownership, schema initialization and standalone SQLite snapshots.
//! The simulation never opens a database or reads a file.
pub mod backup;
mod import;
mod management;
mod maps;
pub mod save;
use anyhow::{Context, Result, bail, ensure};
pub use maps::{GENERATOR, Map, PlayerState, Stack, WorldDb};
use rusqlite::{Connection, OpenFlags, OptionalExtension};
use std::{
    fs::{self, File},
    path::{Path, PathBuf},
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use uuid::Uuid;

const SERVER_DB: i32 = 0x52345304;
const WORLD_DB: i32 = 0x52345704;
const SCHEMA: i32 = 1;

// Normalize stored IDs before validating slots, loose stacks and reservations.
// Only the item field changes, never an amount or a world block.
fn current_item(id: u16) -> u16 {
    if id == 96 {
        crate::CATALOG.ids["rock"]
    } else {
        id
    }
}

fn saved_item<'de, D: serde::Deserializer<'de>>(data: D) -> Result<u16, D::Error> {
    serde::Deserialize::deserialize(data).map(current_item)
}

pub(crate) fn saved_cost<'de, D: serde::Deserializer<'de>>(
    data: D,
) -> Result<Vec<[u16; 2]>, D::Error> {
    let mut cost: Vec<[u16; 2]> = serde::Deserialize::deserialize(data)?;
    for [id, _] in &mut cost {
        *id = current_item(*id);
    }
    Ok(cost)
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}

pub struct Store {
    pub root: PathBuf,
    pub server: Connection,
    pub climate: tokio::sync::watch::Sender<crate::climate::Control>,
    _lock: File,
}

fn private_dir(path: &Path) -> Result<()> {
    let mut builder = fs::DirBuilder::new();
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder.recursive(true).create(path)?;
    Ok(())
}

pub fn check(db: &Connection) -> Result<()> {
    let status: String = db.query_row("PRAGMA integrity_check", [], |row| row.get(0))?;
    ensure!(status == "ok", "Integritätsprüfung fehlgeschlagen");
    ensure!(
        !db.prepare("PRAGMA foreign_key_check")?.exists([])?,
        "Ungültige Verweise"
    );
    Ok(())
}

/// Standalone snapshots only. Immutable mode also prevents side files in the backup directory.
pub fn readonly(path: &Path) -> Result<Connection> {
    let source = path.canonicalize()?;
    for suffix in ["-wal", "-journal"] {
        let mut side = source.as_os_str().to_os_string();
        side.push(suffix);
        let side = Path::new(&side);
        ensure!(
            !side.try_exists()? || side.metadata()?.len() == 0,
            "Keine eigenständige SQLite-Sicherung"
        );
    }
    let file = source
        .to_str()
        .context("Ungültiger Sicherungspfad")?
        .replace('%', "%25")
        .replace('?', "%3F")
        .replace('#', "%23");
    let uri = format!("file:{file}?mode=ro&immutable=1");
    let db = Connection::open_with_flags(
        uri,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_URI,
    )?;
    db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;")?;
    check(&db)?;
    Ok(db)
}

fn connect(path: &Path, kind: i32, create: bool) -> Result<Connection> {
    if create {
        let mut options = File::options();
        options.create_new(true).write(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        options.open(path)?;
    }
    let mut db = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_WRITE)?;
    db.busy_timeout(Duration::from_secs(3))?;
    db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA foreign_keys=ON;")?;
    if create {
        let tx = db.transaction()?;
        tx.execute_batch(if kind == SERVER_DB {
            include_str!("storage/accounts.sql")
        } else {
            include_str!("storage/world.sql")
        })?;
        tx.pragma_update(None, "application_id", kind)?;
        tx.pragma_update(None, "user_version", SCHEMA)?;
        tx.commit()?;
    }
    let version: i32 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    let app: i32 = db.query_row("PRAGMA application_id", [], |r| r.get(0))?;
    ensure!(
        app == kind && version == SCHEMA,
        "Unbekannte Datenbank oder Formatversion. Separate 0.4-Ablage erforderlich."
    );
    db.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;")?;
    Ok(db)
}

fn snapshot(db: &Connection, target: &Path) -> Result<()> {
    ensure!(!target.try_exists()?, "Sicherung existiert bereits");
    db.backup(rusqlite::MAIN_DB, target, rusqlite::backup::NO_PROGRESS)?;
    Connection::open(target)?.execute_batch("PRAGMA journal_mode=DELETE;")?;
    File::open(target)?.sync_all()?;
    readonly(target)?;
    Ok(())
}

impl Store {
    pub fn open(path: &Path) -> Result<Self> {
        private_dir(path)?;
        let root = path.canonicalize()?;
        let lock = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(root.join("humanoids.lock"))?;
        lock.try_lock()
            .context("Datenverzeichnis kann nicht gesperrt werden")?;
        let path = root.join("server.sqlite");
        let maps = root.join("worlds");
        let fresh = !path.try_exists()?;
        if fresh && maps.try_exists()? && maps.read_dir()?.next().is_some() {
            bail!("Serverdaten fehlen in einer vorhandenen Weltablage");
        }
        let server = connect(&path, SERVER_DB, fresh)?;
        private_dir(&maps)?;
        let store = Self {
            root,
            climate: tokio::sync::watch::Sender::new(crate::climate::Control::read(&server)?),
            server,
            _lock: lock,
        };
        store.finish_erasure()?;
        Ok(store)
    }

    // Repeatable after an interruption between the account and world commits.
    pub(crate) fn finish_erasure(&self) -> Result<()> {
        let pending = self
            .server
            .prepare("SELECT v FROM meta WHERE k GLOB 'erase:*'")?
            .query_map([], |r| r.get::<_, String>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        if pending.is_empty() {
            return Ok(());
        }
        for map in self.worlds()? {
            let mut world = WorldDb::open(&self.world_file(&map.id)?, &map.id)?;
            let tx = world.db.transaction()?;
            for id in &pending {
                tx.execute("DELETE FROM players WHERE id=?", [id])?;
            }
            tx.commit()?;
        }
        for id in pending {
            self.server
                .execute("DELETE FROM meta WHERE k='erase:' || ?", [id])?;
        }
        Ok(())
    }

    pub fn active_id(&self) -> Result<Option<String>> {
        Ok(self
            .server
            .query_row("SELECT v FROM meta WHERE k='world'", [], |r| r.get(0))
            .optional()?)
    }

    pub fn active_world(&self) -> Result<Option<WorldDb>> {
        let Some(id) = self.active_id()? else {
            return Ok(None);
        };
        let path = self.world_file(&id)?;
        if !path.try_exists()? {
            return Ok(None);
        }
        Ok(Some(WorldDb::open(&path, &id)?))
    }

    fn world_file(&self, id: &str) -> Result<PathBuf> {
        ensure!(Uuid::parse_str(id)?.to_string() == id, "Ungültige Welt-ID");
        Ok(self.root.join("worlds").join(format!("{id}.sqlite")))
    }
}
