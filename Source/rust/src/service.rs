//! OS integration stays out of the game library.
use humanoids::simulation::Stats;
use std::io;

#[cfg(unix)]
pub async fn signals(stats: &Stats) -> io::Result<()> {
    use std::sync::atomic::Ordering::Relaxed;
    use tokio::signal::unix::{SignalKind, signal};
    let mut term = signal(SignalKind::terminate())?;
    let mut interrupt = signal(SignalKind::interrupt())?;
    let mut backup = signal(SignalKind::hangup())?;
    let mut enter = signal(SignalKind::user_defined1())?;
    let mut leave = signal(SignalKind::user_defined2())?;
    loop {
        let maintenance = tokio::select! {
            _=term.recv()=>return Ok(()),
            _=interrupt.recv()=>return Ok(()),
            _=backup.recv()=>{stats.backup_request.fetch_add(1,Relaxed);continue},
            _=enter.recv()=>true,
            _=leave.recv()=>false,
        };
        if !maintenance && stats.failed.load(Relaxed) {
            eprintln!("Wartung bleibt wegen Speicherfehler aktiv.");
            continue;
        }
        stats.maintenance.store(maintenance, Relaxed);
        eprintln!("Wartung {maintenance}");
    }
}

#[cfg(not(unix))]
pub async fn signals(_stats: &Stats) -> io::Result<()> {
    tokio::signal::ctrl_c().await
}

pub async fn backups(auth: humanoids::auth::Auth, stats: std::sync::Arc<Stats>, mut due: i64) {
    use humanoids::storage::{
        backup::{AUTO_MS, Kind},
        now_ms,
    };
    use std::{sync::atomic::Ordering::Relaxed, time::Duration};
    let pause = Duration::from_millis(100);
    while !stats.stopping.load(Relaxed) && !stats.failed.load(Relaxed) {
        let manual = stats.backup_request.load(Relaxed);
        let kind = if manual != stats.backup_done.load(Relaxed) {
            Kind::Manual
        } else if now_ms() >= due {
            Kind::Auto
        } else {
            tokio::time::sleep(pause).await;
            continue;
        };
        let request = stats.save_request.fetch_add(1, Relaxed) + 1;
        while stats.save_done.load(Relaxed) < request {
            if stats.failed.load(Relaxed) || stats.stopping.load(Relaxed) {
                return;
            }
            tokio::time::sleep(pause).await;
        }
        let store = auth.clone();
        let result = tokio::task::spawn_blocking(move || store.store()?.backup_as(kind)).await;
        match result {
            Ok(Ok(_)) => {
                let now = now_ms();
                stats.last_backup.store(now as u64, Relaxed);
                if kind == Kind::Auto {
                    due = now + AUTO_MS;
                }
                stats.backup_done.store(manual, Relaxed);
                println!("Sicherung {kind:?} bestätigt");
            }
            Ok(Err(err)) => stats.fail(err),
            Err(err) => stats.fail(err.into()),
        }
    }
}
