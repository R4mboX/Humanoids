//! One folder per completed run. Names of data files are derived here, never
//! supplied by a manifest. Publication and full recovery use sibling renames.
use super::*;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::io::{self, Write};

pub const AUTO_MS: i64 = 6 * 60 * 60 * 1000;
const KEEP: usize = 14;

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Auto,
    Manual,
    Pre,
}

#[derive(Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Run {
    pub id: Uuid,
    pub kind: Kind,
    pub created_ms: i64,
    pub world: Option<String>,
    pub generator: Option<u32>,
    pub version: String,
    pub schema: i32,
    pub format: u8,
}

#[derive(Serialize, Deserialize)]
pub struct Manifest {
    pub run: Run,
    pub role: String,
    pub bytes: u64,
    pub sha256: String,
}

fn checksum(path: &Path) -> Result<String> {
    let mut sha = Sha256::new();
    io::copy(&mut File::open(path)?, &mut sha)?;
    Ok(format!("{:x}", sha.finalize()))
}

#[cfg(unix)]
pub fn free_bytes(dir: &Path) -> Result<u64> {
    use std::{ffi::CString, mem::MaybeUninit, os::unix::ffi::OsStrExt};
    let path = CString::new(dir.as_os_str().as_bytes())?;
    let mut data = MaybeUninit::<libc::statvfs>::uninit();
    // SAFETY: path is a terminated local string, statvfs writes one complete
    // structure on success. Never read uninitialized bytes on failure.
    let info = unsafe {
        if libc::statvfs(path.as_ptr(), data.as_mut_ptr()) != 0 {
            return Err(io::Error::last_os_error().into());
        }
        data.assume_init()
    };
    let available = u128::from(info.f_bavail) * u128::from(info.f_frsize);
    Ok(available.min(u128::from(u64::MAX)) as u64)
}

#[cfg(unix)]
fn reserve(dir: &Path, bytes: u64) -> Result<()> {
    ensure!(
        u128::from(free_bytes(dir)?) >= u128::from(bytes) * 2 + 268435456,
        "Zu wenig freier Speicherplatz"
    );
    Ok(())
}

#[cfg(not(unix))]
fn reserve(_dir: &Path, _bytes: u64) -> Result<()> {
    bail!("Speicherprüfung nur auf dem Linux-Server verfügbar")
}

fn size(db: &Connection) -> Result<u64> {
    Ok(u64::try_from(db.query_row(
        "SELECT page_count * page_size FROM pragma_page_count(),pragma_page_size()",
        [],
        |r| r.get::<_, i64>(0),
    )?)?)
}

fn location(dir: &Path, world: Option<&str>) -> Result<PathBuf> {
    if let Some(id) = world {
        ensure!(Uuid::parse_str(id)?.to_string() == id, "Ungültige Welt-ID");
        Ok(dir.join("worlds").join(format!("{id}.sqlite")))
    } else {
        Ok(dir.join("server.sqlite"))
    }
}

fn capture(dir: &Path, run: &Run, db: &Connection, is_world: bool) -> Result<()> {
    let role = if is_world { "world" } else { "server" };
    let path = location(dir, if is_world { run.world.as_deref() } else { None })?;
    snapshot(db, &path)?;
    let entry = Manifest {
        run: run.clone(),
        role: role.to_owned(),
        bytes: path.metadata()?.len(),
        sha256: checksum(&path)?,
    };
    let mut file = File::create_new(dir.join(format!("{role}.json")))?;
    file.write_all(&serde_json::to_vec_pretty(&entry)?)?;
    file.sync_all()?;
    Ok(())
}

fn read(dir: &Path, role: &str) -> Result<Manifest> {
    let file = dir.join(format!("{role}.json"));
    ensure!(file.metadata()?.len() < 16384, "Manifest zu groß");
    let entry: Manifest = serde_json::from_slice(&fs::read(file)?)?;
    let running = crate::protocol::release(crate::VERSION).context("Ungültige Spielversion")?;
    ensure!(
        entry.role == role
            && entry.run.format == 1
            && entry.run.schema == SCHEMA
            && crate::protocol::release(&entry.run.version)
                .is_some_and(|version| ([0, 4, 0]..=running).contains(&version)),
        "Unbekanntes oder neueres Sicherungsformat"
    );
    Ok(entry)
}

fn verify(path: &Path, entry: &Manifest, kind: i32) -> Result<Connection> {
    ensure!(
        path.symlink_metadata()?.is_file()
            && path.metadata()?.len() == entry.bytes
            && checksum(path)? == entry.sha256,
        "Prüfsumme oder Dateigröße stimmt nicht"
    );
    let db = readonly(path)?;
    let app: i32 = db.query_row("PRAGMA application_id", [], |row| row.get(0))?;
    let schema: i32 = db.query_row("PRAGMA user_version", [], |row| row.get(0))?;
    ensure!(
        app == kind && schema == SCHEMA,
        "Falscher Datenbanktyp oder Formatstand"
    );
    Ok(db)
}

