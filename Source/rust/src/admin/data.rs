//! Storage commands have the same semantics in the running process and
//! with exclusive offline ownership.
use super::*;
use humanoids::{
    climate::Sky,
    generator::{Generator, Site},
    storage::{GENERATOR, Map, backup::Kind},
};
use rusqlite::OptionalExtension;
use std::sync::Mutex;

fn site(g: Generator, [x, z]: [i32; 2]) -> Result<Site> {
    ensure!(
        x.unsigned_abs() < 100000 && z.unsigned_abs() < 100000,
        "Startort außerhalb des Bereichs"
    );
    g.site(x, z)
        .context("Kein sicherer Startort mit Holz, Nahrung und Wasser")
}

// Panning and changing the map scale do not change the terrain parameters.
// Only cache suggestions. A selected point is always validated individually.
fn suggestions(g: Generator) -> Vec<Site> {
    static LAST: Mutex<Option<(Generator, Vec<Site>)>> = Mutex::new(None);
    if let Some((previous, sites)) = LAST.lock().unwrap().as_ref()
        && *previous == g
    {
        return sites.clone();
    }
    let sites = g.sites(4);
    *LAST.lock().unwrap() = Some((g, sites.clone()));
    sites
}

pub(super) fn preview(op: &Op) -> Result<Value> {
    let &Op::Preview {
        seed,
        scale,
        sea,
        x,
        z,
        step,
        site: point,
        center,
        nearby,
    } = op
    else {
        bail!("Vorschau fehlt")
    };
    ensure!(
        matches!(step, 1 | 2 | 4 | 8 | 16 | 32)
            && x.unsigned_abs() <= 100000
            && z.unsigned_abs() <= 100000,
        "Ungültiger Kartenausschnitt"
    );
    let g = Generator::new(seed, scale, sea)?;
    let mut sites = suggestions(g);
    if nearby {
        sites.sort_by_key(|s| s.distance_squared());
    }
    let selected = match point {
        Some(p) => site(g, p).ok(),
        None => sites.first().cloned(),
    };
    let (x, z) = match &selected {
        Some(s) if center => (s.spawn[0].floor() as i32, s.spawn[2].floor() as i32),
        _ => (x, z),
    };
    let mut pixels = Vec::with_capacity(129 * 129);
    for j in -64..=64 {
        for i in -64..=64 {
            pixels.push(g.preview_pixel(x + i * i32::from(step), z + j * i32::from(step), step));
        }
    }
    Ok(
        json!({"generator":GENERATOR,"nearby":nearby,"seed":seed,"scale":scale,"sea":sea,"step":step,"x":x,"z":z,"sites":sites,"selected":selected,"pixels":pixels}),
    )
}

pub(super) fn verify(store: &Store, current: &Current) -> Result<()> {
    let map = store.active_world()?;
    ensure!(
        store.active_id()? == current.id.map(|v| v.to_string())
            && map
                .as_ref()
                .map(|m| m.info.name.as_str())
                .unwrap_or_default()
                == current.name
            && map.is_some() == current.id.is_some(),
        "Aktive Welt stimmt nicht mit der Bestätigung überein"
    );
    Ok(())
}

