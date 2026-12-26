//! The signed starter runs from Game/state/starter during the handoff.
//! No downloaded code or path is accepted from a command line or URL.
use crate::{VERSION, manifest::Version, tr};
use anyhow::{Context, Result, bail, ensure};
use std::{
    env,
    fs::{self, File},
    path::Path,
    process::{Child, Command},
    thread,
    time::{Duration, Instant},
};

#[cfg(windows)]
pub const EXE: &str = "Humanoids-Launcher.exe";
#[cfg(unix)]
pub const EXE: &str = "Humanoids-Launcher";
pub const FILES: [&str; 3] = ["Start.txt", "Launcher-Lizenzen.txt", EXE];
const HELP: &str = "--apply-starter";
pub const RESTORE: &str = "--starter-restored";
pub const UPDATED: &str = "--starter-updated";

fn wait_for(child: &mut Child, ready: impl Fn() -> bool) -> Result<()> {
    let until = Instant::now() + Duration::from_secs(20);
    while Instant::now() < until {
        if child.try_wait()?.is_some() {
            break;
        }
        if ready() {
            return Ok(());
        }
        thread::sleep(Duration::from_millis(100));
    }
    let _ = child.kill();
    let _ = child.wait();
    bail!(tr("launcher.update.failed"))
}

pub fn handoff(dir: &Path, expected: Version) -> Result<()> {
    let exe = env::current_exe()?;
    let target = exe.parent().unwrap();
    ensure!(
        exe.file_name() == Some(EXE.as_ref()),
        tr("launcher.update.invalid")
    );
    // Check write access before closing a working launcher.
    let probe = target.join(".humanoids-write-check");
    File::create_new(&probe).context(tr("launcher.update.permission"))?;
    fs::remove_file(probe)?;
    let mut helper = Command::new(dir.join(EXE))
        .arg(HELP)
        .arg(expected.to_string())
        .spawn()?;
    wait_for(&mut helper, || dir.join("ready").exists())
}

fn exchange(dir: &Path, base: &Path) -> Result<()> {
    let backup = dir.join("backup");
    fs::create_dir(&backup)?;
    for name in FILES {
        let path = base.join(name);
        if path.try_exists()? {
            ensure!(
                path.symlink_metadata()?.is_file(),
                tr("launcher.update.invalid")
            );
            fs::copy(path, backup.join(name))?;
        }
        fs::copy(dir.join(name), dir.join(format!("new-{name}")))?;
    }
    // Atomic per-file renames; the executable is replaced last.
    let mut changed = Vec::new();
    let attempt = (|| -> Result<()> {
        for name in FILES {
            let start = Instant::now();
            loop {
                match fs::rename(dir.join(format!("new-{name}")), base.join(name)) {
                    Ok(()) => break,
                    Err(_) if start.elapsed() < Duration::from_secs(5) => {
                        thread::sleep(Duration::from_millis(100))
                    }
                    Err(err) => return Err(err.into()),
                }
            }
            changed.push(name);
        }
        let mut next = Command::new(base.join(EXE)).arg(UPDATED).spawn()?;
        wait_for(&mut next, || dir.join("started").exists())
    })();
    if attempt.is_err() {
        for name in changed.into_iter().rev() {
            if backup.join(name).exists() {
                fs::rename(backup.join(name), base.join(name))?;
            } else {
                fs::remove_file(base.join(name))?;
            }
        }
    }
    attempt
}

pub fn applying() -> bool {
    env::args_os().nth(1).is_some_and(|s| s == HELP)
}
pub fn apply() -> Result<()> {
    let path = env::current_exe()?;
    let dir = path.parent().unwrap();
    ensure!(
        dir.ends_with("Game/state/starter") && env::args().nth(2).as_deref() == Some(VERSION),
        tr("launcher.update.invalid")
    );
    let state = dir.parent().unwrap();
    let base = state.parent().unwrap().parent().unwrap();
    let gate = File::options()
        .create(true)
        .truncate(false)
        .write(true)
        .open(state.join("update.lock"))?;
    gate.try_lock()?;
    let lock = File::options()
        .read(true)
        .write(true)
        .open(state.join("launcher.lock"))?;
    let current = fs::read_to_string(state.join("launcher.txt"))?;
    ensure!(
        current.trim().parse::<Version>()? < VERSION.parse()?,
        tr("launcher.update.invalid")
    );
    File::create_new(dir.join("ready"))?;
    lock.lock()?;
    drop(lock);
    if exchange(dir, base).is_err() {
        fs::write(state.join("launcher.txt"), current)?;
        drop(gate);
        Command::new(base.join(EXE)).arg(RESTORE).spawn()?;
    } else {
        let _ = fs::remove_dir_all(dir.join("backup"));
    }
    Ok(())
}

pub fn check_gate(state: &Path) -> Result<()> {
    if env::args_os().nth(1).is_some_and(|s| s == UPDATED) {
        return Ok(());
    }
    let gate = File::options()
        .create(true)
        .truncate(false)
        .write(true)
        .open(state.join("update.lock"))?;
    gate.try_lock().context(tr("launcher.update.busy"))
}
