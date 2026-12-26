use crate::{
    VERSION,
    manifest::{PLATFORM, Seen, Version},
};
use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};
use std::{
    env,
    fs::{self, File},
    io::Write,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
};

#[cfg(windows)]
pub const GAME: &str = "Humanoids.exe";
#[cfg(not(windows))]
pub const GAME: &str = "Humanoids.x86_64";

// Keep the previous game playable until its replacement has started.
pub(crate) fn installed_files(version: Version) -> [&'static str; 3] {
    if version < "0.5.15".parse().unwrap() {
        let game = if cfg!(windows) {
            "R4Craft.exe"
        } else {
            "R4Craft.x86_64"
        };
        [game, "R4Craft.pck", "R4Vault.exe"]
    } else {
        [GAME, "Humanoids.pck", "HumanoidsVault.exe"]
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct Game {
    pub version: Version,
    pub protocols: Vec<u32>,
    pub commit: String,
}

impl Game {
    pub fn read(folder: &Path) -> Result<Self> {
        let bytes = fs::read(folder.join("build.json"))?;
        let meta: serde_json::Value = serde_json::from_slice(&bytes)?;
        let game: Self = serde_json::from_slice(&bytes)?;
        ensure!(
            meta["schema"] == 1
                && meta["platform"] == PLATFORM
                && meta["arch"] == "x86_64"
                && meta["tag"] == format!("v{}", game.version)
                && meta["catalog"].is_u64()
                && !game.protocols.is_empty(),
            crate::tr("launcher.wrong_game")
        );
        #[cfg(not(feature = "rehearsal"))]
        ensure!(meta["trial"] == false, crate::tr("launcher.trial"));
        let [binary, data, _helper] = installed_files(game.version);
        for name in [binary, data, "Lizenzen.txt", "Start.txt"] {
            ensure!(
                folder.join(name).symlink_metadata()?.is_file(),
                crate::tr("launcher.game_missing")
            );
        }
        #[cfg(windows)]
        ensure!(
            folder.join(_helper).symlink_metadata()?.is_file(),
            crate::tr("launcher.helper")
        );
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            ensure!(
                folder.join(binary).metadata()?.permissions().mode() & 0o100 != 0,
                crate::tr("launcher.permissions")
            );
        }
        Ok(game)
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Server {
    pub protocol: u32,
    pub minimum: Version,
}
impl Server {
    pub fn supports(&self, version: Version, protocols: &[u32]) -> bool {
        version >= self.minimum && protocols.contains(&self.protocol)
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    pub active: Option<Game>,
    pub previous: Option<Game>,
    pub pending: Option<Game>,
    pub awaiting: bool,
    pub attempted: bool,
    pub failed: Option<Version>,
    pub server: Option<Server>,
    #[serde(rename = "seen")]
    pub legacy_seen: Option<Seen>,
    #[serde(rename = "humanoids_seen")]
    pub seen: Option<Seen>,
}
impl State {
    pub fn compatible(&self, game: &Game) -> bool {
        self.server
            .as_ref()
            .is_none_or(|s| s.supports(game.version, &game.protocols))
    }
}

pub struct Home {
    pub root: PathBuf,
    pub releases: PathBuf,
    launcher: PathBuf,
    _lock: File,
}
#[cfg(unix)]
fn desktop() -> Result<PathBuf> {
    let home = PathBuf::from(env::var_os("HOME").context(crate::tr("launcher.home"))?);
    let config = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home.join(".config"));
    let dirs = fs::read_to_string(config.join("user-dirs.dirs")).unwrap_or_default();
    let desktop = dirs
        .lines()
        .find_map(|line| line.trim().strip_prefix("XDG_DESKTOP_DIR="))
        .map(|s| s.trim().trim_matches('"'))
        .map(|s| match s.strip_prefix("$HOME/") {
            Some(relative) => home.join(relative),
            None => PathBuf::from(s),
        })
        .unwrap_or_else(|| home.join("Desktop"));
    ensure!(
        desktop.is_absolute() && desktop != home,
        crate::tr("launcher.desktop")
    );
    Ok(desktop)
}

fn replace(path: &Path, bytes: &[u8]) -> Result<()> {
    let next = path.with_extension("new");
    let mut file = File::create(&next)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    drop(file);
    fs::rename(&next, path)?;
    #[cfg(unix)]
    File::open(path.parent().unwrap())?.sync_all()?;
    Ok(())
}

impl Home {
    pub fn open() -> Result<(Self, State)> {
        let launcher = env::current_exe()?;
        let base = launcher.parent().context(crate::tr("launcher.root"))?;
        let root = base.join("Game");
        let releases = base.join("Releases");
        if root.exists() && fs::read_dir(&root)?.next().is_some() {
            ensure!(
                root.join("state/launcher.lock").is_file()
                    || root.join("state/launcher.txt").is_file(),
                crate::tr("launcher.directory")
            );
        }
        for dir in [
            root.join("state"),
            root.join("versions"),
            root.join("diagnose"),
            releases.clone(),
        ] {
            fs::create_dir_all(dir).context(crate::tr("launcher.writable"))?;
        }
        let lock = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(root.join("state/launcher.lock"))?;
        lock.try_lock().context(crate::tr("launcher.opened"))?;
        crate::starter::check_gate(&root.join("state"))?;
        let home = Self {
            root,
            releases,
            launcher,
            _lock: lock,
        };
        let path = home.root.join("state/active.json");
        let state = if path.try_exists()? {
            serde_json::from_slice(&fs::read(path)?)?
        } else {
            State::default()
        };
        Ok((home, state))
    }
    pub fn save(&self, state: &State) -> Result<()> {
        replace(
            &self.root.join("state/active.json"),
            &serde_json::to_vec_pretty(state)?,
        )
    }
    pub fn folder(&self, v: Version) -> PathBuf {
        self.root.join("versions").join(v.to_string())
    }
    pub fn register(&self) -> Result<()> {
        let marker = self.root.join("state/launcher.txt");
        if let Ok(v) = fs::read_to_string(&marker)
            && v.trim().parse::<Version>()? > VERSION.parse::<Version>()?
        {
            bail!(crate::tr("launcher.newer"))
        }
        replace(&marker, VERSION.as_bytes())
    }
    pub fn spawn(&self, game: &Game) -> Result<Child> {
        let folder = self.folder(game.version);
        ensure!(Game::read(&folder)? == *game, crate::tr("launcher.state"));
        let log = File::create(self.root.join("diagnose/spiel.log"))?;
        let mut cmd = Command::new(folder.join(installed_files(game.version)[0]));
        cmd.current_dir(folder)
            .stdin(Stdio::null())
            .stderr(log.try_clone()?)
            .stdout(log);
        #[cfg(feature = "rehearsal")]
        {
            let path =
                env::var("HUMANOIDS_TEST_GAME_CA").context(crate::tr("launcher.certificate"))?;
            cmd.args([
                "--audio-driver",
                "Dummy",
                "--",
                &format!("--local-ca={path}"),
            ]);
        }
        cmd.spawn().context(crate::tr("launcher.start"))
    }
    #[cfg(unix)]
    pub fn shortcut(&self) -> Result<()> {
        let folder = desktop()?;
        fs::create_dir_all(&folder)?;
        let icon = self.root.join("state/Humanoids.svg");
        replace(&icon, include_bytes!("../launcher.svg"))?;
        let exe = &self.launcher;
        let path = exe.to_str().context(crate::tr("launcher.path"))?;
        ensure!(
            !path.contains(['\n', '\r', '"', '`', '$', '\\']),
            crate::tr("launcher.menu_path")
        );
        let entry = format!(
            "[Desktop Entry]\nType=Application\nName=Humanoids\nExec=\"{}\"\nIcon={}\nCategories=Game;\nTerminal=false\n",
            path.replace('%', "%%"),
            icon.display()
        );
        use std::os::unix::fs::PermissionsExt;
        let shortcut = folder.join("Humanoids.desktop");
        replace(&shortcut, entry.as_bytes())?;
        fs::set_permissions(shortcut, fs::Permissions::from_mode(0o755))?;
        Ok(())
    }
}

#[cfg(windows)]
impl Home {
    pub fn shortcut(&self) -> Result<()> {
        use windows::{
            Win32::{
                System::Com::{
                    CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance,
                    CoInitializeEx, CoTaskMemFree, CoUninitialize, IPersistFile,
                },
                UI::Shell::{
                    FOLDERID_Desktop, IShellLinkW, KF_FLAG_DEFAULT, SHGetKnownFolderPath, ShellLink,
                },
            },
            core::{HSTRING, Interface},
        };
        let binary = HSTRING::from(self.launcher.as_os_str());
        // All COM objects are local to the same apartment and dropped before teardown.
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
            let result = (|| -> Result<()> {
                let desktop = SHGetKnownFolderPath(&FOLDERID_Desktop, KF_FLAG_DEFAULT, None)?;
                let folder = PathBuf::from(desktop.to_hstring().to_os_string());
                CoTaskMemFree(Some(desktop.0.cast()));
                let target = HSTRING::from(folder.join("Humanoids.lnk").as_os_str());
                let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
                link.SetPath(&binary)?;
                link.SetIconLocation(&binary, 0)?;
                let file: IPersistFile = link.cast()?;
                file.Save(&target, true)?;
                Ok(())
            })();
            CoUninitialize();
            result
        }
    }
}