pub(super) fn change(store: &mut Store, op: &Op) -> Result<Value> {
    let current = op.current().context("Weltbestätigung fehlt")?;
    verify(store, current)?;
    let before = || store.backup_as(Kind::Pre);
    match op {
        Op::Create {
            generator,
            name,
            seed,
            scale,
            sea,
            site: p,
            ..
        } => {
            ensure!(
                *generator == GENERATOR,
                "Die Generatorversion hat sich geändert. Bitte Vorschau neu laden."
            );
            let spawn = site(Generator::new(*seed, *scale, *sea)?, *p)?.spawn;
            let map = Map::new(name, *seed, *scale, *sea, spawn)?;
            before()?;
            store.create_world(map)?;
        }
        Op::Switch { id, .. } => {
            ensure!(Some(*id) != current.id, "Welt ist bereits aktiv");
            before()?;
            store.activate(Some(&id.to_string()))?;
        }
        Op::Unload { .. } => {
            current.id.context("Keine aktive Welt")?;
            before()?;
            store.activate(None)?;
        }
        Op::Delete { .. } => {
            let id = current.id.context("Keine aktive Welt")?.to_string();
            before()?;
            store.request(false)?;
            store.activate(None)?;
            if let Err(e) = store.remove_inactive(&id) {
                store.activate(Some(&id))?;
                return Err(e);
            }
            // No fallible work after actually removing the file.
            return Ok(json!({"world":null}));
        }
        Op::Restore { id, .. } => {
            store.restore_run(*id)?;
        }
        _ => bail!("Weltbefehl fehlt"),
    }
    Ok(json!({"world":store.active_id()?}))
}

pub(super) fn invoke(store: &mut Store, op: &Op) -> Result<Value> {
    match op {
        Op::Status {} => {
            let motd: String = store
                .server
                .query_row("SELECT v FROM meta WHERE k='motd'", [], |r| r.get(0))
                .optional()?
                .unwrap_or_default();
            let bans=store.server.prepare("SELECT name,until,reason FROM users JOIN bans ON player=id WHERE until>? ORDER BY until LIMIT 500")?
                .query_map([now_ms()],|r|Ok(json!({"name":r.get::<_,String>(0)?,"until":r.get::<_,i64>(1)?,"reason":r.get::<_,Option<String>>(2)?})))?
                .collect::<rusqlite::Result<Vec<Value>>>()?;
            Ok(
                json!({"version":VERSION,"online":false,"requested":store.requested()?,"map":store.active_world()?.map(|d|d.info),
                "modes":humanoids::climate::MODES,"motd":motd,"bans":bans,"climate":*store.climate.borrow(),"next_auto":store.next_auto()?,"players":[]}),
            )
        }
        Op::PlayerEvents {} => {
            let mut query = store.server.prepare(
                "SELECT ts, target, action FROM audit WHERE src='player' ORDER BY ts DESC, rowid DESC LIMIT 500"
            )?;
            let events = query
                .query_map([], |row| {
                    Ok(
                        json!({"created":row.get::<_,i64>(0)?, "player":row.get::<_,String>(1)?,
                          "action":row.get::<_,String>(2)?}),
                    )
                })?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            Ok(json!({"events":events}))
        }
        Op::Backups {} => Ok(json!({"backups":store.backups()?})),
        Op::Worlds {} => Ok(json!({"worlds":store.worlds()?})),
        Op::Chart { x, z, step } => {
            let map = store.active_world()?.context("Keine aktive Welt")?.info;
            let sky = Sky::new(&map, store.climate.subscribe())?;
            Ok(sky.chart_at_scale(f64::from(*x), f64::from(*z), now_ms(), step.unwrap_or(64)))
        }
        Op::Motd { text } => {
            store
                .server
                .execute("INSERT OR REPLACE INTO meta VALUES('motd',?)", [text])?;
            Ok(json!({}))
        }
        Op::Ban {
            name,
            hours,
            reason,
        } => {
            humanoids::auth::offline::maintain(
                store,
                "ban",
                name,
                &[hours.to_string(), reason.clone()],
            )?;
            Ok(json!({}))
        }
        Op::Unban { name } => {
            humanoids::auth::offline::maintain(store, "unban", name, &[])?;
            Ok(json!({}))
        }
        Op::Offset { minutes } => Ok(json!(store.change_weather(None, Some(*minutes))?)),
        Op::Climate { mode, speed } => {
            Ok(json!(store.change_weather(Some((*mode, *speed)), None)?))
        }
        _ => bail!("Dieser Befehl benötigt einen laufenden Spielserver"),
    }
}
