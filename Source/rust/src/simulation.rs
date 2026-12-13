//! Fixed time steps on a dedicated thread. No sockets, file handles or platform signals.
mod items;
mod save;
mod terrain;
mod weather;
use crate::{
    CATALOG, VERSION,
    movement::{Body, Clock},
    protocol::{Client, Delivery, Packet, WIRE, reject},
    world::{Cell, Key, World},
};
use crate::{
    items::Drops,
    storage::{PlayerState, now_ms},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::BTreeMap;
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
    pub chunks: AtomicU64,
    pub jobs: AtomicU64,
    pub deferred: AtomicU64,
    pub queue_max: AtomicU64,
    pub failed: AtomicBool,
    pub saved_tick: AtomicU64,
    pub save_request: AtomicU64,
    pub save_done: AtomicU64,
    pub backup_request: AtomicU64,
    pub backup_done: AtomicU64,
    pub last_backup: AtomicU64,
}

/// Complete movement frames can replace pending frames. Other messages are ordered.
/// If reliable delivery becomes impossible, close the connection and resync on rejoin.
pub struct Peer {
    pub account: Option<Identity>,
    pub input: mpsc::Receiver<Client>,
    pub ordered: mpsc::Sender<Value>,
    pub bulk: mpsc::Sender<Packet>,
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

#[derive(Clone, Deserialize)]
pub struct Identity {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub offset: i32,
    #[serde(skip)]
    pub state: Option<PlayerState>,
}

struct Player {
    peer: Peer,
    name: String,
    body: Body,
    clock: Clock,
    station: weather::Station,
    state: PlayerState,
    checkpoint: PlayerState,
    landing: f64,
    ready: bool,
    radius: u8,
    view: Vec<Key>,
    known: BTreeMap<Key, u64>,
    plan: Option<(Key, u8, usize, i32)>,
    sent_rev: Option<u64>,
    replies: Vec<Value>,
    pickup_after: i64,
}

impl Player {
    fn input(
        &mut self,
        world: &mut World,
        drops: &mut Drops,
        now: i64,
        changes: &mut Vec<(Key, Value)>,
    ) {
        for _ in 0..=WIRE.limits.input_window {
            let Ok(command) = self.peer.input.try_recv() else {
                break;
            };
            match command {
                Client::Ready { world: id } if id == world.id && terrain::entry_loaded(self) => {
                    self.ready = true
                }
                Client::Ping { seq } => self.peer.send(json!({"t":"pong","seq":seq})),
                Client::View { radius } => self.radius = radius,
                Client::Sync { world: id, at } if id == world.id => {
                    if let Some(rev) = self.known.get_mut(&at) {
                        *rev = 0;
                    }
                }
                Client::Input(i) if self.ready => {
                    self.clock.record(i);
                    self.body.yaw = self.clock.keys.yaw;
                    self.body.pitch = self.clock.keys.pitch;
                }
                Client::Action { uid, kind, args } if self.ready => {
                    if let Some((_, reply)) = self.state.results.iter().find(|(k, _)| *k == uid) {
                        self.replies.push(reply.clone());
                        continue;
                    }
                    let action = match kind.as_str() {
                        "build" | "mine" => {
                            if let Some(delta) = self.change(world, &kind, args) {
                                changes.push(delta);
                                Ok(())
                            } else {
                                Err("Block nicht erreichbar.")
                            }
                        }
                        _ => self.inventory_action(world, drops, &kind, &args, now),
                    };
                    let reply = json!({"t":"result","uid":uid,"ok":action.is_ok(),"reason":action.err().unwrap_or("")});
                    self.replies.push(reply.clone());
                    self.state.results.push_back((uid, reply));
                    if self.state.results.len() > 64 {
                        self.state.results.pop_front();
                    }
                }
                _ => {}
            }
        }
    }

