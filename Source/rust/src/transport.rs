//! HTTP and WebSocket adapter. Only typed input reaches the simulation.
mod accounts;
use crate::{
    VERSION,
    auth::{Auth, lookup},
    protocol::{Client, WIRE, reject},
    simulation::{Identity, Peer, Stats},
};
use axum::{
    Json, Router,
    extract::{
        DefaultBodyLimit, State, WebSocketUpgrade,
        ws::{CloseFrame, Message, WebSocket},
    },
    http::{HeaderMap, StatusCode, header},
    response::{IntoResponse, Response},
    routing::get,
};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    sync::{Arc, atomic::Ordering::Relaxed},
    time::Duration,
};
use tokio::{
    sync::{Semaphore, mpsc, watch},
    time::{Instant, timeout},
};

const MAX_SOCKETS: usize = 64;
const JOIN_TIMEOUT: Duration = Duration::from_secs(16);
const WRITE_TIMEOUT: Duration = Duration::from_secs(4);
const IDLE_TIMEOUT: Duration = Duration::from_secs(30);
const WEB_LOAD_TIMEOUT: Duration = Duration::from_secs(60);

#[derive(Clone)]
struct Host {
    auth: Auth,
    proxy: bool,
    accounts: Arc<BTreeMap<String, Identity>>,
    stats: Arc<Stats>,
    origin: String,
    waiting: mpsc::Sender<Peer>,
    slots: Arc<Semaphore>,
    stop: watch::Receiver<bool>,
}

impl Host {
    // The two public sites use one simulation. Never mix their browser origins.
    fn site(&self, headers: &HeaderMap) -> Option<&str> {
        let authority = headers.get(header::HOST)?.to_str().ok()?;
        let current = self.origin.as_str();
        if current == "https://humanoids.r4server.eu" && authority == "r4craft.r4server.eu" {
            return Some("https://r4craft.r4server.eu");
        }
        (current.split_once("://")?.1 == authority).then_some(current)
    }
}

// HTTP upgrades outlive the HTTP server. Wait for close frames before leaving Tokio.
pub struct Connections(Arc<Semaphore>);
impl Connections {
    pub async fn drain(self) {
        let _ = timeout(
            WRITE_TIMEOUT + Duration::from_secs(1),
            self.0.acquire_many(MAX_SOCKETS as u32),
        )
        .await;
    }
}

pub fn routes(
    stats: Arc<Stats>,
    origin: String,
    waiting: mpsc::Sender<Peer>,
    stop: watch::Receiver<bool>,
    accounts: BTreeMap<String, Identity>,
    auth: Auth,
) -> (Router, Connections) {
    let host = Host {
        auth,
        proxy: std::env::var("TRUST_LOCAL_PROXY").as_deref() == Ok("1"),
        accounts: Arc::new(accounts),
        stats,
        origin,
        waiting,
        stop,
        slots: Arc::new(Semaphore::new(MAX_SOCKETS)),
    };
    let connections = Connections(host.slots.clone());
    let router = Router::new()
        .route("/api/compatibility", get(compatibility))
        .route("/api/status", get(status).post(post_status))
        .route("/api/{action}", axum::routing::post(accounts::handle))
        .route("/play", get(upgrade));
    #[cfg(feature = "reference")]
    let router = router.route("/api/reference", axum::routing::post(reference_login));
    let router = router
        .layer(DefaultBodyLimit::max(WIRE.limits.client_bytes))
        .with_state(host);
    (router, connections)
}

async fn compatibility() -> Json<Value> {
    Json(
        json!({"version":VERSION,"minimum":WIRE.minimum_client,"protocol":WIRE.protocol,"catalog":WIRE.catalog}),
    )
}

async fn post_status(host: State<Host>, headers: HeaderMap, body: axum::body::Bytes) -> Response {
    accounts::handle(
        host,
        axum::extract::Path("status".to_owned()),
        headers,
        body,
    )
    .await
}

async fn status(State(host): State<Host>) -> Json<Value> {
    let s = &host.stats;
    Json(json!({
        "version": VERSION, "protocol":WIRE.protocol, "minimum":WIRE.minimum_client, "catalog":WIRE.catalog,
        "world":s.world, "maintenance":s.maintenance.load(Relaxed), "stopping":s.stopping.load(Relaxed),
        "save_tick":s.saved_tick.load(Relaxed),"save_failed":s.failed.load(Relaxed),
        "backup_ms":s.last_backup.load(Relaxed),"tick":s.tick.load(Relaxed), "tick_us":s.last_us.load(Relaxed),
        "peak_us":s.peak_us.load(Relaxed), "dropped_steps":s.dropped_steps.load(Relaxed),
        "connections":s.connected.load(Relaxed), "players":s.players.load(Relaxed),
        "chunks":s.chunks.load(Relaxed),"terrain_jobs":s.jobs.load(Relaxed),
        "terrain_queue_max":s.queue_max.load(Relaxed),"terrain_deferred":s.deferred.load(Relaxed),
        "disconnects":s.disconnects.load(Relaxed), "overflows":s.overflow.load(Relaxed)
    }))
}

