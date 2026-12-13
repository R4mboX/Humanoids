//! OS integration stays out of the game library.
use r4craft::simulation::Stats;
use std::io;

#[cfg(unix)]
pub async fn signals(stats: &Stats) -> io::Result<()> {
    use std::sync::atomic::Ordering::Relaxed;
    use tokio::signal::unix::{SignalKind, signal};
    let mut term = signal(SignalKind::terminate())?;
    let mut interrupt = signal(SignalKind::interrupt())?;
    let mut enter = signal(SignalKind::user_defined1())?;
    let mut leave = signal(SignalKind::user_defined2())?;
    loop {
        let maintenance = tokio::select! {
            _=term.recv()=>return Ok(()),
            _=interrupt.recv()=>return Ok(()),
            _=enter.recv()=>true,
            _=leave.recv()=>false,
        };
        stats.maintenance.store(maintenance, Relaxed);
        eprintln!("Wartung {maintenance}");
    }
}

#[cfg(not(unix))]
pub async fn signals(_stats: &Stats) -> io::Result<()> {
    tokio::signal::ctrl_c().await
}
