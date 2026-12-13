//! Fixed time steps on a dedicated thread. No sockets, file handles or platform signals.
use crate::{
    CATALOG,
    protocol::{Client, Delivery, WIRE, reject},
};
use serde_json::Value;
use std::{
    sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed},
    thread,
    time::{Duration, Instant},
};
use tokio::sync::{mpsc, watch};

#[derive(Default)]
pub struct Stats {
    pub maintenance: AtomicBool,
    pub stopping: AtomicBool,
    pub tick: AtomicU64,
    pub last_us: AtomicU64,
    pub peak_us: AtomicU64,
    pub dropped_steps: AtomicU64,
    pub connected: AtomicU64,
    pub players: AtomicU64,
    pub disconnects: AtomicU64,
    pub overflow: AtomicU64,
}

/// Complete movement frames can replace pending frames. Other messages are ordered.
/// If reliable delivery becomes impossible, close the connection and resync on rejoin.
pub struct Peer {
    pub input: mpsc::Receiver<Client>,
    pub ordered: mpsc::Sender<Value>,
    pub latest: watch::Sender<Option<Value>>,
    pub stalled: bool,
}

impl Peer {
    pub fn send(&mut self, message: Value) {
        if self.stalled {
            return;
        }
        match WIRE.delivery(message["t"].as_str().expect("Nachrichtentyp")) {
            Delivery::Ordered => self.stalled = self.ordered.try_send(message).is_err(),
            Delivery::Latest => self.stalled = self.latest.send(Some(message)).is_err(),
        }
    }
}

#[derive(Default)]
pub struct Game {
    tick: u64,
}

impl Game {
    fn join(&mut self, mut peer: Peer) {
        peer.send(reject("no_world", "Keine Spielwelt eingerichtet."));
    }

    fn step(&mut self, waiting: &mut mpsc::Receiver<Peer>, stats: &Stats) {
        self.tick += 1;
        for _ in 0..4 {
            let Ok(mut peer) = waiting.try_recv() else {
                break;
            };
            if stats.maintenance.load(Relaxed) {
                peer.send(reject("maintenance", "Der Server ist in Wartung."));
            } else {
                self.join(peer);
            }
        }
        stats.tick.store(self.tick, Relaxed);
    }

    pub fn run(mut self, mut waiting: mpsc::Receiver<Peer>, stats: &Stats) {
        let timing = &CATALOG.timing;
        let step = Duration::from_millis(timing.step_ms);
        let limit = Duration::from_millis(timing.max_backlog_ms);
        let mut next = Instant::now() + step;
        while !stats.stopping.load(Relaxed) {
            let start = Instant::now();
            if start < next {
                thread::sleep(next - start);
                continue;
            }
            // Drop old debt after a suspend. Don't advance simulation time for skipped steps.
            let late = start - next;
            if late > limit {
                let skipped = ((late - limit).as_millis() / step.as_millis()) as u64 + 1;
                stats.dropped_steps.fetch_add(skipped, Relaxed);
                next += Duration::from_millis(skipped * timing.step_ms);
            }
            self.step(&mut waiting, stats);
            let elapsed = start.elapsed().as_micros() as u64;
            stats.last_us.store(elapsed, Relaxed);
            stats.peak_us.fetch_max(elapsed, Relaxed);
            next += step;
        }
    }
}
