//! Fixed time steps on a dedicated thread. No sockets, file handles or platform signals.
mod atlas;
mod blocks;
pub mod control;
mod fishing;
mod grove;
mod items;
mod landing;
mod social;
mod survival;
mod workshop;
use blocks::{Task, Turn, Work};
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
    pub erased: std::sync::Mutex<Vec<String>>,
    pub world_name: Option<String>,
    pub world: Option<String>,
    pub maintenance: AtomicBool,
    pub closing: AtomicBool,
    pub save_us: AtomicU64,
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
    pub ping: std::sync::Arc<AtomicU64>,
    pub input: mpsc::Receiver<Client>,
    pub ordered: mpsc::Sender<Value>,
    pub bulk: mpsc::Sender<Packet>,
    pub latest: watch::Sender<Option<Value>>,
    pub stalled: bool,
}

impl Peer {
    fn gained(&mut self, item: u16, count: u16) {
        self.send(json!({"t":"gained","item":item,"count":count}));
    }

    pub fn send(&mut self, mut message: Value) {
        if message["t"] == "result"
            && let Some(id) = message["message_id"].as_str()
        {
            message["reason"] = crate::protocol::legacy(id).into();
        }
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
    owner: String,
    landing_zone: usize,
    pending_respawn: Option<(String, landing::Respawn)>,
    sent_ships: BTreeMap<String, crate::world::ship::Ship>,
    bench: Option<(String, u64)>,
    name: String,
    body: Body,
    clock: Clock,
    station: weather::Station,
    state: PlayerState,
    checkpoint: PlayerState,
    landing: f64,
    ready: bool,
    kicked: bool,
    radius: u8,
    view: Vec<Key>,
    known: BTreeMap<Key, u64>,
    plan: Option<(Key, u8, usize, i32)>,
    sent_rev: Option<u64>,
    replies: Vec<Value>,
    pickup_after: i64,
    task: Option<Task>,
    last_input: i64,
    survival: survival::Survival,
    atlas: atlas::Atlas,
    chat: social::Chat,
    fishing: fishing::Fishing,
    gesture: (String, i64),
    incarnation: u64,
}

impl Player {
    fn input(&mut self, t: &mut Turn) {
        for _ in 0..=WIRE.limits.input_window {
            let Ok(command) = self.peer.input.try_recv() else {
                break;
            };
            match command {
                Client::Ready { world: id }
                    if !self.ready && id == t.world.id && terrain::entry_loaded(self) =>
                {
                    if self.state.pain_until > t.now {
                        self.peer
                            .send(json!({"t":"hurt","remaining":self.state.pain_until-t.now,"fresh":false}));
                    }
                    self.enter(t);
                    if self.ready {
                        t.messages.push(social::presence(&self.name, true));
                    }
                }
                Client::Chat { uid, text } if self.ready && self.state.death.is_empty() => {
                    self.chat.say(t, &self.name, uid, text)
                }
                Client::Ping { seq } => self.peer.send(json!({"t":"pong","seq":seq})),
                Client::View { radius } => self.radius = radius,
                Client::Sync { world: id, at } if id == t.world.id => {
                    if let Some(rev) = self.known.get_mut(&at) {
                        *rev = 0;
                    }
                }
                Client::Map {
                    world,
                    epoch,
                    at,
                    size,
                    known,
                } if self.ready && world == t.world.id && self.atlas.epoch == epoch => {
                    self.atlas.view(at, size, known)
                }
                Client::Contact { uid, strike } if self.ready => {
                    if let Some(task) = &mut self.task {
                        task.contact(&uid, strike);
                    }
                }
                Client::Fish { op, ms, bite } if self.ready && !self.in_pod() => {
                    self.fish_input(t, &op, ms, bite)
                }
                Client::Swing
                    if self.ready
                        && !self.in_pod()
                        && self.clock.keys.active
                        && self.state.death.is_empty()
                        && !self.fishing.locked()
                        && self.task.is_none()
                        && self.state.pain_until <= t.now
                        && t.now - self.gesture.1 >= 250 =>
                {
                    self.gesture = ("swing".to_string(), t.now);
                }
                Client::Input(i) if self.ready && !self.in_pod() && self.state.death.is_empty() => {
                    if !i.active {
                        self.fishing = Default::default();
                    }
                    self.clock.record(i);
                    self.last_input = t.now;
                    self.body.yaw = self.clock.keys.yaw;
                    self.body.pitch = self.clock.keys.pitch;
                    if self
                        .task
                        .as_ref()
                        .is_some_and(|m| i.reset || !i.active || !m.valid(self, t.world))
                    {
                        self.cancel("");
                    }
                }
                Client::Action { uid, kind, args } if self.ready => {
                    self.action(t, uid, &kind, &args)
                }
                _ => {}
            }
        }
    }
}

#[derive(Default)]
pub struct Game {
    tick: u64,
    control: Option<mpsc::Receiver<control::Request>>,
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
            peer.send(reject("no_world", "server.no_world"));
            return;
        };
        let Some(identity) = peer.account.take() else {
            peer.send(reject("login", "server.login"));
            return;
        };
        let id = identity.id;
        let mut state = identity.state.unwrap_or_else(|| {
            let mut spawn = world.spawn;
            spawn[0] += f64::from(identity.offset);
            let mut initial = PlayerState::fresh(spawn);
            if world.stream.is_none() {
                initial.slots[0] = Some(crate::storage::Stack {
                    id: CATALOG.ids["clay"],
                    n: 1,
                });
            }
            initial
        });
        if let Some((_, recent)) = self.recent.remove(&id) {
            state = recent;
        }
        let mut checkpoint = state.clone();
        if let Some(mut old) = self.players.remove(&id) {
            old.snapshot();
            state = old.state;
            checkpoint = old.checkpoint;
            old.peer.send(reject("replaced", "server.replaced"));
        }
        state.migrate_fishing();
        state.sync_research_quests();
        // Closed pods anchor the occupant, including saves predating a cabin remodel.
        if let Some(ship) = state.ship.as_ref().filter(|s| s.closed) {
            state.p = ship.pod();
        }
        let p = state.p;
        if !state.needs_ship {
            peer.send(landing::welcome(world, &id, p, self.tick));
        }
        self.players.insert(
            id.clone(),
            Player {
                owner: id,
                landing_zone: 0,
                pending_respawn: None,
                sent_ships: Default::default(),
                bench: None,
                peer,
                name: identity.name,
                body: Body {
                    starving: state.food == 0,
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
                kicked: false,
                radius: 3,
                known: Default::default(),
                view: Vec::new(),
                plan: None,
                sent_rev: None,
                replies: Vec::new(),
                pickup_after: 0,
                task: None,
                last_input: 0,
                survival: Default::default(),
                atlas: Default::default(),
                chat: Default::default(),
                fishing: Default::default(),
                gesture: Default::default(),
                incarnation: self.tick,
            },
        );
    }

