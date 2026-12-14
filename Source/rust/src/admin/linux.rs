//! Linux transport and unit ownership. systemd never receives a unit or
//! verb from a request. A missing socket does not mean the game is stopped.
use super::*;
use std::{
    env, fs,
    io::{Read, Write},
    os::{
        fd::FromRawFd,
        unix::{
            fs::{FileTypeExt, PermissionsExt},
            net::{UnixListener, UnixStream},
        },
    },
    process::Command,
    sync::Mutex,
    thread,
    time::Instant,
};

pub(super) fn activated() -> Result<tokio::net::UnixListener> {
    ensure!(
        env::var("LISTEN_PID").ok() == Some(std::process::id().to_string())
            && env::var("LISTEN_FDS").as_deref() == Ok("1"),
        "Genau ein systemd-Socket erforderlich"
    );
    // SAFETY: systemd transfers ownership starting at fd 3. Check that the
    // descriptor is open and prevent inheritance by systemctl.
    let listener = unsafe {
        ensure!(
            libc::fcntl(3, libc::F_SETFD, libc::FD_CLOEXEC) == 0,
            "Aktivierung fehlgeschlagen"
        );
        UnixListener::from_raw_fd(3)
    };
    let path = listener
        .local_addr()?
        .as_pathname()
        .context("Lokaler Socket fehlt")?
        .to_owned();
    let meta = path.symlink_metadata()?;
    ensure!(
        meta.file_type().is_socket() && meta.permissions().mode() & 7 == 0,
        "Socketrechte zu weit"
    );
    listener.set_nonblocking(true)?;
    Ok(tokio::net::UnixListener::from_std(listener)?)
}

pub(super) fn rss() -> Option<u64> {
    fs::read_to_string("/proc/self/status")
        .ok()?
        .lines()
        .find_map(|s| s.strip_prefix("VmRSS:"))?
        .split_whitespace()
        .next()?
        .parse()
        .ok()
}

fn send(stream: &mut UnixStream, body: &impl Serialize) -> Result<()> {
    let bytes = serde_json::to_vec(body)?;
    stream.set_write_timeout(Some(Duration::from_secs(4)))?;
    stream.write_all(&u32::try_from(bytes.len())?.to_be_bytes())?;
    stream.write_all(&bytes)?;
    Ok(())
}
fn receive<T: serde::de::DeserializeOwned>(
    stream: &mut UnixStream,
    limit: usize,
    seconds: u64,
) -> Result<T> {
    stream.set_read_timeout(Some(Duration::from_secs(seconds)))?;
    let mut prefix = [0; 4];
    stream.read_exact(&mut prefix)?;
    let len = u32::from_be_bytes(prefix) as usize;
    ensure!(len <= limit, "Steuernachricht zu groß");
    let mut bytes = vec![0; len];
    stream.read_exact(&mut bytes)?;
    Ok(serde_json::from_slice(&bytes)?)
}

pub(super) fn listen(
    path: PathBuf,
    run: impl Fn(Op) -> Result<Value> + Send + Sync + 'static,
) -> Result<()> {
    let dir = path.parent().context("Steuerverzeichnis fehlt")?;
    ensure!(
        dir.metadata()?.permissions().mode() & 0o077 == 0,
        "Steuerverzeichnis muss privat sein"
    );
    // Store is already locked by this process. Never unlink another live socket.
    if let Ok(meta) = path.symlink_metadata() {
        ensure!(
            meta.file_type().is_socket() && UnixStream::connect(&path).is_err(),
            "Steuersocket bereits belegt"
        );
        fs::remove_file(&path)?;
    }
    let listener = UnixListener::bind(&path)?;
    fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
    let limit = Arc::new(tokio::sync::Semaphore::new(12));
    let run = Arc::new(run);
    thread::Builder::new()
        .name("control".into())
        .spawn(move || {
            for socket in listener.incoming() {
                let Ok(mut stream) = socket else { break };
                let Ok(permit) = limit.clone().try_acquire_owned() else {
                    continue;
                };
                let run = run.clone();
                thread::spawn(move || {
                    let _permit = permit;
                    let result = receive(&mut stream, 8192, 4)
                        .and_then(|op| run(op))
                        .map_err(|e| e.to_string());
                    let _ = send(&mut stream, &result);
                });
            }
        })?;
    Ok(())
}

