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
#[cfg(windows)]
pub const LAUNCHER: &str = "Humanoids-Launcher.exe";
#[cfg(not(windows))]
pub const LAUNCHER: &str = "Humanoids-Launcher";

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
            "Spielpaket für diese Plattform ungeeignet"
        );
        #[cfg(not(feature = "rehearsal"))]
        ensure!(meta["trial"] == false, "Probeversion im Spielpaket");
        let [binary, data, _helper] = installed_files(game.version);
        for name in [binary, data, "Lizenzen.txt", "Start.txt"] {
            ensure!(
                folder.join(name).symlink_metadata()?.is_file(),
                "Spieldatei fehlt"
            );
        }
        #[cfg(windows)]
        ensure!(
            folder.join(_helper).symlink_metadata()?.is_file(),
            "Windows-Helfer fehlt"
        );
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            ensure!(
                folder.join(binary).metadata()?.permissions().mode() & 0o100 != 0,
                "Das Spiel ist nicht ausführbar"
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
    _lock: File,
}
fn directory() -> Result<PathBuf> {
    #[cfg(feature = "rehearsal")]
    return Ok(PathBuf::from(
        env::var_os("HUMANOIDS_TEST_HOME").context("Eigener Testordner fehlt")?,
    ));
    #[cfg(not(feature = "rehearsal"))]
    {
        #[cfg(windows)]
        let (base, old, name) = (
            PathBuf::from(env::var_os("LOCALAPPDATA").context("Lokales Profil fehlt")?),
            "R4Craft",
            "Humanoids",
        );
        #[cfg(unix)]
        let (base, old, name) = (linux_data()?, "r4craft", "humanoids");
        let current = base.join(name);
        let previous = base.join(old);
        // Share the installation lock and rollback state with an existing launcher.
        if !current.join("state/launcher.txt").try_exists()?
            && previous.join("state/launcher.txt").is_file()
        {
            return Ok(previous);
        }
        Ok(current)
    }
}

#[cfg(unix)]
fn linux_data() -> Result<PathBuf> {
    if let Some(path) = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
    {
        return Ok(path);
    }
    Ok(
        PathBuf::from(env::var_os("HOME").context("Benutzerverzeichnis fehlt")?)
            .join(".local/share"),
    )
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
        let root = directory()?;
        ensure!(root.is_absolute(), "Absoluter Installationspfad nötig");
        for dir in ["state", "launcher", "versions", "diagnose"] {
            fs::create_dir_all(root.join(dir))?;
        }
        let lock = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(root.join("state/launcher.lock"))?;
        lock.try_lock()
            .context("Der Humanoids-Launcher ist bereits geöffnet.")?;
        let home = Self { root, _lock: lock };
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
    pub fn launcher(&self) -> PathBuf {
        self.root.join("launcher").join(VERSION).join(LAUNCHER)
    }
    pub fn register(&self) -> Result<()> {
        let installed = self.launcher();
        let executable = env::current_exe()?;
        fs::create_dir_all(installed.parent().unwrap())?;
        if !installed.try_exists()? {
            let next = installed.with_extension("new");
            fs::copy(&executable, &next)?;
            fs::rename(next, &installed)?;
        }
        let marker = self.root.join("state/launcher.txt");
        if let Ok(v) = fs::read_to_string(&marker)
            && v.trim().parse::<Version>()? > VERSION.parse::<Version>()?
        {
            bail!("Ein neuerer Launcher ist schon installiert.")
        }
        replace(&marker, VERSION.as_bytes())
    }
    pub fn spawn(&self, game: &Game) -> Result<Child> {
        let folder = self.folder(game.version);
        ensure!(
            Game::read(&folder)? == *game,
            "Spielstand der Installation stimmt nicht"
        );
        let log = File::create(self.root.join("diagnose/spiel.log"))?;
        let mut cmd = Command::new(folder.join(installed_files(game.version)[0]));
        cmd.current_dir(folder)
            .stdin(Stdio::null())
            .stderr(log.try_clone()?)
            .stdout(log);
        #[cfg(feature = "rehearsal")]
        {
            let path = env::var("HUMANOIDS_TEST_GAME_CA").context("Testzertifikat fehlt")?;
            cmd.args([
                "--audio-driver",
                "Dummy",
                "--",
                &format!("--local-ca={path}"),
            ]);
        }
        cmd.spawn().context("Spiel konnte nicht gestartet werden")
    }
    #[cfg(unix)]
    pub fn shortcut(&self) -> Result<()> {
        let folder = linux_data()?.join("applications");
        fs::create_dir_all(&folder)?;
        let icon = self.root.join("launcher/Humanoids.svg");
        replace(&icon, include_bytes!("../../godot/icon.svg"))?;
        let exe = self.launcher();
        let path = exe.to_str().context("Ungültiger Pfad")?;
        ensure!(
            !path.contains(['\n', '\r', '"', '`', '$', '\\']),
            "Pfad für Menüeintrag ungeeignet"
        );
        let entry = format!(
            "[Desktop Entry]\nType=Application\nName=Humanoids\nExec=\"{}\"\nIcon={}\nCategories=Game;\nTerminal=false\n",
            path.replace('%', "%%"),
            icon.display()
        );
        replace(&folder.join("humanoids.desktop"), entry.as_bytes())
    }
}

#[cfg(windows)]
impl Home {
    pub fn shortcut(&self) -> Result<()> {
        use windows::{
            Win32::{
                System::Com::{
                    CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance,
                    CoInitializeEx, CoUninitialize, IPersistFile,
                },
                UI::Shell::{IShellLinkW, ShellLink},
            },
            core::{HSTRING, Interface},
        };
        let folder = PathBuf::from(env::var_os("APPDATA").context("Startmenü fehlt")?)
            .join(r"Microsoft\Windows\Start Menu\Programs");
        fs::create_dir_all(&folder)?;
        let binary = HSTRING::from(self.launcher().as_os_str());
        let target = HSTRING::from(folder.join("Humanoids.lnk").as_os_str());
        // All COM objects are local to the same apartment and dropped before teardown.
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
            let result = (|| -> Result<()> {
                let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
                link.SetPath(&binary)?;
                let file: IPersistFile = link.cast()?;
                file.Save(&target, true)?;
                Ok(())
            })();
            CoUninitialize();
            result
        }
    }
}
