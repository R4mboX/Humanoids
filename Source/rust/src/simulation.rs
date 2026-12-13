//! Fixed time steps on a dedicated thread. No sockets, file handles or platform signals.
use crate::{
    CATALOG, VERSION,
    protocol::{Client, Delivery, Packet, WIRE, reject},
    world::{Cell, Key, Position, World},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::{BTreeMap, VecDeque};
use std::{
    sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed},
    thread,
    time::{Duration, Instant},
};
use tokio::sync::{mpsc, watch};

#[derive(Default)]
pub struct Stats {
    pub world_name: Option<String>,
    pub world: Option<String>,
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
    pub account: Option<Identity>,
    pub input: mpsc::Receiver<Client>,
    pub ordered: mpsc::Sender<Packet>,
    pub latest: watch::Sender<Option<Value>>,
    pub stalled: bool,
}

impl Peer {
    pub fn send(&mut self, message: Value) {
        if self.stalled {
            return;
        }
        match WIRE.delivery(message["t"].as_str().expect("Nachrichtentyp")) {
            Delivery::Ordered => self.stalled = self.ordered.try_send(message.into()).is_err(),
            Delivery::Latest => self.stalled = self.latest.send(Some(message)).is_err(),
        }
    }
}

#[derive(Clone, Deserialize)]
pub struct Identity {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub offset: i32,
    #[serde(skip)]
    pub spawn: Option<Position>,
}

struct Player {
    peer: Peer,
    name: String,
    p: Position,
    yaw: f64,
    pitch: f64,
    ready: bool,
    pending: VecDeque<Key>,
    seq: u64,
    available_ms: u64,
    results: VecDeque<(String, Value)>,
}

impl Player {
    fn send_part(&mut self, world: &World) {
        for _ in 0..2 {
            if self.peer.ordered.capacity() < 4 {
                break;
            }
            let Some(at) = self.pending.pop_front() else {
                break;
            };
            let Some(c) = world.chunks.get(&at) else {
                continue;
            };
            let packet = Packet::Terrain {
                at,
                rev: c.rev,
                blocks: c.blocks.clone(),
            };
            if self.peer.ordered.try_send(packet).is_err() {
                self.peer.stalled = true;
                break;
            }
            self.peer
                .send(json!({"t":"objects","at":at,"rev":c.rev,"objects":c.objects}));
        }
    }

    fn input(&mut self, world: &mut World, changes: &mut Vec<Value>) {
        self.available_ms =
            (self.available_ms + CATALOG.timing.step_ms).min(u64::from(WIRE.limits.input_ms));
        for _ in 0..8 {
            let Ok(command) = self.peer.input.try_recv() else {
                break;
            };
            match command {
                Client::Ready { world: id } if id == world.id && self.pending.is_empty() => {
                    self.ready = true
                }
                Client::Ping { seq } => self.peer.send(json!({"t":"pong","seq":seq})),
                Client::Sync { at }
                    if world.chunks.contains_key(&at) && !self.pending.contains(&at) =>
                {
                    self.pending.push_front(at)
                }
                Client::Input(mut i) if self.ready && i.seq > self.seq => {
                    i.span_ms = i.span_ms.min(self.available_ms as u16);
                    self.available_ms -= u64::from(i.span_ms);
                    world.walk(&mut self.p, &i);
                    self.seq = i.seq;
                    self.yaw = i.yaw;
                    self.pitch = i.pitch;
                }
                Client::Action { uid, kind, args } if self.ready => {
                    if let Some((_, reply)) = self.results.iter().find(|(k, _)| *k == uid) {
                        self.peer.send(reply.clone());
                        continue;
                    }
                    let change = self.change(world, &kind, args);
                    let ok = change.is_some();
                    if let Some(delta) = change {
                        changes.push(delta);
                    }
                    let reply = json!({"t":"result","uid":uid,"ok":ok,"reason":if ok {""} else {"Block nicht erreichbar."}});
                    self.peer.send(reply.clone());
                    self.results.push_back((uid, reply));
                    if self.results.len() > 64 {
                        self.results.pop_front();
                    }
                }
                _ => {}
            }
        }
        self.send_part(world);
    }