pub(super) struct Host {
    pub root: PathBuf,
    socket: PathBuf,
    unit: String,
    offline: Mutex<()>,
    _owner: fs::File,
}

impl Host {
    pub fn new(root: PathBuf) -> Result<Self> {
        let unit = match env::var("R4_TEST_INSTANCE") {
            Ok(n) => format!("r4craft-game@{}.service", n.parse::<u32>()?),
            Err(_) => "r4craft-game.service".into(),
        };
        let socket = env::var_os("R4_CONTROL")
            .context("Interner Steuersocket fehlt")?
            .into();
        ensure!(root.join("server.sqlite").is_file(), "Serverdaten fehlen");
        let owner = fs::File::options()
            .create(true)
            .truncate(false)
            .write(true)
            .open(root.join("control.lock"))?;
        owner
            .try_lock()
            .context("Eine Verwaltung ist bereits aktiv")?;
        Ok(Self {
            _owner: owner,
            unit,
            socket,
            root,
            offline: Mutex::new(()),
        })
    }
    fn system(&self, args: &[&str]) -> Result<String> {
        let timeout = if args[0] == "show" { "3" } else { "90" };
        let out = Command::new("/usr/bin/timeout")
            .args([
                timeout,
                "/usr/bin/systemctl",
                "--no-ask-password",
                "--no-pager",
            ])
            .args(args)
            .arg(&self.unit)
            .output()?;
        ensure!(
            out.status.success(),
            "systemd konnte die Spieleinheit nicht verwalten. Dienststatus und Rechte prüfen"
        );
        Ok(String::from_utf8(out.stdout)?.trim().to_string())
    }
    pub fn running(&self) -> Result<bool> {
        let state = self.system(&["show", "--property=LoadState,ActiveState"])?;
        ensure!(
            state.lines().any(|line| line == "LoadState=loaded"),
            "Spieleinheit ist nicht geladen"
        );
        match state
            .lines()
            .find_map(|line| line.strip_prefix("ActiveState="))
        {
            Some("active") => Ok(true),
            Some("inactive" | "failed") => Ok(false),
            _ => bail!("Dienst noch im Übergang. Änderungen sind gesperrt"),
        }
    }
    pub fn offline<T>(&self, action: impl FnOnce(&mut Store) -> Result<T>) -> Result<T> {
        let _owned = self
            .offline
            .lock()
            .map_err(|_| anyhow::anyhow!("Speicher gesperrt"))?;
        ensure!(!self.running()?, "Spiel bereits aktiv");
        ensure!(
            self.root.join("server.sqlite").is_file(),
            "Serverdaten fehlen"
        );
        let mut store = Store::open(&self.root)?;
        ensure!(!self.running()?, "Spiel startet bereits");
        action(&mut store)
    }
    pub fn live(&self, op: &Op) -> Result<Value> {
        let mut stream =
            UnixStream::connect(&self.socket).context("Aktiver Spielserver antwortet nicht")?;
        send(&mut stream, op)?;
        let result: Result<Value, String> = receive(
            &mut stream,
            4 * 1024 * 1024,
            if op.query() { 5 } else { 190 },
        )?;
        result.map_err(anyhow::Error::msg)
    }
    pub fn stop(&self) -> Result<()> {
        self.system(&["stop"])?;
        ensure!(!self.running()?, "Dienst läuft noch");
        Ok(())
    }
    pub fn start(&self) -> Result<()> {
        self.system(&["start"])?;
        let deadline = Instant::now() + Duration::from_secs(14);
        while Instant::now() < deadline {
            if let Ok(status) = self.live(&Op::Status {})
                && status["map"].is_object()
                && status["version"] == VERSION
            {
                return Ok(());
            }
            thread::sleep(Duration::from_millis(150));
        }
        bail!("Spielstart nicht bestätigt")
    }
    pub fn query(&self, op: &Op) -> Result<Value> {
        if matches!(op, Op::Preview { .. }) {
            return data::preview(op);
        }
        let mut value = if self.running()? {
            self.live(op)?
        } else {
            self.offline(|s| data::invoke(s, op))?
        };
        if matches!(op, Op::Status {}) {
            value["free_bytes"] = json!(r4craft::storage::backup::free_bytes(&self.root)?);
        }
        Ok(value)
    }
}
