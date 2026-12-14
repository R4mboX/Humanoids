//! The HTTP adapter runs account work on a bounded blocking pool. Argon2 runs
//! without a database lock. The transaction rechecks the affected rows.
pub mod offline;
pub mod password;
mod settings;
use crate::{
    protocol::WIRE,
    simulation::Identity,
    storage::{Store, now_ms},
};
use anyhow::{Result, anyhow, bail};
use password::{digest, opaque, valid_len};
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    path::PathBuf,
    sync::{Arc, Mutex, MutexGuard},
};
use tokio::sync::{Semaphore, broadcast};
use unicode_normalization::UnicodeNormalization;
use uuid::Uuid;

const PERMIT_MS: i64 = 600_000;
pub const NOTICE: &str = "Gib zuerst das Zugangspasswort des Servers ein. Melde dich danach mit deinem Spielkonto an. Mit demselben Konto spielst du im Browser und auf dem PC weiter.";

type Limits = HashMap<(String, &'static str), (i64, u16)>;

#[derive(Clone)]
pub struct Auth {
    pub data: Arc<Mutex<Store>>,
    pub access_file: PathBuf,
    pub tasks: Arc<Semaphore>,
    pub revoked: broadcast::Sender<String>,
    counts: Arc<Mutex<Limits>>,
}

#[derive(Deserialize)]
pub struct Request {
    pub protocol: u16,
    #[serde(default)]
    pub version: Option<String>,
    #[serde(default)]
    pub password: Option<String>,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub old: Option<String>,
    #[serde(default)]
    pub code: String,
    #[serde(default)]
    pub settings: Value,
}

pub struct Visitor {
    pub ip: String,
    pub native: bool,
    pub session: String,
    pub permit: String,
}

impl Visitor {
    pub fn key(&self, token: &str) -> String {
        let platform = if self.native { "desktop" } else { "browser" };
        digest(&format!("{platform}:{token}"))
    }
}

pub struct Reply {
    pub info: Value,
    pub session: Option<String>,
    pub permit: Option<String>,
}

impl Reply {
    fn new(info: Value) -> Self {
        Self {
            info,
            session: None,
            permit: None,
        }
    }
}

#[derive(Debug)]
pub struct Denied(pub u16, pub &'static str, pub i64);
impl std::fmt::Display for Denied {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.1)
    }
}
impl std::error::Error for Denied {}

pub fn lookup(db: &Connection, sid: &str) -> Result<Option<Identity>> {
    let now = now_ms();
    Ok(db
        .query_row(
            "SELECT u.id,u.name FROM users u JOIN sessions s ON s.player=u.id
        WHERE s.token=?1 AND (s.expires=0 OR s.expires>?2) AND NOT EXISTS
        (SELECT 1 FROM bans b WHERE b.player=u.id AND b.until>?2)",
            params![sid, now],
            |r| {
                Ok(Identity {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    offset: 0,
                    state: None,
                })
            },
        )
        .optional()?)
}

fn blocked(db: &Connection, ip: &str, now: i64) -> Result<i64> {
    let (fails, until): (i64, i64) = db
        .query_row("SELECT fails,until FROM attempts WHERE ip=?", [ip], |r| {
            Ok((r.get(0)?, r.get(1)?))
        })
        .optional()?
        .unwrap_or((0, 0));
    if until > now {
        bail!(Denied(429, "Zugang vorübergehend gesperrt.", until - now))
    }
    if until != 0 {
        db.execute("DELETE FROM attempts WHERE ip=?", [ip])?;
        return Ok(0);
    }
    Ok(fails)
}

// Record only successful changes, in the same transaction as the account.
fn player_event(db: &Connection, name: &str, action: &'static str) -> Result<()> {
    db.execute(
        "INSERT INTO audit(ts,src,action,target,result) VALUES(?,'player',?,?,'done')",
        params![now_ms(), action, name],
    )?;
    db.execute(
        "DELETE FROM audit WHERE src='player' AND rowid <=
         (SELECT rowid FROM audit WHERE src='player' ORDER BY rowid DESC LIMIT 1 OFFSET 500)",
        [],
    )?;
    Ok(())
}