#[cfg(feature = "reference")]
async fn reference_login(
    State(host): State<Host>,
    headers: HeaderMap,
    Json(data): Json<Value>,
) -> Response {
    let code = data["key"].as_str().unwrap_or_default();
    if headers
        .get(header::ORIGIN)
        .is_none_or(|v| Some(v.as_bytes()) != host.site(&headers).map(str::as_bytes))
        || !host.accounts.contains_key(code)
        || !code.bytes().all(|c| c.is_ascii_hexdigit())
    {
        return StatusCode::FORBIDDEN.into_response();
    }
    (
        StatusCode::NO_CONTENT,
        [(
            header::SET_COOKIE,
            format!("r4dev={code}; Secure; HttpOnly; SameSite=Strict; Path=/play"),
        )],
    )
        .into_response()
}

fn account(host: &Host, headers: &HeaderMap) -> Option<Identity> {
    let key = if headers.contains_key(header::ORIGIN) {
        headers
            .get(header::COOKIE)?
            .to_str()
            .ok()?
            .split(';')
            .find_map(|s| s.trim().strip_prefix("r4dev="))?
    } else {
        headers
            .get(header::AUTHORIZATION)?
            .to_str()
            .ok()?
            .strip_prefix("Bearer ")?
    };
    host.accounts.get(key).cloned()
}

async fn upgrade(State(host): State<Host>, headers: HeaderMap, ws: WebSocketUpgrade) -> Response {
    if headers
        .get(header::ORIGIN)
        .is_some_and(|v| Some(v.as_bytes()) != host.site(&headers).map(str::as_bytes))
    {
        return StatusCode::FORBIDDEN.into_response();
    }
    if host.stats.maintenance.load(Relaxed)
        || host.stats.closing.load(Relaxed)
        || host.stats.stopping.load(Relaxed)
    {
        return StatusCode::SERVICE_UNAVAILABLE.into_response();
    }
    let Ok(visitor) = accounts::visitor(&host, &headers, true) else {
        return StatusCode::FORBIDDEN.into_response();
    };
    let sid = visitor.key(&visitor.session);
    let mut revoked = host.auth.revoked.subscribe();
    if host.auth.limit(&visitor.ip, "ws", 25).is_err() {
        return StatusCode::TOO_MANY_REQUESTS.into_response();
    }
    let account = if host.accounts.is_empty() {
        let auth = host.auth.clone();
        let token = sid.clone();
        let Ok(_task) = auth.tasks.clone().try_acquire_owned() else {
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        };
        match tokio::task::spawn_blocking(move || lookup(&auth.store()?.server, &token)).await {
            Ok(Ok(account)) => account,
            _ => return StatusCode::SERVICE_UNAVAILABLE.into_response(),
        }
    } else {
        account(&host, &headers)
    };
    let Some(account) = account else {
        return StatusCode::UNAUTHORIZED.into_response();
    };
    let Ok(slot) = host.slots.clone().try_acquire_owned() else {
        return StatusCode::SERVICE_UNAVAILABLE.into_response();
    };
    ws.max_message_size(WIRE.limits.client_bytes)
        .max_frame_size(WIRE.limits.client_bytes)
        .write_buffer_size(0)
        .max_write_buffer_size(WIRE.limits.server_bytes * 2)
        .on_upgrade(move |mut ws| async move {
            let _slot = slot;
            host.stats.connected.fetch_add(1, Relaxed);
            let mut stop = host.stop.clone();
            let reason = tokio::select! {
                _ = stop.wait_for(|done| *done) => "shutdown",
                _ = async {while let Ok(old)=revoked.recv().await {if old==sid {break}}} => "revoked",
                reason = play(&mut ws, &host,account) => reason,
            };
            if reason=="revoked" {
                write(&mut ws,reject("replaced","Die Sitzung wurde beendet. Bitte erneut anmelden.")).await;
            }
            let code = match reason {
                "shutdown" => 1001,
                "server" | "client" => 1000,
                "backpressure" | "busy" => 1013,
                _ => 1008,
            };
            let close = CloseFrame {
                code,
                reason: reason.into(),
            };
            let _ = timeout(WRITE_TIMEOUT, ws.send(Message::Close(Some(close)))).await;
            host.stats.connected.fetch_sub(1, Relaxed);
            host.stats.disconnects.fetch_add(1, Relaxed);
            if reason == "backpressure" {
                host.stats.overflow.fetch_add(1, Relaxed);
            }
            eprintln!("Verbindung beendet ({reason})");
        })
}

fn decode(text: &str) -> Option<Client> {
    serde_json::from_str(text).ok().filter(Client::valid)
}

