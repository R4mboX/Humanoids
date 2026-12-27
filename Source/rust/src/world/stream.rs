//! Each running world owns its worker, queues and cache. No SQLite or generator
//! calls on the simulation thread. A job number also distinguishes re-requests.
use super::{Chunk, Key, Position};
use crate::storage::WorldDb;
use crate::storage::save::Changes;
use std::collections::VecDeque;
use std::{
    collections::{BTreeMap, BTreeSet},
    sync::mpsc::{self, TryRecvError, TrySendError},
    thread,
};

pub const CACHE_LIMIT: usize = 1600;
const JOB_LIMIT: usize = 24;
const RELEASE_TICKS: u64 = 60;
pub const FIRST: usize = 9;

pub fn center([x, _, z]: Position) -> Key {
    [(x / 16.).floor() as i32, (z / 16.).floor() as i32]
}

pub fn priority([cx, cz]: Key, [x, z]: Key, yaw: f64) -> (i32, i32) {
    let (a, b) = (x - cx, z - cz);
    let dot = -f64::from(a) * yaw.sin() - f64::from(b) * yaw.cos();
    (a * a + b * b, (-100. * dot).round() as i32)
}

pub fn around(origin: Key, radius: u8, yaw: f64, limit: usize) -> Vec<Key> {
    let r = i32::from(radius);
    let mut keys = Vec::new();
    for x in -r..=r {
        for z in -r..=r {
            if x * x + z * z <= r * (r + 1) {
                keys.push([origin[0] + x, origin[1] + z]);
            }
        }
    }
    keys.sort_by_key(|&at| priority(origin, at, yaw));
    keys.truncate(limit);
    keys
}

enum Task {
    Load(Key, u64),
    Map(super::atlas::Request),
    Save(Box<Changes>, mpsc::Sender<anyhow::Result<()>>),
}
type ResultChunk = anyhow::Result<(Key, u64, Chunk)>;

pub struct Stream {
    jobs: Option<mpsc::SyncSender<Task>>,
    results: mpsc::Receiver<ResultChunk>,
    worker: Option<thread::JoinHandle<()>>,
    requested: BTreeMap<Key, u64>,
    last_used: BTreeMap<Key, u64>,
    serial: u64,
    outstanding: usize,
    pub dirty: Changes,
    saves: VecDeque<(u64, mpsc::Receiver<anyhow::Result<()>>)>,
    pub saved_tick: u64,
}

impl Stream {
    pub fn new(mut db: WorldDb) -> anyhow::Result<Self> {
        let (jobs, receive) = mpsc::sync_channel(JOB_LIMIT * 2);
        // A load counts as outstanding until its result has been consumed.
        let (send, results) = mpsc::channel();
        let worker = thread::Builder::new()
            .name("landscape".into())
            .spawn(move || {
                while let Ok(task) = receive.recv() {
                    let result = match task {
                        Task::Load(at, n) => db.chunk(at).map(|c| (at, n, c)),
                        Task::Map(request) => {
                            request.render(&db);
                            continue;
                        }
                        Task::Save(changes, confirm) => {
                            let result = changes.write(&mut db);
                            let error = result.is_err();
                            let _ = confirm.send(result);
                            if error {
                                break;
                            }
                            continue;
                        }
                    };
                    let failed = result.is_err();
                    if send.send(result).is_err() || failed {
                        break;
                    }
                }
            })?;
        Ok(Self {
            jobs: Some(jobs),
            results,
            worker: Some(worker),
            requested: BTreeMap::new(),
            last_used: BTreeMap::new(),
            serial: 0,
            outstanding: 0,
            dirty: Changes::default(),
            saves: VecDeque::new(),
            saved_tick: 0,
        })
    }

    pub fn map(&self, request: super::atlas::Request) -> bool {
        self.outstanding == 0
            && self
                .jobs
                .as_ref()
                .unwrap()
                .try_send(Task::Map(request))
                .is_ok()
    }

    pub fn record(&mut self, at: Key, index: usize, block: u16, rev: u64) {
        self.dirty.blocks.insert((at, index), block);
        self.dirty.revisions.insert(at, rev);
    }

    pub fn confirmed(&mut self, wait: bool) -> anyhow::Result<()> {
        while let Some((tick, rx)) = self.saves.front() {
            if wait {
                rx.recv()??;
            } else {
                match rx.try_recv() {
                    Ok(result) => result?,
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => anyhow::bail!("Speicherbestätigung fehlt"),
                }
            }
            self.saved_tick = *tick;
            self.saves.pop_front();
        }
        Ok(())
    }