    fn step(&mut self, waiting: &mut mpsc::Receiver<Peer>, stats: &Stats) {
        self.tick += 1;
        stats.tick.store(self.tick, Relaxed);
        self.retire(stats);
        self.commands(stats);
        let maintenance = stats.maintenance.load(Relaxed) || stats.closing.load(Relaxed);
        for _ in 0..4 {
            let Ok(mut peer) = waiting.try_recv() else {
                break;
            };
            if maintenance {
                peer.send(reject("maintenance", "server.maintenance"));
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
        for id in stats.erased.lock().unwrap().drain(..) {
            world.ships.remove(&id);
            self.recent.remove(&id);
            self.players.remove(&id);
        }
        let now = now_ms();
        let mut deliveries = Vec::new();
        let production = world.production(now, &mut deliveries);
        Self::credit_stations(world, &mut self.players, &mut self.recent, &mut deliveries);
        let occupied: Vec<_> = self
            .players
            .values()
            .filter(|p| !p.state.needs_ship && p.state.death.is_empty())
            .map(|p| p.body.p)
            .collect();
        for player in self.players.values_mut().filter(|p| p.state.needs_ship) {
            player.land(world, &occupied, self.tick);
        }
        for p in self.players.values_mut() {
            p.state.finish_research(now);
            if crate::crafting::complete(
                &mut p.state.jobs,
                &mut p.state.slots,
                now,
                crate::items::crafted,
                &p.owner,
                |delivery| {
                    crate::crafting::credit(&mut p.state.quests, delivery);
                    p.peer.gained(delivery.output, delivery.count);
                },
            ) {
                p.state.sync_research_quests();
                p.state.inv_rev += 1
            }
        }
        let mut t = Turn {
            world,
            now,
            drops: &mut self.drops,
            changes: Vec::new(),
            messages: Vec::new(),
            deliveries,
            positions: self
                .players
                .values()
                .filter(|p| p.ready && p.state.death.is_empty())
                .map(|p| p.body.p)
                .collect(),
        };
        for player in self.players.values_mut() {
            player.input(&mut t);
            player.try_respawn(&mut t);
        }
        for player in self
            .players
            .values_mut()
            .filter(|p| p.ready && p.state.death.is_empty())
        {
            if player.in_pod() {
                continue;
            }
            if player.state.pain_until > 0 && player.state.pain_until <= t.now {
                player.state.pain_until = 0;
                player
                    .peer
                    .send(json!({"t":"hurt","remaining":0,"fresh":false}));
            }
            player.update_fishing(&mut t);
            player.hunger();
            player.landing = if player.fishing.locked() {
                player.clock.freeze();
                0.
            } else {
                player
                    .clock
                    .step(&mut player.body, t.world, CATALOG.timing.step_ms as f64)
            };
            if player.landing > 13.7 {
                player.damage(
                    t.now,
                    ((player.landing - 13.) * 4.).round() as u8,
                    "server.fall",
                );
            }
            if self.tick.is_multiple_of(CATALOG.motion.air_steps) {
                let delta = if player.body.underwater(t.world) {
                    -CATALOG.motion.air_cost
                } else {
                    CATALOG.motion.air_recovery
                };
                player.state.air = (player.state.air + delta).clamp(0., 100.);
                if player.state.air <= 0. {
                    player.damage(t.now, 7, "server.drown");
                }
            }
            if player.state.death.is_empty() {
                player.finish_task(&mut t);
                player.regenerate(t.now);
                if let Some(stream) = &mut t.world.stream {
                    player
                        .atlas
                        .visit(&player.owner, player.body.p, &mut stream.dirty);
                }
            }
        }
        t.world.grow(
            self.players
                .values()
                .filter(|p| p.ready && p.state.death.is_empty())
                .map(|p| p.body.p),
            &mut t.changes,
        );
        if self.tick.is_multiple_of(4) {
            t.world.water(&mut t.changes)
        }
        t.world.save_flow();
        t.world.step_drops(t.drops, now);
        if self.tick.is_multiple_of(5) {
            for p in self.players.values_mut().filter(|p| p.ready && !p.in_pod()) {
                p.nearby(t.world, t.drops, now)
            }
        }
        Self::credit_stations(
            t.world,
            &mut self.players,
            &mut self.recent,
            &mut t.deliveries,
        );
        let messages = t.messages;
        let changes = t.changes;
        for (at, change) in changes {
            for player in self.players.values_mut() {
                player.delta(at, &change, stats);
            }
        }
        let confirm = production
            || self.players.values().any(|p| {
                !p.replies.is_empty()
                    || p.state.ship != p.checkpoint.ship
                    || p.state.inv_rev != p.checkpoint.inv_rev
                    || p.state.death != p.checkpoint.death
                    || p.survival.teleport.is_some()
            });
        if !stats.failed.load(Relaxed)
            && let Err(err) = self.save(stats, confirm)
        {
            stats.fail(err);
            return;
        }
        self.share_pickups();
        for message in messages {
            self.broadcast(message);
        }
        for p in self.players.values_mut() {
            if let Some(world) = &self.world {
                p.vitals(world, self.tick, now);
            }
            p.publish();
            p.chat.flush(&mut p.peer);
            if let Some(world) = &self.world {
                p.bench_update(world, now)
            }
        }
        self.weather();
        self.landscape(stats);
        self.send_maps(stats);
        if !(self.tick * CATALOG.timing.step_ms).is_multiple_of(CATALOG.timing.snapshot_ms) {
            return;
        }
        self.frames(now, stats);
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
