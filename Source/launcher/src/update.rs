//! Only state/active.json selects a version. A fully unpacked folder by
//! itself is never treated as a successful installation.
use crate::{
    manifest::Version,
    state::{Game, Home, State, installed_files},
};
use anyhow::{Result, ensure};
use std::{
    fs::{self, File},
    io::ErrorKind,
    path::{Path, PathBuf},
};

fn busy(folder: &Path, version: Version) -> bool {
    // Never truncate or modify a file. Linux refuses a writable handle to
    // a running executable (ETXTBSY). Windows also enforces sharing modes.
    let mut options = File::options();
    options.write(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        options.share_mode(0);
    }
    options
        .open(folder.join(installed_files(version)[0]))
        .is_err_and(|e| e.kind() != ErrorKind::NotFound)
}

impl Home {
    fn ready(&self, v: Version) -> PathBuf {
        self.root.join("state").join(format!("ready-{v}"))
    }
    fn running(&self) -> Result<bool> {
        for dir in fs::read_dir(self.root.join("versions"))? {
            let dir = dir?;
            if dir.file_type()?.is_dir()
                && let Ok(version) = dir.file_name().to_string_lossy().parse::<Version>()
                && busy(&dir.path(), version)
            {
                return Ok(true);
            }
        }
        Ok(false)
    }
    fn commit(&self, state: &mut State, next: State) -> Result<()> {
        self.save(&next)?;
        *state = next;
        Ok(())
    }
    pub fn stage(&self, state: &mut State, game: Game) -> Result<String> {
        ensure!(
            state
                .active
                .as_ref()
                .is_none_or(|a| game.version > a.version)
                && state.failed != Some(game.version),
            "Diese Version ist nicht als Update geeignet"
        );
        self.commit(
            state,
            State {
                pending: Some(game),
                ..state.clone()
            },
        )?;
        self.activate(state)
    }
    fn activate(&self, state: &mut State) -> Result<String> {
        let Some(game) = state.pending.as_ref() else {
            return Ok(String::new());
        };
        if self.running()? {
            return Ok("Spiel läuft. Das Update wird beim nächsten Launcher-Start aktiv.".into());
        }
        if !state.compatible(game) {
            return Ok("Update vorgemerkt. Der Server benötigt eine andere Version.".into());
        }
        if Game::read(&self.folder(game.version)).ok().as_ref() != Some(game) {
            self.commit(
                state,
                State {
                    pending: None,
                    ..state.clone()
                },
            )?;
            return Ok("Unvollständiges Update verworfen. Bitte erneut laden.".into());
        }
        let path = self.ready(game.version);
        if path.try_exists()? {
            fs::remove_file(path)?;
        }
        let previous = if state.awaiting {
            state.previous.clone()
        } else {
            state.active.clone()
        };
        self.commit(
            state,
            State {
                active: Some(game.clone()),
                pending: None,
                previous,
                awaiting: true,
                attempted: false,
                ..state.clone()
            },
        )?;
        Ok("Installation abgeschlossen. Bitte einmal starten.".into())
    }
    pub fn play(&self, state: &mut State) -> Result<()> {
        ensure!(
            !self.running()?,
            "Humanoids läuft bereits. Bitte zuerst beenden."
        );
        let game = state
            .active
            .clone()
            .ok_or_else(|| anyhow::anyhow!("Spiel fehlt"))?;
        ensure!(state.compatible(&game), "Bitte zuerst aktualisieren.");
        if state.awaiting {
            self.commit(
                state,
                State {
                    attempted: true,
                    ..state.clone()
                },
            )?;
        }
        if let Err(e) = self.spawn(&game) {
            self.recover(state)?;
            return Err(e);
        }
        Ok(())
    }

    pub fn recover(&self, state: &mut State) -> Result<String> {
        let mut message = String::new();
        let staging = self.root.join("versions/.install");
        if staging.try_exists()? {
            fs::remove_dir_all(&staging)?;
            message = "Unterbrochene Installation verworfen. Bitte erneut laden.".into();
        }
        if state.awaiting
            && let Some(game) = &state.active
        {
            if fs::read_to_string(self.ready(game.version))
                .is_ok_and(|s| s == game.version.to_string())
            {
                self.commit(
                    state,
                    State {
                        previous: None,
                        awaiting: false,
                        attempted: false,
                        ..state.clone()
                    },
                )?;
            } else if state.attempted && !self.running()? {
                if let Some(old) = state.previous.as_ref()
                    && Game::read(&self.folder(old.version)).ok().as_ref() == Some(old)
                {
                    self.commit(
                        state,
                        State {
                            active: Some(old.clone()),
                            failed: Some(game.version),
                            previous: None,
                            awaiting: false,
                            attempted: false,
                            ..state.clone()
                        },
                    )?;
                    message = "Fehlstart. Die vorige Version ist wieder ausgewählt.".into();
                } else {
                    message =
                        "Start nicht bestätigt. Bitte erneut starten oder ein neues Paket laden."
                            .into();
                }
            }
        }
        if state.pending.is_some() {
            message = self.activate(state)?;
        }
        // Cleanup is optional. Locked files can be revisited at the next launch.
        let _ = self.prune(state);
        Ok(message)
    }
    fn prune(&self, state: &State) -> Result<()> {
        let keep = [
            state.active.as_ref(),
            state.previous.as_ref(),
            state.pending.as_ref(),
        ];
        let mut removed = 0;
        for entry in fs::read_dir(self.root.join("versions"))? {
            let entry = entry?;
            let Ok(v) = entry.file_name().to_string_lossy().parse::<Version>() else {
                continue;
            };
            let dir = entry.path();
            if !entry.file_type()?.is_dir()
                || keep.iter().flatten().any(|g| g.version == v)
                || !dir.join(".managed").is_file()
                || busy(&dir, v)
            {
                continue;
            }
            let [binary, data, helper] = installed_files(v);
            for file in [
                binary,
                helper,
                data,
                "Lizenzen.txt",
                "Start.txt",
                "build.json",
                ".managed",
            ] {
                let path = dir.join(file);
                if path.try_exists()? {
                    fs::remove_file(path)?;
                }
            }
            let _ = fs::remove_dir(&dir);
            let _ = fs::remove_file(self.ready(v));
            removed += 1;
            if removed == 3 {
                break;
            }
        }
        Ok(())
    }
}
