//! Exactly one writer processes bounded, durable job identifiers. Never
//! replay an interrupted command on restart. The operator checks its effect.
use super::*;
use sha2::{Digest, Sha256};
use std::{
    collections::VecDeque,
    fs::{self, File},
    io::Write,
    sync::{
        Mutex,
        mpsc::{SyncSender, sync_channel},
    },
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Submission {
    id: Uuid,
    action: Op,
}

#[derive(Clone, Serialize, Deserialize)]
struct Entry {
    id: Uuid,
    op: String,
    target: Option<String>,
    created: i64,
    updated: i64,
    state: String,
    progress: u8,
    detail: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    digest: String,
}

impl Entry {
    fn public(&self) -> Value {
        let mut v = json!(self);
        v.as_object_mut().unwrap().remove("digest");
        v
    }
    fn pending(&self) -> bool {
        matches!(self.state.as_str(), "queued" | "running")
    }
}

#[derive(Clone)]
pub(super) struct Service {
    pub host: Arc<linux::Host>,
    pub capacity: Arc<tokio::sync::Semaphore>,
    log: Arc<Mutex<VecDeque<Entry>>>,
    tx: SyncSender<Submission>,
}

impl Service {
    pub fn new(host: linux::Host) -> Result<Self> {
        let path = host.root.join("control.json");
        let mut log: VecDeque<Entry> = if path.try_exists()? {
            serde_json::from_slice(&fs::read(path)?)?
        } else {
            VecDeque::new()
        };
        for e in log.iter_mut().filter(|e| e.pending()) {
            e.state = "error".into();
            e.updated = now_ms();
            e.detail = "Verwaltung unterbrochen. Ergebnis vor erneutem Auftrag prüfen.".into();
        }
        let (tx, rx) = sync_channel(12);
        let service = Self {
            host: Arc::new(host),
            capacity: Arc::new(tokio::sync::Semaphore::new(8)),
            log: Arc::new(Mutex::new(log)),
            tx,
        };
        service.persist(&service.log.lock().unwrap())?;
        let runner = service.clone();
        std::thread::Builder::new()
            .name("jobs".into())
            .spawn(move || {
                for request in rx {
                    let id = request.id;
                    let result = runner.run(request);
                    let update = match result {
                        Ok(()) => runner.set(id, "done", 100, "Ausgeführt"),
                        Err(e) => runner.set(id, "error", 100, &e.to_string()),
                    };
                    if let Err(e) = update {
                        eprintln!("Verwaltungsprotokoll: {e}");
                    }
                }
            })?;
        Ok(service)
    }

    fn persist(&self, log: &VecDeque<Entry>) -> Result<()> {
        let path = self.host.root.join(".control.tmp");
        let mut file = File::create(&path)?;
        file.write_all(&serde_json::to_vec(log)?)?;
        file.sync_all()?;
        fs::rename(path, self.host.root.join("control.json"))?;
        File::open(&self.host.root)?.sync_all()?;
        Ok(())
    }

    fn set(&self, id: Uuid, state: &str, progress: u8, detail: &str) -> Result<()> {
        let mut log = self.log.lock().unwrap();
        let entry = log
            .iter_mut()
            .find(|e| e.id == id)
            .context("Auftrag fehlt")?;
        entry.progress = progress;
        entry.state = state.into();
        entry.updated = now_ms();
        entry.detail = detail.chars().take(240).collect();
        self.persist(&log)
    }

    fn enqueue(&self, request: Submission) -> Reply {
        let Submission { id, ref action } = request;
        if action.query() || id.is_nil() {
            return Err(error(
                StatusCode::BAD_REQUEST,
                "Auftrag und Kennung erforderlich",
            ));
        }
        action
            .validate()
            .map_err(|e| error(StatusCode::BAD_REQUEST, e))?;
        let value = json!(action);
        let digest = format!("{:x}", Sha256::digest(value.to_string()));
        let mut log = self.log.lock().unwrap();
        if let Some(old) = log.iter().find(|e| e.id == id) {
            if digest != old.digest {
                return Err(error(StatusCode::CONFLICT, "Kennung bereits vergeben"));
            }
            return Ok(Json(old.public()));
        }
        if log.iter().filter(|e| e.pending()).count() >= 12 {
            return Err(error(StatusCode::TOO_MANY_REQUESTS, "Auftragsliste voll"));
        }
        log.push_front(Entry {
            id,
            op: value["op"].as_str().unwrap().into(),
            target: action.target(),
            created: now_ms(),
            updated: now_ms(),
            state: "queued".into(),
            progress: 0,
            detail: "Vorgemerkt".into(),
            digest,
        });
        log.truncate(128);
        if let Err(e) = self.persist(&log) {
            log.pop_front();
            return Err(error(StatusCode::INTERNAL_SERVER_ERROR, e));
        }
        self.tx.try_send(request).map_err(|_| {
            error(
                StatusCode::SERVICE_UNAVAILABLE,
                "Bearbeitung steht nicht bereit",
            )
        })?;
        Ok(Json(log[0].public()))
    }

    fn run(&self, request: Submission) -> Result<()> {
        let Submission { id, action } = request;
        let progress = |n, msg: &str| self.set(id, "running", n, msg);
        progress(5, "Dienstzustand prüfen")?;
        let host = &self.host;
        let running = host.running()?;
        match action {
            Op::Start {} | Op::Restart {} | Op::Stop {} => {
                if running {
                    if matches!(action, Op::Start {}) {
                        host.live(&action)?;
                        return Ok(());
                    }
                    progress(20, "Stopp ankündigen und Spiel sichern")?;
                    host.live(&action)?;
                    progress(50, "Spiel beenden")?;
                    host.stop()?;
                }
                let start = !matches!(action, Op::Stop {});
                host.offline(|store| {
                    ensure!(
                        !start || store.active_world()?.is_some(),
                        "Keine aktive Welt"
                    );
                    store.request(start)
                })?;
                if start {
                    progress(75, "Spiel starten und Erreichbarkeit prüfen")?;
                    host.start()?;
                }
            }
            _ if action.current().is_some() => {
                self.change_world(id, &action, running)?;
            }
            _ if running => {
                progress(
                    35,
                    if matches!(action, Op::Backup {}) {
                        "Spielstand schreiben und Sicherung prüfen"
                    } else {
                        "Bestätigung des Spiels abwarten"
                    },
                )?;
                host.live(&action)?;
            }
            _ => {
                progress(25, "Ablage sperren und Auftrag ausführen")?;
                host.offline(|store| {
                    if matches!(action, Op::Backup {}) {
                        store.backup()?;
                    } else {
                        data::invoke(store, &action)?;
                    }
                    Ok(())
                })?;
            }
        }
        Ok(())
    }
}

pub(super) async fn list(State(s): State<Service>) -> Json<Value> {
    let log = s.log.lock().unwrap();
    Json(json!({"version":VERSION,"jobs":log.iter().map(Entry::public).collect::<Vec<_>>()}))
}
pub(super) async fn one(State(s): State<Service>, Path(id): Path<Uuid>) -> Reply {
    s.log
        .lock()
        .unwrap()
        .iter()
        .find(|e| e.id == id)
        .map(|e| Json(e.public()))
        .ok_or_else(|| error(StatusCode::NOT_FOUND, "Auftrag unbekannt"))
}
pub(super) async fn submit(State(s): State<Service>, Json(body): Json<Submission>) -> Reply {
    tokio::task::spawn_blocking(move || s.enqueue(body))
        .await
        .map_err(|_| {
            error(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Auftragsannahme unterbrochen",
            )
        })?
}

impl Service {
    fn change_world(&self, id: Uuid, action: &Op, running: bool) -> Result<()> {
        let host = &self.host;
        let current = action.current().context("Weltbestätigung fehlt")?;
        let previous = current.id.map(|v| v.to_string());
        let status = host.query(&Op::Status {})?;
        ensure!(
            status["online"] == running
                && status["map"]["id"].as_str() == previous.as_deref()
                && status["map"]["name"].as_str().unwrap_or_default() == current.name,
            "Aktive Welt stimmt nicht mit der Bestätigung überein"
        );
        let requested = status["requested"]
            .as_bool()
            .context("Startwunsch unbekannt")?;
        if running {
            self.set(id, "running", 15, "Spieler informieren und Spiel speichern")?;
            // Restart drains without cancelling the persistent start request.
            host.live(&Op::Restart {})?;
            host.stop()?;
        }
        let mut switched = None;
        let result = (|| -> Result<()> {
            self.set(
                id,
                "running",
                40,
                "Bisherigen Stand sichern und Welt wechseln",
            )?;
            host.offline(|store| {
                // Check the identity again under the actual write lock.
                let value = data::change(store, action)?;
                switched = value["world"].as_str().map(str::to_owned);
                Ok(())
            })?;
            // Unloading keeps the prior start request. Respect an explicit stop.
            let resume = previous.is_none() && requested && matches!(action, Op::Switch { .. });
            if (running || resume) && switched.is_some() {
                self.set(id, "running", 78, "Neue Welt starten und Spiel prüfen")?;
                host.start()?;
                ensure!(
                    host.live(&Op::Status {})?["map"]["id"].as_str() == switched.as_deref(),
                    "Unerwartete Welt nach Spielstart"
                );
            }
            Ok(())
        })();
        if let Err(cause) = result {
            let _ = self.set(id, "running", 92, "Vorigen Zustand wiederherstellen");
            let recover = (|| -> Result<()> {
                if switched.is_some() {
                    host.stop()?;
                }
                host.offline(|store| {
                    let active = store.active_id()?;
                    if active != previous {
                        ensure!(
                            active == switched || active.is_none(),
                            "Welt wurde zwischenzeitlich geändert"
                        );
                        store.activate(previous.as_deref())?;
                    }
                    store.request(requested)
                })?;
                if running {
                    host.start()?;
                }
                Ok(())
            })();
            if let Err(e) = recover {
                bail!("{cause}. Rückkehr nicht bestätigt, Dienst prüfen ({e})")
            }
            bail!("{cause}. Voriger Stand wiederhergestellt")
        }
        Ok(())
    }
}