async fn write(ws: &mut WebSocket, value: Value) -> bool {
    let Ok(text) = serde_json::to_string(&value) else {
        return false;
    };
    text.len() <= WIRE.limits.server_bytes
        && matches!(
            timeout(WRITE_TIMEOUT, ws.send(Message::Text(text.into()))).await,
            Ok(Ok(()))
        )
}

async fn play(ws: &mut WebSocket, host: &Host, mut account: Identity) -> &'static str {
    let started = std::time::Instant::now();
    let text = match timeout(JOIN_TIMEOUT, ws.recv()).await {
        Ok(Some(Ok(Message::Text(text)))) => text,
        Err(_) => return "join_timeout",
        Ok(None | Some(Ok(Message::Close(_)))) => return "closed_before_join",
        Ok(Some(Err(_))) => return "join_transport_error",
        _ => return "invalid_join_frame",
    };
    if started.elapsed() >= Duration::from_secs(2) {
        eprintln!(
            "Verzögerter Beitritt nach {} ms",
            started.elapsed().as_millis()
        );
    }
    let Some(Client::Join(offer)) = decode(&text) else {
        write(ws, reject("join", "Ungültiger Beitritt.")).await;
        return "join";
    };
    if let Err(why) = WIRE.negotiate(&offer) {
        write(ws, reject("version", why)).await;
        return "version";
    }
    if host.accounts.is_empty() && host.stats.world.is_some() {
        let auth = host.auth.clone();
        let player = account.id.clone();
        let entry = tokio::task::spawn_blocking(move || -> anyhow::Result<_> {
            let store = auth.store()?;
            let mut world = store
                .active_world()?
                .ok_or_else(|| anyhow::anyhow!("Welt fehlt"))?;
            store.enter(&mut world, &player)
        })
        .await;
        let Ok(Ok(state)) = entry else {
            write(ws, reject("storage", "Spielstand nicht verfügbar.")).await;
            return "storage";
        };
        account.state = Some(state);
    }
    let (incoming, input) = mpsc::channel(WIRE.limits.input_window + 1);
    let (ordered, mut output) = mpsc::channel(16);
    let (bulk, mut landscape) = mpsc::channel(4);
    let ping = std::sync::Arc::new(std::sync::atomic::AtomicU64::new(0));
    let mut parts = std::collections::VecDeque::new();
    let (latest, mut frame) = watch::channel(None);
    if host
        .waiting
        .try_send(Peer {
            account: Some(account),
            ping: ping.clone(),
            input,
            ordered,
            bulk,
            latest,
            stalled: false,
        })
        .is_err()
    {
        write(ws, reject("busy", "Der Server ist ausgelastet.")).await;
        return "backpressure";
    }
    // A cold WebGL draw can block both input and the browser game's heartbeat.
    let mut idle = match offer.platform {
        crate::protocol::Platform::Web => WEB_LOAD_TIMEOUT,
        _ => IDLE_TIMEOUT,
    };
    let mut last_input = Instant::now();
    let mut probe = tokio::time::interval(Duration::from_secs(5));
    probe.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    let mut sent = None;
    let mut number = 0u64;
    loop {
        tokio::select! {
            biased;
            _ = tokio::time::sleep_until(last_input + idle) => return "timeout",
            _ = probe.tick() => {
                number=number.wrapping_add(1);
                sent=Some(Instant::now());
                let message=Message::Ping(number.to_be_bytes().to_vec().into());
                if !matches!(timeout(WRITE_TIMEOUT,ws.send(message)).await,Ok(Ok(()))) {
                    return "backpressure"
                }
            }
            msg = output.recv() => {
                let Some(value) = msg else {return "server"};
                if !write(ws,value).await {return "backpressure"}
            }
            ok = frame.changed() => {
                if ok.is_err() {continue}
                let value=frame.borrow_and_update().clone();
                if let Some(value)=value && !write(ws,value).await {return "backpressure"}
            }
            message = ws.recv() => {
                match message {
                    Some(Ok(Message::Text(s))) => {
                        let Some(value) = decode(&s) else {return "invalid"};
                        if matches!(value,Client::Join(_)) {return "duplicate_join"}
                        if matches!(value, Client::Ready { .. }) {
                            idle = IDLE_TIMEOUT;
                        }
                        if incoming.try_send(value).is_err() {return "backpressure"}
                        last_input=Instant::now();
                    }
                    Some(Ok(Message::Pong(echo))) if echo[..]==number.to_be_bytes() => {
                        if let Some(start)=sent.take() {ping.store(start.elapsed().as_micros().max(1) as u64,Relaxed);}
                    }
                    Some(Ok(Message::Ping(_)|Message::Pong(_))) => {}
                    Some(Ok(Message::Binary(_))) => return "binary",
                    _ => return "client",
                }
            }
            _ = std::future::ready(()), if !parts.is_empty() => {
                if !write(ws,parts.pop_front().unwrap()).await {return "backpressure"}
            }
            packet = landscape.recv(), if parts.is_empty() => {
                let Some(packet) = packet else {return "server"};
                parts = packet.split();
            }
        }
    }
}