    fn change(&self, world: &mut World, kind: &str, args: Value) -> Option<(Key, Value)> {
        let cell: Cell = serde_json::from_value(args.get("cell")?.clone()).ok()?;
        let [x, y, z] = cell.map(|v| f64::from(v) + 0.5);
        let [px, py, pz] = self.body.p;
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
        Some((
            at,
            json!({"t":"block","world":world.id,"at":at,"rev":rev,"changes":[{"index":index,"block":block}]}),
        ))
    }
}

#[derive(Default)]
pub struct Game {
    tick: u64,
    pub drops: Drops,
    world: Option<World>,
    atmosphere: Option<crate::climate::Sky>,
    players: BTreeMap<String, Player>,
    recent: BTreeMap<String, (u64, PlayerState)>,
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
        let mut state = identity.state.unwrap_or_else(|| {
            let mut spawn = world.spawn;
            spawn[0] += f64::from(identity.offset);
            PlayerState::fresh(spawn)
        });
        if let Some((_, recent)) = self.recent.remove(&id) {
            state = recent;
        }
        let mut checkpoint = state.clone();
        if let Some(mut old) = self.players.remove(&id) {
            old.snapshot();
            state = old.state;
            checkpoint = old.checkpoint;
            old.peer
                .send(reject("replaced", "An einem anderen Gerät angemeldet."));
        }
        let p = state.p;
        peer.send(
            json!({"t":"welcome","initial_chunks":crate::world::stream::FIRST,"world":world.id,"self":id,"p":p,"tick":self.tick,
            "version":VERSION,"protocol":WIRE.protocol,"catalog":WIRE.catalog}),
        );
        self.players.insert(
            id,
            Player {
                peer,
                name: identity.name,
                body: Body {
                    yaw: state.yaw,
                    pitch: state.pitch,
                    ..Body::from_position(p)
                },
                clock: Clock::default(),
                station: Default::default(),
                state,
                checkpoint,
                landing: 0.,
                ready: false,
                radius: 3,
                known: Default::default(),
                view: Vec::new(),
                plan: None,
                sent_rev: None,
                replies: Vec::new(),
                pickup_after: 0,
            },
        );
    }

    fn step(&mut self, waiting: &mut mpsc::Receiver<Peer>, stats: &Stats) {
        self.tick += 1;
        stats.tick.store(self.tick, Relaxed);
        self.retire(stats);
        let maintenance = stats.maintenance.load(Relaxed);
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
            stats
                .save_done
                .store(stats.save_request.load(Relaxed), Relaxed);
            return;
        };
        let now = now_ms();
        world.step_drops(&mut self.drops, now);
        let mut changes = Vec::new();
        for player in self.players.values_mut() {
            player.input(world, &mut self.drops, now, &mut changes);
            if player.ready {
                if self.tick.is_multiple_of(5) {
                    player.nearby(world, &mut self.drops, now)
                }
                player.landing =
                    player
                        .clock
                        .step(&mut player.body, world, CATALOG.timing.step_ms as f64);
                if self.tick.is_multiple_of(CATALOG.motion.air_steps) {
                    let delta = if player.body.underwater(world) {
                        -CATALOG.motion.air_cost
                    } else {
                        CATALOG.motion.air_recovery
                    };
                    player.state.air = (player.state.air + delta).clamp(0., 100.);
                }
            }
        }
        for (at, change) in changes {
            for player in self.players.values_mut() {
                player.delta(at, &change, stats);
            }
        }
        let confirm = self
            .players
            .values()
            .any(|p| !p.replies.is_empty() || p.state.inv_rev != p.checkpoint.inv_rev);
        if !stats.failed.load(Relaxed)
            && let Err(err) = self.save(stats, confirm)
        {
            stats.fail(err);
            return;
        }
        for p in self.players.values_mut() {
            p.publish()
        }
        self.weather();
        self.landscape(stats);
        if !(self.tick * CATALOG.timing.step_ms).is_multiple_of(CATALOG.timing.snapshot_ms) {
            return;
        }
        let players: Vec<_> = self
            .players
            .iter()
            .filter(|(_, p)| p.ready)
            .map(|(id, p)| {
                json!({
                    "id":id, "name":p.name,"body":p.body,"air":p.state.air,
                    "hand":p.state.hand(),"gear":p.state.gear
                })
            })
            .collect();
        stats.players.store(players.len() as u64, Relaxed);
        for p in self.players.values_mut().filter(|p| p.ready) {
            let drops = p.local_drops(&self.drops, now);
            p.peer
                .send(json!({"t":"frame","drops":drops,"tick":self.tick,"seq":p.clock.confirmed,"discarded":p.clock.discarded,"players":players}));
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
        if let Err(err) = self.save(stats, true) {
            stats.fail(err);
        }
    }
}