    fn change(&self, world: &mut World, kind: &str, args: Value) -> Option<Value> {
        let cell: Cell = serde_json::from_value(args.get("cell")?.clone()).ok()?;
        let [x, y, z] = cell.map(|v| f64::from(v) + 0.5);
        let [px, py, pz] = self.p;
        if (x - px).hypot(z - pz).hypot(y - py - 1.6) > 5.0 {
            return None;
        }
        let old = world.get(cell)?;
        let block = match kind {
            "build"
                if old == 0
                    && world.get([cell[0], cell[1] - 1, cell[2]])? != 0
                    && ((x - px).abs() > 0.8 || (z - pz).abs() > 0.8) =>
            {
                CATALOG.ids["clay"]
            }
            "mine" if old == CATALOG.ids["clay"] => 0,
            _ => return None,
        };
        let (at, index, rev) = world.edit(cell, block)?;
        Some(json!({"t":"block","at":at,"rev":rev,"changes":[{"index":index,"block":block}]}))
    }
}

#[derive(Default)]
pub struct Game {
    tick: u64,
    world: Option<World>,
    players: BTreeMap<String, Player>,
    positions: BTreeMap<String, Position>,
}

impl Game {
    pub fn new(world: Option<World>) -> Self {
        Self {
            world,
            ..Self::default()
        }
    }

    pub fn world_id(&self) -> Option<String> {
        self.world.as_ref().map(|world| world.id.clone())
    }

    fn join(&mut self, mut peer: Peer) {
        let Some(world) = &self.world else {
            peer.send(reject("no_world", "Keine Spielwelt eingerichtet."));
            return;
        };
        let Some(identity) = peer.account.take() else {
            peer.send(reject("login", "Bitte erneut anmelden."));
            return;
        };
        let id = identity.id;
        let mut spawn = identity.spawn.unwrap_or(world.spawn);
        spawn[0] += f64::from(identity.offset);
        let p = self.positions.get(&id).copied().unwrap_or(spawn);
        let mut pending: Vec<_> = world.chunks.keys().copied().collect();
        pending.sort_by_key(|[x, z]| {
            (x - (p[0] / 16.).floor() as i32).pow(2) + (z - (p[2] / 16.).floor() as i32).pow(2)
        });
        if let Some(mut old) = self.players.remove(&id) {
            old.peer
                .send(reject("replaced", "An einem anderen Gerät angemeldet."));
        }
        peer.send(
            json!({"t":"welcome","initial_chunks":pending.len(),"world":world.id,"self":id,"p":p,"tick":self.tick,
            "version":VERSION,"protocol":WIRE.protocol,"catalog":WIRE.catalog}),
        );
        self.players.insert(
            id,
            Player {
                peer,
                name: identity.name,
                p,
                yaw: 0.,
                pitch: -0.6,
                ready: false,
                pending: pending.into(),
                seq: 0,
                available_ms: 100,
                results: VecDeque::new(),
            },
        );
    }

    fn step(&mut self, waiting: &mut mpsc::Receiver<Peer>, stats: &Stats) {
        self.tick += 1;
        stats.tick.store(self.tick, Relaxed);
        let maintenance = stats.maintenance.load(Relaxed);
        self.players.retain(|id, player| {
            if maintenance {
                player
                    .peer
                    .send(reject("maintenance", "Der Server ist in Wartung."));
            }
            if player.peer.stalled {
                stats.overflow.fetch_add(1, Relaxed);
            }
            if maintenance || player.peer.ordered.is_closed() || player.peer.stalled {
                self.positions.insert(id.clone(), player.p);
                return false;
            }
            true
        });
        for _ in 0..4 {
            let Ok(mut peer) = waiting.try_recv() else {
                break;
            };
            if maintenance {
                peer.send(reject("maintenance", "Der Server ist in Wartung."));
            } else {
                self.join(peer);
            }
        }
        let Some(world) = self.world.as_mut() else {
            return;
        };
        let mut changes = Vec::new();
        for player in self.players.values_mut() {
            player.input(world, &mut changes);
        }
        for change in changes {
            for player in self.players.values_mut() {
                player.peer.send(change.clone());
            }
        }
        if !(self.tick * CATALOG.timing.step_ms).is_multiple_of(CATALOG.timing.snapshot_ms) {
            return;
        }
        let players:Vec<_>=self.players.iter().filter(|(_,p)|p.ready).map(|(id,p)| json!({
            "id":id, "name":p.name,"body":{"p":p.p,"yaw":p.yaw,"pitch":p.pitch,"vy":0.0,"ground":true},
            "hand":0,"gear":[null,null,null,null]
        })).collect();
        stats.players.store(players.len() as u64, Relaxed);
        for p in self.players.values_mut().filter(|p| p.ready) {
            p.peer
                .send(json!({"t":"frame","tick":self.tick,"seq":p.seq,"players":players}));
        }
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