struct Pair {
    server: Connection,
    world: Option<(Connection, Map)>,
    bytes: u64,
}

impl Pair {
    fn open(dir: &Path) -> Result<Self> {
        let entry = read(dir, "server")?;
        let server = verify(&location(dir, None)?, &entry, SERVER_DB)?;
        let id: Option<String> = server
            .query_row("SELECT v FROM meta WHERE k='world'", [], |r| r.get(0))
            .optional()?;
        ensure!(
            id == entry.run.world,
            "Server und Weltverweis passen nicht zusammen"
        );
        let mut bytes = entry.bytes;
        let world = if let Some(id) = &id {
            let record = read(dir, "world")?;
            ensure!(
                entry.run == record.run,
                "Server und Welt aus verschiedenen Sicherungsläufen"
            );
            let db = verify(&location(dir, Some(id))?, &record, WORLD_DB)?;
            let info: String =
                db.query_row("SELECT data FROM info WHERE row=1", [], |r| r.get(0))?;
            let map: Map = serde_json::from_str(&info)?;
            map.validate()?;
            ensure!(
                map.id == *id && Some(map.generator) == entry.run.generator,
                "Falsche Welt oder Generatorversion"
            );
            bytes = bytes.checked_add(record.bytes).context("Ungültige Größe")?;
            Some((db, map))
        } else {
            ensure!(
                entry.run.generator.is_none() && !dir.join("world.json").exists(),
                "Verwaistes Weltmanifest"
            );
            None
        };
        Ok(Self {
            server,
            world,
            bytes,
        })
    }
}

impl Store {
    pub fn backup(&self) -> Result<PathBuf> {
        self.backup_as(Kind::Manual)
    }

    pub fn backup_as(&self, kind: Kind) -> Result<PathBuf> {
        let root = self.root.join("backups");
        private_dir(&root)?;
        let map = self.active_world()?;
        let id = self.active_id()?;
        ensure!(
            map.is_some() == id.is_some(),
            "Aktive Welt fehlt. Sicherung unvollständig."
        );
        reserve(
            &root,
            size(&self.server)?
                + if let Some(world) = &map {
                    size(&world.db)?
                } else {
                    0
                },
        )?;
        let run = Run {
            id: Uuid::new_v4(),
            kind,
            created_ms: now_ms(),
            world: id,
            generator: map.as_ref().map(|w| w.info.generator),
            version: crate::VERSION.into(),
            schema: SCHEMA,
            format: 1,
        };
        let name = format!("{}-{}", run.created_ms, run.id);
        let stage = root.join(format!(".{name}"));
        let target = root.join(name);
        private_dir(&stage)?;
        let result = (|| -> Result<()> {
            capture(&stage, &run, &self.server, false)?;
            if let Some(world) = map {
                private_dir(&stage.join("worlds"))?;
                capture(&stage, &run, &world.db, true)?;
                File::open(stage.join("worlds"))?.sync_all()?;
            }
            File::open(&stage)?.sync_all()?;
            fs::rename(&stage, &target)?;
            File::open(&root)?.sync_all()?;
            Ok(())
        })();
        if result.is_err() {
            let _ = fs::remove_dir_all(&stage);
        }
        result?;
        if kind == Kind::Auto {
            self.server.execute(
                "INSERT OR REPLACE INTO meta VALUES('lastAuto',?1)",
                [run.created_ms.to_string()],
            )?;
            prune(&root)?;
        }
        Ok(target)
    }

    pub fn next_auto(&self) -> Result<i64> {
        let last: Option<String> = self
            .server
            .query_row("SELECT v FROM meta WHERE k='lastAuto'", [], |row| {
                row.get(0)
            })
            .optional()?;
        Ok(last
            .map(|s| s.parse::<i64>())
            .transpose()?
            .unwrap_or(0)
            .saturating_add(AUTO_MS))
    }

    pub fn restore_world(&mut self, source: &Path) -> Result<Map> {
        let pair = Pair::open(source)?;
        let (db, mut map) = pair.world.context("Keine Welt in der Sicherung")?;
        reserve(&self.root, pair.bytes)?;
        self.backup_as(Kind::Pre)?;
        reserve(&self.root, pair.bytes)?;
        map.id = Uuid::new_v4().to_string();
        let file = self.world_file(&map.id)?;
        snapshot(&db, &file)?;
        let world = connect(&file, WORLD_DB, false)?;
        world.execute(
            "UPDATE info SET data=? WHERE row=1",
            [serde_json::to_string(&map)?],
        )?;
        check(&world)?;
        drop(world);
        WorldDb::open(&file, &map.id)?;
        self.server
            .execute("INSERT OR REPLACE INTO meta VALUES('world',?)", [&map.id])?;
        Ok(map)
    }
}