    pub fn commit(&mut self, tick: u64, wait: bool) -> anyhow::Result<()> {
        self.confirmed(wait)?;
        if !self.dirty.is_empty() {
            anyhow::ensure!(self.saves.len() < 3, "Speicherdienst antwortet nicht");
            let (done, result) = mpsc::channel();
            let batch = std::mem::take(&mut self.dirty);
            self.jobs
                .as_ref()
                .unwrap()
                .try_send(Task::Save(Box::new(batch), done))
                .map_err(|_| anyhow::anyhow!("Speicherauftrag nicht angenommen"))?;
            self.saves.push_back((tick, result));
        }
        self.confirmed(wait)
    }

    pub fn update(
        &mut self,
        chunks: &mut BTreeMap<Key, Chunk>,
        ships: &BTreeMap<String, super::ship::Ship>,
        tick: u64,
        wanted: &BTreeSet<Key>,
        order: &[Key],
    ) -> anyhow::Result<usize> {
        self.requested.retain(|at, _| wanted.contains(at));
        self.last_used.retain(|at, t| {
            if wanted.contains(at) {
                *t = tick
            }
            let keep = tick - *t < RELEASE_TICKS || self.dirty.revisions.contains_key(at);
            if !keep {
                chunks.remove(at);
            }
            keep
        });
        loop {
            let item = match self.results.try_recv() {
                Ok(value) => value?,
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => anyhow::bail!("Geländedienst ausgefallen"),
            };
            let (at, serial, mut chunk) = item;
            self.outstanding -= 1;
            if self.requested.get(&at) != Some(&serial) {
                continue;
            }
            self.requested.remove(&at);
            if chunks.len() >= CACHE_LIMIT {
                let Some((&old, _)) = self
                    .last_used
                    .iter()
                    .filter(|(k, _)| !wanted.contains(*k) && !self.dirty.revisions.contains_key(*k))
                    .min_by_key(|(_, t)| *t)
                else {
                    continue;
                };
                chunks.remove(&old);
                self.last_used.remove(&old);
            }
            // Wild grain is additive on existing maps. Never cover player
            // structures, modified columns, cultivated crops or a landing pad.
            if chunk.objects.iter().any(|o| o["kind"] == 10) {
                let wild = |obj: &serde_json::Value| {
                    obj["kind"] == 10 && obj["id"].as_str().is_some_and(|id| id.starts_with('g'))
                };
                let cell =
                    |obj: &serde_json::Value| super::grove::pos(obj).map(|p| p.floor() as i32);
                let occupied: BTreeSet<_> = chunk
                    .objects
                    .iter()
                    .filter(|o| !wild(o))
                    .map(cell)
                    .collect();
                let before = chunk.objects.len();
                chunk.objects.retain(|o| {
                    if !wild(o) {
                        return true;
                    }
                    let pos = cell(o);
                    let Some((_, i)) = super::address(pos) else {
                        return false;
                    };
                    !occupied.contains(&pos)
                        && !ships.values().any(|ship| ship.reserved(pos))
                        && !chunk.edited.contains(&i)
                        && !chunk.edited.contains(&(i - 256))
                        && chunk.blocks[i] == 0
                        && chunk.blocks[i - 256] == crate::CATALOG.ids["grass"]
                });
                if before != chunk.objects.len() {
                    chunk.rebuild_obstacles();
                }
            }
            chunks.insert(at, chunk);
            self.last_used.insert(at, tick);
        }
        for &at in order {
            if self.outstanding >= JOB_LIMIT {
                break;
            }
            if chunks.contains_key(&at) || self.requested.contains_key(&at) {
                continue;
            }
            self.serial += 1;
            match self
                .jobs
                .as_ref()
                .unwrap()
                .try_send(Task::Load(at, self.serial))
            {
                Ok(()) => {
                    self.outstanding += 1;
                    self.requested.insert(at, self.serial);
                }
                Err(TrySendError::Full(_)) => break,
                Err(TrySendError::Disconnected(_)) => {
                    anyhow::bail!("Geländedienst nicht verfügbar")
                }
            }
        }
        Ok(self.outstanding)
    }
}

impl Drop for Stream {
    fn drop(&mut self) {
        self.jobs.take();
        if let Some(thread) = self.worker.take() {
            let _ = thread.join();
        }
    }
}
