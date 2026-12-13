//! Exclusive ownership of a data directory. No I/O is performed by the simulation.
use std::{
    fs::{self, File},
    io,
    path::{Path, PathBuf},
};

pub struct Store {
    pub root: PathBuf,
    _lock: File,
}

impl Store {
    pub fn open(path: &Path) -> io::Result<Self> {
        fs::create_dir_all(path)?;
        let root = path.canonicalize()?;
        let lock = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(root.join("r4craft.lock"))?;
        lock.try_lock().map_err(|error| {
            io::Error::other(format!(
                "Datenverzeichnis kann nicht gesperrt werden: {error}"
            ))
        })?;
        Ok(Self { root, _lock: lock })
    }
}