pub fn expire(db: &Connection) -> Result<()> {
    let now = now_ms();
    db.execute(
        "DELETE FROM sessions WHERE expires!=0 AND expires<=?",
        [now],
    )?;
    db.execute("DELETE FROM permits WHERE expires<=?", [now])?;
    db.execute("DELETE FROM resets WHERE expires<=?", [now])?;
    db.execute("DELETE FROM attempts WHERE until>0 AND until<=?", [now])?;
    Ok(())
}

fn profile(db: &Connection, who: &Identity) -> Result<Value> {
    let motd: String = db
        .query_row("SELECT v FROM meta WHERE k='motd'", [], |r| r.get(0))
        .optional()?
        .unwrap_or_default();
    let data: Option<String> = db
        .query_row("SELECT data FROM profiles WHERE player=?", [&who.id], |r| {
            r.get(0)
        })
        .optional()?;
    let settings: Option<Value> = data.map(|s| serde_json::from_str(&s)).transpose()?;
    Ok(
        json!({"access":true,"id":who.id,"name":who.name,"motd":motd,"settings":settings,"notice":NOTICE}),
    )
}

fn allowed(db: &Connection, visitor: &Visitor, access: &str) -> Result<bool> {
    let token = visitor.key(&visitor.permit);
    Ok(db
        .prepare("SELECT 1 FROM permits WHERE token=? AND ip=? AND ver=? AND expires>?")?
        .exists(params![token, visitor.ip, digest(access), now_ms()])?)
}

impl Auth {
    pub fn new(store: Store, access_file: PathBuf) -> Self {
        Self {
            data: Arc::new(Mutex::new(store)),
            access_file,
            tasks: Arc::new(Semaphore::new(6)),
            revoked: broadcast::channel(128).0,
            counts: Default::default(),
        }
    }

