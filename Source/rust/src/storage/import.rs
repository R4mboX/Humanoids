//! One-way copy of the account columns from a standalone legacy snapshot.
use super::{Store, now_ms, readonly};
use anyhow::{Result, ensure};
use argon2::{Params, PasswordHash};
use rusqlite::{Connection, Row, params};
use serde_json::Value;
use std::path::Path;
use uuid::Uuid;

const PROJECTION: &str = "SELECT u.id,u.name,u.hash,u.created,p.data,b.until,b.reason
    FROM users u LEFT JOIN profiles p ON p.player=u.id
    LEFT JOIN bans b ON b.player=u.id AND b.until>?1";

#[derive(PartialEq)]
struct Account {
    id: String,
    name: String,
    hash: String,
    created: i64,
    profile: Option<String>,
    until: Option<i64>,
    reason: Option<String>,
}

impl Account {
    fn read(row: &Row<'_>) -> rusqlite::Result<Self> {
        Ok(Self {
            id: row.get(0)?,
            name: row.get(1)?,
            hash: row.get(2)?,
            created: row.get(3)?,
            profile: row.get(4)?,
            until: row.get(5)?,
            reason: row.get(6)?,
        })
    }

    fn validate(&self) -> Result<()> {
        ensure!(
            Uuid::parse_str(&self.id)?.to_string() == self.id,
            "Ungültige Konto-ID"
        );
        ensure!(
            (3..=24).contains(&self.name.len())
                && self
                    .name
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_')),
            "Ungültiger Kontoname"
        );
        let valid = PasswordHash::new(&self.hash).is_ok_and(|hash| {
            hash.algorithm.as_str() == "argon2id"
                && hash.hash.is_some()
                && hash.salt.is_some()
                && Params::try_from(&hash).is_ok()
        });
        ensure!(valid, "Konto ohne gültigen Argon2id-Prüfwert");
        if let Some(data) = &self.profile {
            ensure!(
                serde_json::from_str::<Value>(data)?.is_object(),
                "Ungültige Einstellungen"
            );
        }
        Ok(())
    }

    fn copy(&self, dest: &Connection) -> Result<()> {
        dest.execute(
            "INSERT INTO users VALUES(?,?,?,?)",
            params![self.id, self.name, self.hash, self.created],
        )?;
        if let Some(profile) = &self.profile {
            dest.execute(
                "INSERT INTO profiles VALUES(?,?)",
                params![self.id, profile],
            )?;
        }
        if let Some(until) = self.until {
            dest.execute(
                "INSERT INTO bans VALUES(?,?,?)",
                params![self.id, until, self.reason],
            )?;
        }
        Ok(())
    }
}

impl Store {
    pub fn import_v3(&mut self, source: &Path) -> Result<(usize, usize)> {
        let db = readonly(source)?;
        let version: i32 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
        ensure!(version == 3, "Kontosicherung im Format 3 erforderlich");
        let now = now_ms();
        let mut select = db.prepare(&format!("{PROJECTION} ORDER BY u.id"))?;
        let tx = self.server.transaction()?;
        let mut lookup = tx.prepare(&format!(
            "{PROJECTION} WHERE u.id=?2 OR u.name=?3 COLLATE NOCASE"
        ))?;
        let (mut added, mut same) = (0, 0);
        for row in select.query_map([now], Account::read)? {
            let item = row?;
            item.validate()?;
            let mut rows = lookup.query(params![now, item.id, item.name])?;
            if let Some(found) = rows.next()? {
                ensure!(
                    Account::read(found)? == item && rows.next()?.is_none(),
                    "Kontokonflikt bei ID {}. Gesamter Import zurückgerollt.",
                    item.id
                );
                same += 1;
            } else {
                item.copy(&tx)?;
                added += 1;
            }
        }
        drop(lookup);
        tx.commit()?;
        Ok((added, same))
    }
}
