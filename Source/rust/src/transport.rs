//! HTTP and WebSocket adapter. Only typed input reaches the simulation.
use crate::{
    VERSION,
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
const JOIN_TIMEOUT: Duration = Duration::from_secs(8);
const WRITE_TIMEOUT: Duration = Duration::from_secs(4);
const IDLE_TIMEOUT: Duration = Duration::from_secs(30);

#[derive(Clone)]
struct Host {
    accounts: Arc<BTreeMap<String, Identity>>,
    stats: Arc<Stats>,
    origin: String,
    waiting: mpsc::Sender<Peer>,
    slots: Arc<Semaphore>,
    stop: watch::Receiver<bool>,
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
) -> (Router, Connections) {
    let host = Host {
        accounts: Arc::new(accounts),
        stats,
        origin,
        waiting,
        stop,
        slots: Arc::new(Semaphore::new(MAX_SOCKETS)),
    };
    let connections = Connections(host.slots.clone());
    let router = Router::new()
        .route("/api/status", get(status))
        .route(
            "/api/{*path}",
            axum::routing::any(|| async {
                (
                    StatusCode::NOT_FOUND,
                    Json(json!({"error":"Unbekannte API-Anfrage."})),
                )
            }),
        )
        .route("/play", get(upgrade));
    #[cfg(feature = "reference")]
    let router = router.route("/api/reference", axum::routing::post(reference_login));
    let router = router
        .layer(DefaultBodyLimit::max(WIRE.limits.client_bytes))
        .with_state(host);
    (router, connections)
}

async fn status(State(host): State<Host>) -> Json<Value> {
    let s = &host.stats;
    Json(json!({
        "version": VERSION, "protocol":WIRE.protocol, "catalog":WIRE.catalog,
        "world":s.world, "maintenance":s.maintenance.load(Relaxed), "stopping":s.stopping.load(Relaxed),
        "tick":s.tick.load(Relaxed), "tick_us":s.last_us.load(Relaxed),
        "peak_us":s.peak_us.load(Relaxed), "dropped_steps":s.dropped_steps.load(Relaxed),
        "connections":s.connected.load(Relaxed), "players":s.players.load(Relaxed),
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
        .is_none_or(|v| v.as_bytes() != host.origin.as_bytes())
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
        .is_some_and(|v| v.as_bytes() != host.origin.as_bytes())
    {
        return StatusCode::FORBIDDEN.into_response();
    }
    if host.stats.maintenance.load(Relaxed) || host.stats.stopping.load(Relaxed) {
        return StatusCode::SERVICE_UNAVAILABLE.into_response();
    }
    let account = account(&host, &headers);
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
                reason = play(&mut ws, &host,account) => reason,
            };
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

async fn play(ws: &mut WebSocket, host: &Host, account: Option<Identity>) -> &'static str {
    let Ok(Some(Ok(Message::Text(text)))) = timeout(JOIN_TIMEOUT, ws.recv()).await else {
        return "join_timeout";
    };
    let Some(Client::Join(offer)) = decode(&text) else {
        write(ws, reject("join", "Ungültiger Beitritt.")).await;
        return "join";
    };
    if let Err(why) = WIRE.negotiate(&offer) {
        write(ws, reject("version", why)).await;
        return "version";
    }
    let (incoming, input) = mpsc::channel(WIRE.limits.input_window);
    let (ordered, mut output) = mpsc::channel(16);
    let (latest, mut frame) = watch::channel(None);
    if host
        .waiting
        .try_send(Peer {
            account,
            input,
            ordered,
            latest,
            stalled: false,
        })
        .is_err()
    {
        write(ws, reject("busy", "Der Server ist ausgelastet.")).await;
        return "backpressure";
    }
    let mut last_input = Instant::now();
    loop {
        tokio::select! {
            biased;
            _ = tokio::time::sleep_until(last_input + IDLE_TIMEOUT) => return "timeout",
            msg = output.recv() => {
                let Some(value) = msg else {return "server"};
                if !write(ws,value.into_value()).await {return "backpressure"}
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
                        if incoming.try_send(value).is_err() {return "backpressure"}
                        last_input=Instant::now();
                    }
                    Some(Ok(Message::Ping(_)|Message::Pong(_))) => {}
                    Some(Ok(Message::Binary(_))) => return "binary",
                    _ => return "client",
                }
            }
        }
    }
}