    pub fn store(&self) -> Result<MutexGuard<'_, Store>> {
        self.data
            .lock()
            .map_err(|_| anyhow!("Speicher nicht verfügbar"))
    }

    pub fn limit(&self, ip: &str, kind: &'static str, max: u16) -> Result<()> {
        let now = now_ms();
        let mut counts = self
            .counts
            .lock()
            .map_err(|_| anyhow!("Anfragelimit nicht verfügbar"))?;
        counts.retain(|_, (until, _)| *until > now);
        let (until, n) = counts
            .entry((ip.to_owned(), kind))
            .or_insert((now + 60_000, 0));
        if *n >= max {
            bail!(Denied(429, "Zu viele Anfragen. Kurz warten.", *until - now))
        }
        *n += 1;
        Ok(())
    }

    fn access(&self) -> Result<String> {
        fs::read_to_string(&self.access_file)
            .ok()
            .map(|s| s.trim().to_owned())
            .filter(|s| s.starts_with("$argon2id$"))
            .ok_or_else(|| Denied(503, "Zugang momentan nicht eingerichtet.", 0).into())
    }

    pub fn execute(&self, visitor: Visitor, op: &str, data: Request) -> Result<Reply> {
        if data.protocol != WIRE.protocol
            || data
                .version
                .as_deref()
                .is_some_and(|v| !WIRE.accepts_version(v))
        {
            bail!(Denied(
                409,
                "Bitte Spiel aktualisieren oder im Browser neu laden.",
                0
            ))
        }
        self.limit(&visitor.ip, "api", 100)?;
        let sid = visitor.key(&visitor.session);
        let current = lookup(&self.store()?.server, &sid)?;
        match op {
            "status" => {
                let store = self.store()?;
                if let Some(user) = current {
                    let mut out = Reply::new(profile(&store.server, &user)?);
                    if !visitor.native {
                        out.session = Some(visitor.session);
                    }
                    return Ok(out);
                }
                blocked(&store.server, &visitor.ip, now_ms())?;
                let open = allowed(&store.server, &visitor, &self.access()?)?;
                return Ok(Reply::new(json!({"access":open,"notice":NOTICE})));
            }
            "settings" => {
                let store = self.store()?;
                let user =
                    lookup(&store.server, &sid)?.ok_or(Denied(401, "Bitte erneut anmelden.", 0))?;
                if !settings::valid(&data.settings) {
                    bail!(Denied(
                        400,
                        "Ungültige Einstellungen oder doppelte Belegung.",
                        0
                    ))
                }
                store.server.execute(
                    "INSERT INTO profiles(player,data) VALUES(?,?) ON CONFLICT(player) DO UPDATE SET data=excluded.data",
                    params![user.id, data.settings.to_string()],
                )?;
                return Ok(Reply::new(json!({"settings":data.settings})));
            }
            "logout" => {
                let mut store = self.store()?;
                let tx = store.server.transaction()?;
                if let Some(user) = lookup(&tx, &sid)? {
                    tx.execute("DELETE FROM sessions WHERE token=?", [&sid])?;
                    player_event(&tx, &user.name, "Abgemeldet")?;
                }
                tx.execute(
                    "DELETE FROM permits WHERE token=?",
                    [visitor.key(&visitor.permit)],
                )?;
                tx.commit()?;
                let _ = self.revoked.send(sid);
                return Ok(Reply {
                    info: json!({"access":false}),
                    session: Some(String::new()),
                    permit: Some(String::new()),
                });
            }
            "entry" | "register" | "login" | "password" | "reset" => {}
            _ => bail!(Denied(404, "Unbekannte API-Anfrage.", 0)),
        }
        let pw = data
            .password
            .as_deref()
            .filter(|s| valid_len(s, 0))
            .ok_or(Denied(400, "Ungültige Eingabe.", 0))?;
        if op == "entry" {
            return self.entry(visitor, pw);
        }
        self.limit(&visitor.ip, "account", 18)?;
        if op != "login" && !valid_len(pw, 4) {
            bail!(Denied(
                400,
                "Mindestens 4 Zeichen für das Passwort wählen.",
                0
            ))
        }
        if op == "password" {
            let old = data
                .old
                .as_deref()
                .filter(|s| valid_len(s, 0))
                .ok_or(Denied(400, "Ungültige Eingabe.", 0))?;
            return self.change(
                &sid,
                current.ok_or(Denied(401, "Bitte neu anmelden.", 0))?,
                old,
                pw,
            );
        }
        self.sign_in(
            &visitor,
            op,
            data.name.trim().nfkc().collect(),
            pw,
            &data.code,
        )
    }

    fn entry(&self, visitor: Visitor, password: &str) -> Result<Reply> {
        let access = self.access()?;
        blocked(&self.store()?.server, &visitor.ip, now_ms())?;
        let verified = password::verify(&access, password);
        let mut store = self.store()?;
        let now = now_ms();
        let fails = blocked(&store.server, &visitor.ip, now)? + 1;
        if !verified {
            let until = if fails >= 3 { now + 3_600_000 } else { 0 };
            store.server.execute(
                "INSERT OR REPLACE INTO attempts VALUES(?,?,?,?)",
                params![visitor.ip, fails, until, now],
            )?;
            blocked(&store.server, &visitor.ip, now)?;
            let msg = if fails == 2 {
                "Falsches Zugangspasswort. Noch 1 Versuch."
            } else {
                "Falsches Zugangspasswort. Noch 2 Versuche."
            };
            bail!(Denied(403, msg, 0))
        }
        if access != self.access()? {
            bail!(Denied(401, "Zugang wurde geändert.", 0))
        }
        let token = opaque::<32>()?;
        let tx = store.server.transaction()?;
        tx.execute("DELETE FROM attempts WHERE ip=?", [&visitor.ip])?;
        tx.execute(
            "INSERT INTO permits VALUES(?,?,?,?)",
            params![
                visitor.key(&token),
                visitor.ip,
                digest(&access),
                now + PERMIT_MS
            ],
        )?;
        tx.commit()?;
        Ok(Reply {
            info: json!({"access":true}),
            permit: Some(token),
            session: None,
        })
    }

    fn change(&self, sid: &str, who: Identity, old: &str, new: &str) -> Result<Reply> {
        let prev: String = self.store()?.server.query_row(
            "SELECT hash FROM users WHERE id=?",
            [&who.id],
            |r| r.get(0),
        )?;
        if !password::verify(&prev, old) {
            bail!(Denied(400, "Bisheriges Passwort stimmt nicht.", 0))
        }
        let fresh = password::hash(new)?;
        let mut store = self.store()?;
        let tx = store.server.transaction()?;
        if lookup(&tx, sid)?.is_none()
            || tx.execute(
                "UPDATE users SET hash=? WHERE id=? AND hash=?",
                params![fresh, who.id, prev],
            )? != 1
        {
            bail!(Denied(401, "Bitte neu anmelden.", 0));
        }
        tx.execute("DELETE FROM resets WHERE player=?", [&who.id])?;
        player_event(&tx, &who.name, "Kennwort geändert")?;
        let info = profile(&tx, &who)?;
        tx.commit()?;
        Ok(Reply::new(info))
    }

    fn sign_in(&self, v: &Visitor, op: &str, name: String, pw: &str, code: &str) -> Result<Reply> {
        let access = self.access()?;
        let existing: Option<String> = {
            let store = self.store()?;
            blocked(&store.server, &v.ip, now_ms())?;
            if !allowed(&store.server, v, &access)? {
                bail!(Denied(401, "Zugangspasswort erneut eingeben.", 0))
            }
            if !(3..=24).contains(&name.len())
                || !name
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_'))
            {
                bail!(Denied(
                    400,
                    "3–24 Zeichen aus A–Z, 0–9, _ oder - verwenden.",
                    0
                ))
            }
            store
                .server
                .query_row("SELECT hash FROM users WHERE name=?", [&name], |r| r.get(0))
                .optional()?
        };
        let invalid = || Denied(403, "Anmeldedaten stimmen nicht.", 0);
        let fresh = if op == "login" {
            if !password::verify(existing.as_deref().unwrap_or(&access), pw) || existing.is_none() {
                bail!(invalid())
            }
            None
        } else {
            Some(password::hash(pw)?)
        };
        let token = opaque::<32>()?;
        let mut store = self.store()?;
        let tx = store.server.transaction()?;
        let now = now_ms();
        blocked(&tx, &v.ip, now)?;
        if !allowed(&tx, v, &self.access()?)? {
            bail!(Denied(401, "Zugang abgelaufen.", 0))
        }
        if op == "register"
            && tx.execute(
                "INSERT OR IGNORE INTO users VALUES(?,?,?,?)",
                params![Uuid::new_v4().to_string(), name, fresh, now],
            )? == 0
        {
            bail!(Denied(400, "Dieser Name ist bereits vergeben.", 0))
        }
        let (who, expected): (Identity, String) = tx
            .query_row(
                "SELECT id,name,hash FROM users WHERE name=?",
                [&name],
                |r| {
                    Ok((
                        Identity {
                            id: r.get(0)?,
                            name: r.get(1)?,
                            offset: 0,
                            state: None,
                        },
                        r.get(2)?,
                    ))
                },
            )
            .optional()?
            .ok_or_else(invalid)?;
        if op == "login" && existing.as_ref() != Some(&expected) {
            bail!(invalid())
        }
        if op == "reset" {
            if tx.execute(
                "DELETE FROM resets WHERE player=? AND token=? AND expires>?",
                params![who.id, digest(code), now],
            )? != 1
            {
                bail!(Denied(400, "Rücksetzcode ungültig.", 0))
            }
            tx.execute("UPDATE users SET hash=? WHERE id=?", params![fresh, who.id])?;
        }
        if tx
            .prepare("SELECT 1 FROM bans WHERE player=? AND until>?")?
            .exists(params![who.id, now])?
        {
            bail!(Denied(403, "Dein Konto ist momentan gesperrt.", 0))
        }
        let previous: Option<String> = tx
            .query_row(
                "SELECT token FROM sessions WHERE player=?",
                [&who.id],
                |r| r.get(0),
            )
            .optional()?;
        if previous.is_some() {
            player_event(&tx, &who.name, "Vorige Sitzung abgemeldet")?;
        }
        match op {
            "register" => player_event(&tx, &who.name, "Konto erstellt")?,
            "reset" => player_event(&tx, &who.name, "Kennwort zurückgesetzt")?,
            _ => {}
        }
        player_event(&tx, &who.name, "Angemeldet")?;
        tx.execute("DELETE FROM permits WHERE token=?", [v.key(&v.permit)])?;
        tx.execute(
            "INSERT OR REPLACE INTO sessions VALUES(?,?,0)",
            params![v.key(&token), who.id],
        )?;
        let info = profile(&tx, &who)?;
        tx.commit()?;
        if let Some(previous) = previous {
            let _ = self.revoked.send(previous);
        }
        Ok(Reply {
            info,
            session: Some(token),
            permit: Some(String::new()),
        })
    }
}
