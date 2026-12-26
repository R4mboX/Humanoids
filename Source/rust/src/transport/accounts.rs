use super::Host;
use crate::{
    VERSION,
    auth::{Denied, Reply, Visitor},
    protocol::WIRE,
};
use axum::{
    Json,
    body::Bytes,
    extract::{Path, State},
    http::{HeaderMap, StatusCode, header},
    response::{IntoResponse, Response},
};
use serde_json::json;
use std::sync::atomic::Ordering::Relaxed;

// Cookies share a host across ports. Keep independent logins for local servers.
fn cookie_name(origin: &str) -> String {
    let port = origin
        .parse::<axum::http::Uri>()
        .ok()
        .and_then(|u| u.port_u16());
    match port {
        None | Some(443) => "__Host-sid".into(),
        Some(port) => format!("__Host-sid-{port}"),
    }
}

pub fn visitor(host: &Host, headers: &HeaderMap, websocket: bool) -> Result<Visitor, Denied> {
    let forbidden = Denied(403, "server.origin", 0);
    let get = |key: &str| {
        headers
            .get(key)
            .and_then(|v| v.to_str().ok())
            .unwrap_or_default()
    };
    let site = host.site(headers).ok_or(Denied(403, "server.origin", 0))?;
    let ip = if host.proxy {
        get("x-real-ip")
            .parse::<std::net::IpAddr>()
            .map_err(|_| Denied(403, "server.address", 0))?
            .to_canonical()
            .to_string()
    } else {
        "127.0.0.1".to_string()
    };
    let native = !headers.contains_key(header::ORIGIN);
    let session = if native {
        if !websocket && get("x-r4-client") != "desktop" {
            return Err(forbidden);
        }
        get("authorization")
            .strip_prefix("Bearer ")
            .unwrap_or_default()
    } else {
        if get("origin") != site || headers.contains_key(header::AUTHORIZATION) {
            return Err(forbidden);
        }
        let cookie = |key: &str| {
            get("cookie")
                .split(';')
                .find_map(|s| s.trim().strip_prefix(key))
                .unwrap_or_default()
        };
        cookie(&format!("{}=", cookie_name(site)))
    };
    Ok(Visitor {
        native,
        ip,
        session: session.into(),
    })
}

pub fn error(reason: &Denied) -> Response {
    let code = StatusCode::from_u16(reason.0).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
    (code, Json(json!({"error":crate::protocol::legacy(reason.1),"message_id":reason.1,"params":{"wait_ms":reason.2},"wait":reason.2}))).into_response()
}

fn reply(host: &Host, native: bool, mut answer: Reply) -> Response {
    if let Some(serde_json::Value::String(id)) = answer
        .info
        .as_object_mut()
        .and_then(|o| o.remove("removed_owner"))
    {
        host.stats.erased.lock().unwrap().push(id);
    }
    let mut headers = HeaderMap::new();
    headers.insert(
        header::CACHE_CONTROL,
        header::HeaderValue::from_static("no-store"),
    );
    if let Some(value) = answer.session {
        if native {
            answer.info["session"] = value.into();
        } else {
            let seconds = if value.is_empty() { 0 } else { 400 * 24 * 3600 };
            let name = cookie_name(&host.origin);
            let cookie = format!(
                "{name}={value}; Path=/; Max-Age={seconds}; HttpOnly; SameSite=Strict; Secure"
            );
            if let Ok(cookie) = header::HeaderValue::from_str(&cookie) {
                headers.append(header::SET_COOKIE, cookie);
            }
        }
    }
    answer.info["version"] = VERSION.into();
    answer.info["protocol"] = WIRE.protocol.into();
    answer.info["world"] = json!(host.stats.world);
    answer.info["world_name"] = json!(host.stats.world_name);
    (headers, Json(answer.info)).into_response()
}

pub async fn handle(
    State(host): State<Host>,
    Path(action): Path<String>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let visitor = match visitor(&host, &headers, false) {
        Ok(v) => v,
        Err(e) => return error(&e),
    };
    let native = visitor.native;
    if host.stats.maintenance.load(Relaxed) && action != "logout" {
        return (
            StatusCode::SERVICE_UNAVAILABLE,
            Json(json!({"error":crate::protocol::legacy("server.maintenance"),"message_id":"server.maintenance","params":{},"maintenance":true})),
        )
            .into_response();
    }
    let Ok(data) = serde_json::from_slice(&body) else {
        return error(&Denied(400, "server.incomplete", 0));
    };
    let auth = host.auth.clone();
    let Ok(permit) = auth.tasks.clone().try_acquire_owned() else {
        return error(&Denied(503, "server.overloaded", 0));
    };
    match tokio::task::spawn_blocking(move || {
        let _task = permit;
        auth.execute(visitor, &action, data)
    })
    .await
    {
        Ok(Ok(answer)) => reply(&host, native, answer),
        Ok(Err(e)) if e.is::<Denied>() => error(e.downcast_ref().unwrap()),
        _ => error(&Denied(503, "server.account", 0)),
    }
}
