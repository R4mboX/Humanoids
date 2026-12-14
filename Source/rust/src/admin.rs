//! Private administration. Neither this router nor its commands are mounted
//! in the public game router.
mod data;
mod game;
mod jobs;
mod linux;

use anyhow::{Context, Result, bail, ensure};
use axum::{
    Json, Router,
    extract::{DefaultBodyLimit, Path, State},
    http::StatusCode,
    routing::{get, post},
};
use humanoids::{
    VERSION,
    storage::{Store, now_ms},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{path::PathBuf, sync::Arc, time::Duration};
use uuid::Uuid;

pub use game::listen;

pub fn game_running() -> Result<bool> {
    linux::running()
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Current {
    id: Option<Uuid>,
    name: String,
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Op {
    Status {},
    Worlds {},
    Backups {},
    PlayerEvents {},
    Chart {
        x: i32,
        z: i32,
        step: Option<u16>,
    },
    Preview {
        seed: i32,
        scale: f64,
        sea: u8,
        x: i32,
        z: i32,
        step: u8,
        site: Option<[i32; 2]>,
        #[serde(default)]
        center: bool,
        #[serde(default)]
        nearby: bool,
    },
    Start {},
    Stop {},
    Restart {},
    Save {},
    Backup {},
    Motd {
        text: String,
    },
    Message {
        name: Option<String>,
        text: String,
    },
    Recall {
        name: String,
    },
    Kick {
        name: String,
    },
    Ban {
        name: String,
        hours: u32,
        reason: String,
    },
    Unban {
        name: String,
    },
    Climate {
        mode: usize,
        speed: i64,
    },
    Offset {
        minutes: i32,
    },
    Create {
        current: Current,
        generator: u32,
        name: String,
        seed: i32,
        scale: f64,
        sea: u8,
        site: [i32; 2],
    },
    Switch {
        current: Current,
        id: Uuid,
    },
    Unload {
        current: Current,
    },
    Delete {
        current: Current,
    },
    Restore {
        current: Current,
        id: Uuid,
    },
}

impl Op {
    fn query(&self) -> bool {
        matches!(
            self,
            Self::Status {}
                | Self::Worlds {}
                | Self::Backups {}
                | Self::PlayerEvents {}
                | Self::Chart { .. }
                | Self::Preview { .. }
        )
    }
    fn current(&self) -> Option<&Current> {
        match self {
            Self::Create { current, .. }
            | Self::Switch { current, .. }
            | Self::Unload { current }
            | Self::Delete { current }
            | Self::Restore { current, .. } => Some(current),
            _ => None,
        }
    }
    fn target(&self) -> Option<String> {
        match self {
            Self::Ban { name, .. }
            | Self::Kick { name }
            | Self::Recall { name }
            | Self::Unban { name }
            | Self::Create { name, .. } => Some(name.clone()),
            Self::Message { name, .. } => name.clone(),
            Self::Switch { id, .. } | Self::Restore { id, .. } => Some(id.to_string()),
            Self::Unload { current } | Self::Delete { current } => Some(current.name.clone()),
            _ => None,
        }
    }
    fn validate(&self) -> Result<()> {
        fn clean(s: &str, n: usize) -> bool {
            s.encode_utf16().count() <= n && !s.chars().any(char::is_control)
        }
        if let Some(target) = self.target() {
            ensure!(
                clean(&target, 48) && !target.trim().is_empty(),
                "Zielangabe ungültig"
            )
        }
        if let Some(current) = self.current() {
            ensure!(clean(&current.name, 48), "Ungültige Weltbestätigung")
        }
        match self {
            Self::Motd { text } => ensure!(clean(text, 240), "Ungültige Begrüßung"),
            Self::Message { text, .. } => ensure!(
                clean(text, 240) && !text.trim().is_empty(),
                "Ungültige Nachricht"
            ),
            Self::Ban { hours, reason, .. } => ensure!(
                (1..=87600).contains(hours) && clean(reason, 200),
                "Ungültige Sperre"
            ),
            Self::Chart { x, z, step } => ensure!(
                x.unsigned_abs() <= 10000000
                    && z.unsigned_abs() <= 10000000
                    && matches!(step, None | Some(8 | 16 | 32 | 64 | 128 | 256)),
                "Ungültiger Wetterkartenausschnitt"
            ),
            _ => {}
        }
        Ok(())
    }
}

type Reply = std::result::Result<Json<Value>, (StatusCode, Json<Value>)>;
fn error(status: StatusCode, text: impl ToString) -> (StatusCode, Json<Value>) {
    (status, Json(json!({"error":text.to_string()})))
}
async fn status(State(s): State<jobs::Service>) -> Reply {
    query(State(s), Json(Op::Status {})).await
}
async fn query(State(s): State<jobs::Service>, Json(op): Json<Op>) -> Reply {
    if !op.query() {
        return Err(error(StatusCode::BAD_REQUEST, "Auftrag erforderlich"));
    }
    op.validate()
        .map_err(|e| error(StatusCode::BAD_REQUEST, e))?;
    let permit = s
        .capacity
        .clone()
        .try_acquire_owned()
        .map_err(|_| error(StatusCode::SERVICE_UNAVAILABLE, "Verwaltung ausgelastet"))?;
    let task = tokio::task::spawn_blocking(move || {
        let _permit = permit;
        s.host.query(&op)
    });
    let outcome = tokio::time::timeout(Duration::from_secs(8), task)
        .await
        .map_err(|_| error(StatusCode::GATEWAY_TIMEOUT, "Zeitüberschreitung"))?
        .map_err(|_| error(StatusCode::INTERNAL_SERVER_ERROR, "Abfrage unterbrochen"))?;
    outcome
        .map(Json)
        .map_err(|e| error(StatusCode::SERVICE_UNAVAILABLE, e))
}

pub async fn serve(root: PathBuf) -> Result<()> {
    let listener = linux::activated()?;
    let service = jobs::Service::new(linux::Host::new(root)?)?;
    let router = Router::new()
        .route("/v1/status", get(status))
        .route("/v1/query", post(query))
        .route("/v1/jobs", get(jobs::list).post(jobs::submit))
        .route("/v1/jobs/{id}", get(jobs::one))
        .layer(DefaultBodyLimit::max(8192))
        .with_state(service);
    axum::serve(listener, router).await?;
    Ok(())
}