/// Keep complete pairs together. A server-only run has its own retention count.
fn prune(root: &Path) -> Result<()> {
    let mut runs = Vec::new();
    for dir in root.read_dir()? {
        let dir = dir?;
        if !dir.file_type()?.is_dir() {
            continue;
        }
        let Ok(m) = read(&dir.path(), "server") else {
            continue;
        };
        if m.run.kind != Kind::Auto
            || dir.file_name() != format!("{}-{}", m.run.created_ms, m.run.id).as_str()
        {
            continue;
        }
        if m.run.world.is_some() && !read(&dir.path(), "world").is_ok_and(|w| w.run == m.run) {
            continue;
        }
        runs.push((m.run.created_ms, dir.path(), m.run.world));
    }
    runs.sort_unstable_by(|a, b| b.cmp(a));
    let mut counters = [0, 0];
    for (_, dir, world) in runs {
        let count = &mut counters[usize::from(world.is_some())];
        *count += 1;
        if *count <= KEEP {
            continue;
        }
        if let Some(id) = world {
            fs::remove_file(location(&dir, Some(&id))?)?;
            fs::remove_file(dir.join("world.json"))?;
            fs::remove_dir(dir.join("worlds"))?;
        }
        fs::remove_file(location(&dir, None)?)?;
        fs::remove_file(dir.join("server.json"))?;
        fs::remove_dir(dir)?;
    }
    Ok(())
}

pub fn restore_full(source: &Path, target: &Path) -> Result<()> {
    ensure!(!target.try_exists()?, "Ziel muss neu sein");
    let pair = Pair::open(source)?;
    let parent = target
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    reserve(parent, pair.bytes)?;
    let stage = parent.join(format!(".restore-{}", Uuid::new_v4()));
    private_dir(&stage)?;
    let result = (|| -> Result<()> {
        snapshot(&pair.server, &stage.join("server.sqlite"))?;
        if let Some((db, info)) = pair.world {
            private_dir(&stage.join("worlds"))?;
            snapshot(&db, &location(&stage, Some(&info.id))?)?;
        }
        let restored = Store::open(&stage)?;
        restored.server.execute_batch(
            "BEGIN IMMEDIATE;
            DELETE FROM sessions; DELETE FROM permits; DELETE FROM resets;
            INSERT OR REPLACE INTO meta VALUES('requested','stop'); COMMIT;",
        )?;
        check(&restored.server)?;
        restored.active_world()?;
        drop(restored);
        ensure!(!target.try_exists()?, "Ziel bereits vorhanden");
        fs::rename(&stage, target)?;
        File::open(parent)?.sync_all()?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_dir_all(stage);
    }
    result
}

impl Store {
    /// Public identifiers are run UUIDs. Paths never cross the control API.
    pub fn backups(&self) -> Result<Vec<serde_json::Value>> {
        use serde_json::json;
        let root = self.root.join("backups");
        if !root.try_exists()? {
            return Ok(Vec::new());
        }
        let mut rows = Vec::new();
        for item in root.read_dir()? {
            let item = item?;
            if !item.file_type()?.is_dir() || item.file_name().to_string_lossy().starts_with('.') {
                continue;
            }
            let path = item.path();
            let entry = (|| -> Result<_> {
                let server = read(&path, "server")?;
                let run = &server.run;
                ensure!(
                    path == root.join(format!("{}-{}", run.created_ms, run.id)),
                    "Sicherungskennung"
                );
                ensure!(
                    location(&path, None)?.metadata()?.len() == server.bytes,
                    "Kontensicherung"
                );
                let mut world_bytes = 0;
                if let Some(id) = &run.world {
                    let world = read(&path, "world")?;
                    ensure!(
                        &world.run == run
                            && location(&path, Some(id))?.metadata()?.len() == world.bytes,
                        "Weltsicherung"
                    );
                    world_bytes = world.bytes;
                }
                Ok(
                    json!({"run":run,"server_bytes":server.bytes,"world_bytes":world_bytes,"state":"complete"}),
                )
            })();
            rows.push(entry.unwrap_or_else(|_| json!({"state":"invalid"})));
        }
        rows.sort_by_key(|r| std::cmp::Reverse(r["run"]["created_ms"].as_i64()));
        Ok(rows)
    }

    pub fn restore_run(&mut self, id: Uuid) -> Result<Map> {
        let runs = self.backups()?;
        let ts = runs
            .iter()
            .find(|r| r["run"]["id"] == id.to_string())
            .and_then(|r| r["run"]["created_ms"].as_i64())
            .context("Sicherung fehlt oder ist unvollständig")?;
        self.restore_world(&self.root.join("backups").join(format!("{ts}-{id}")))
    }
}
