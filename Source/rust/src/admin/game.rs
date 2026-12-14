//! Game-side requests run outside the axum workers and the simulation.
use super::*;
use humanoids::{
    auth::Auth,
    simulation::{
        Game, Stats,
        control::{Command, Request},
    },
};
use rusqlite::OptionalExtension;
use std::{
    sync::{atomic::Ordering::Relaxed, mpsc::sync_channel},
    time::Instant,
};

pub fn listen(path: PathBuf, game: &mut Game, auth: Auth, stats: Arc<Stats>) -> Result<()> {
    let console = game.console();
    let live = Live {
        auth,
        stats,
        console,
        since: Instant::now(),
    };
    linux::listen(path, move |op| live.call(op))
}

struct Live {
    auth: Auth,
    stats: Arc<Stats>,
    console: tokio::sync::mpsc::Sender<Request>,
    since: Instant,
}

impl Live {
    fn ask(&self, command: Command) -> Result<Value> {
        let (tx, rx) = sync_channel(1);
        self.console
            .try_send(Request(command, tx))
            .map_err(|_| anyhow::anyhow!("Spielschleife ausgelastet"))?;
        rx.recv_timeout(Duration::from_secs(3))
            .context("Spielschleife antwortet nicht")?
            .map_err(anyhow::Error::msg)
    }

    fn flush(&self, backup: bool) -> Result<Value> {
        let s = &self.stats;
        let (request, done) = if backup {
            (&s.backup_request, &s.backup_done)
        } else {
            (&s.save_request, &s.save_done)
        };
        let id = request.fetch_add(1, Relaxed) + 1;
        let deadline = Instant::now() + Duration::from_secs(if backup { 180 } else { 30 });
        while done.load(Relaxed) < id {
            ensure!(
                !s.failed.load(Relaxed) && !s.stopping.load(Relaxed),
                "Speicherung fehlgeschlagen"
            );
            ensure!(
                Instant::now() < deadline,
                "Speicherung nicht rechtzeitig bestätigt. Zustand prüfen"
            );
            std::thread::sleep(Duration::from_millis(40));
        }
        Ok(json!({"saved_tick":s.saved_tick.load(Relaxed),"backup_ms":s.last_backup.load(Relaxed)}))
    }

    fn call(&self, op: Op) -> Result<Value> {
        let s = &self.stats;
        op.validate()?;
        match op {
            Op::Status {} => {
                let mut status = data::invoke(&mut *self.auth.store()?, &op)?;
                status["players"] = self.ask(Command::Players)?;
                status["online"] = json!(true);
                status["metrics"] = json!({"rss_kib":linux::rss(),"uptime":self.since.elapsed().as_secs(),
                    "tick":s.tick.load(Relaxed),"tick_us":s.last_us.load(Relaxed),"peak_us":s.peak_us.load(Relaxed),
                    "maintenance":s.maintenance.load(Relaxed),"closing":s.closing.load(Relaxed),"failed":s.failed.load(Relaxed),
                    "jobs":s.jobs.load(Relaxed),"chunks":s.chunks.load(Relaxed),"connections":s.connected.load(Relaxed),
                    "save_us":s.save_us.load(Relaxed),"saved_tick":s.saved_tick.load(Relaxed),"backup_ms":s.last_backup.load(Relaxed)});
                Ok(status)
            }
            Op::Stop {} | Op::Restart {} => {
                ensure!(
                    !s.failed.load(Relaxed),
                    "Speicherfehler prüfen. Automatischer Stopp ausgesetzt"
                );
                s.closing.store(true, Relaxed);
                let drain = (|| -> Result<_> {
                    let sent = self.ask(Command::Message(
                        None,
                        "Der Server hält in drei Sekunden zum Speichern an.".into(),
                    ))?;
                    if sent["sent"] != 0 {
                        std::thread::sleep(Duration::from_secs(3));
                    }
                    s.maintenance.store(true, Relaxed);
                    let result = self.flush(false)?;
                    if matches!(op, Op::Stop {}) {
                        self.auth.store()?.request(false)?;
                    }
                    Ok(result)
                })();
                if drain.is_err() && !s.failed.load(Relaxed) {
                    s.maintenance.store(false, Relaxed);
                    s.closing.store(false, Relaxed);
                }
                drain
            }
            Op::Start {} => {
                self.auth.store()?.request(true)?;
                Ok(json!({}))
            }
            Op::Save {} => self.flush(false),
            Op::Backup {} => self.flush(true),
            Op::Message { name, text } => self.ask(Command::Message(name, text)),
            Op::Recall { name } => self.ask(Command::Recall(name)),
            Op::Kick { name } => self.ask(Command::Kick(name)),
            Op::Ban { ref name, .. } => {
                let mut store = self.auth.store()?;
                let session: Option<String> = store
                    .server
                    .query_row(
                        "SELECT token FROM sessions JOIN users ON player=id WHERE name=?",
                        [name],
                        |r| r.get(0),
                    )
                    .optional()?;
                let result = data::invoke(&mut store, &op)?;
                if let Some(token) = session {
                    let _ = self.auth.revoked.send(token);
                }
                Ok(result)
            }
            _ => data::invoke(&mut *self.auth.store()?, &op),
        }
    }
}
