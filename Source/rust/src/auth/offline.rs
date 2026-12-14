use super::{
    PERMIT_MS,
    password::{self, digest, opaque},
};
use crate::storage::{Store, now_ms};
use anyhow::{Context, Result, bail, ensure};
use rusqlite::params;
use std::{io::Read, path::PathBuf};

pub fn access_file(store: &Store) -> PathBuf {
    std::env::var_os("PASS_FILE")
        .map(PathBuf::from)
        .unwrap_or_else(|| store.root.join("access.argon2"))
}

pub fn access(store: &Store) -> Result<()> {
    let mut input = String::new();
    std::io::stdin().take(2048).read_to_string(&mut input)?;
    let password = input
        .strip_suffix("\r\n")
        .or_else(|| input.strip_suffix('\n'))
        .unwrap_or(&input);
    password::set_access(&access_file(store), password)?;
    store.server.execute("DELETE FROM permits", [])?;
    Ok(())
}

pub fn maintain(store: &mut Store, action: &str, name: &str, args: &[String]) -> Result<()> {
    let tx = store.server.transaction()?;
    let (id, player): (String, String) = tx
        .query_row("SELECT id,name FROM users WHERE name=?", [name], |r| {
            Ok((r.get(0)?, r.get(1)?))
        })
        .context("Unbekanntes Konto")?;
    let mut issued = None;
    match (action, args) {
        ("reset", []) => {
            let code = opaque::<18>()?;
            tx.execute(
                "INSERT OR REPLACE INTO resets VALUES(?,?,?)",
                params![digest(&code), id, now_ms() + PERMIT_MS],
            )?;
            issued = Some(code);
        }
        ("ban", [duration, reason]) => {
            let hours: i64 = duration.parse()?;
            ensure!((1..=87600).contains(&hours), "Ungültige Sperrdauer");
            tx.execute(
                "INSERT OR REPLACE INTO bans VALUES(?,?,?)",
                params![id, now_ms() + hours * 3600000, reason],
            )?;
            super::player_event(&tx, &player, "Gesperrt")?;
        }
        ("unban", []) => {
            if tx.execute("DELETE FROM bans WHERE player=?", [&id])? > 0 {
                super::player_event(&tx, &player, "Entsperrt")?;
            }
        }
        ("logout", []) => {}
        _ => bail!("Ungültiger Kontobefehl"),
    }
    if matches!(action, "ban" | "logout")
        && tx.execute("DELETE FROM sessions WHERE player=?", [id])? > 0
    {
        super::player_event(&tx, &player, "Abmeldung erzwungen")?;
    }
    tx.commit()?;
    if let Some(code) = issued {
        println!("{code}");
    }
    Ok(())
}
