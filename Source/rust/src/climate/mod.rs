//! Civil days, displayed hour and weather progression are three independent clocks.
mod field;
use crate::{
    generator::Generator,
    storage::{Map, Store, WorldDb, now_ms},
};
use anyhow::{Result, ensure};
use chrono::{DateTime, NaiveDate, TimeZone, Timelike};
use chrono_tz::Europe::Berlin;
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use tokio::sync::watch;

pub const MODES: [&str; 11] = [
    "Automatisch",
    "Klar",
    "Leicht bewölkt",
    "Bedeckt",
    "Nieselregen",
    "Regen",
    "Gewitter",
    "Schneefall",
    "Nebel",
    "Sturm",
    "Schneesturm",
];
const LENGTH: [f64; 4] = [12., 15., 12., 9.];
const DAY: i64 = 86400000;

#[derive(Clone, Copy, Serialize)]
pub struct Calendar {
    pub server_day: i64,
    pub season: usize,
    pub prev: usize,
    pub blend: f64,
    pub hour: f64,
    pub sun: f64,
    pub day: f64,
    pub next: i64,
    pub time: [u32; 3],
}

fn berlin(ms: i64) -> chrono::DateTime<chrono_tz::Tz> {
    DateTime::from_timestamp_millis(ms)
        .expect("Gültiger Kalenderzeitpunkt")
        .with_timezone(&Berlin)
}

fn midnight(date: NaiveDate) -> i64 {
    Berlin
        .from_local_datetime(&date.and_hms_opt(0, 0, 0).unwrap())
        .earliest()
        .unwrap()
        .timestamp_millis()
}

fn days(anchor: i64, now: i64) -> i64 {
    (berlin(now).date_naive() - berlin(anchor).date_naive())
        .num_days()
        .max(0)
}

fn clamp(n: f64) -> f64 {
    n.clamp(0., 1.)
}
fn mix(a: f64, b: f64, t: f64) -> f64 {
    a + (b - a) * t
}

pub fn calendar(anchor: i64, now: i64, offset: i32, shift: usize) -> Calendar {
    let local = berlin(now);
    let date = local.date_naive();
    let elapsed = days(anchor, now);
    let season = (elapsed as usize + shift) % 4;
    let prev = (season + 3) % 4;
    let minute =
        (local.hour() as i32 * 60 + local.minute() as i32 + offset).rem_euclid(1440) as u32;
    let time = [minute / 60, minute % 60, local.second()];
    let hour = f64::from(minute) / 60. + f64::from(local.second()) / 3600.;
    let phase = clamp((now - midnight(date)) as f64 / 1200000.);
    let blend = if elapsed == 0 {
        1.
    } else {
        phase * phase * (3. - 2. * phase)
    };
    let length = mix(LENGTH[prev], LENGTH[season], blend);
    let sun = (std::f64::consts::PI * (hour - 12. + length / 2.) / length).sin();
    Calendar {
        time,
        server_day: elapsed + 1,
        season,
        prev,
        blend,
        hour,
        sun,
        day: clamp(0.17 + 1.6 * sun),
        next: midnight(date.succ_opt().unwrap()) - now,
    }
}

#[derive(Clone, Deserialize, Serialize)]
struct Period {
    from: i64,
    until: i64,
    mode: usize,
}

#[derive(Clone, Deserialize, Serialize)]
pub struct Control {
    pub offset: i32,
    pub mode: usize,
    pub speed: i64,
    at: i64,
    epoch: i64,
    since: i64,
    history: Vec<Period>,
}

impl Default for Control {
    fn default() -> Self {
        Self {
            offset: 0,
            mode: 0,
            speed: 1,
            at: 0,
            epoch: 0,
            since: 0,
            history: Vec::new(),
        }
    }
}

impl Control {
    pub fn read(db: &Connection) -> Result<Self> {
        let row: Option<String> = db
            .query_row("SELECT v FROM meta WHERE k='climate'", [], |r| r.get(0))
            .optional()?;
        let ctrl: Self = if let Some(row) = row {
            serde_json::from_str(&row)?
        } else {
            Self::default()
        };
        ctrl.validate()?;
        Ok(ctrl)
    }
    fn validate(&self) -> Result<()> {
        ensure!(self.offset.unsigned_abs() <= 1439, "Zeitversatz ungültig");
        ensure!(
            matches!(self.speed, 0 | 1 | 5 | 20 | 60)
                && self.mode < MODES.len()
                && self.history.len() <= 16
                && self.history.iter().all(|p| p.mode < MODES.len()),
            "Wettermodus oder Tempo ungültig"
        );
        Ok(())
    }
    pub fn weather_time(&self, now: i64) -> i64 {
        self.epoch
            .saturating_add(now.saturating_sub(self.at).saturating_mul(self.speed))
    }
    pub fn change(&mut self, mode: usize, speed: i64, now: i64) -> Result<()> {
        ensure!(
            mode < MODES.len() && matches!(speed, 0 | 1 | 5 | 20 | 60),
            "Wettermodus oder Tempo ungültig"
        );
        let epoch = self.weather_time(now);
        if self.mode != mode {
            self.history.insert(
                0,
                Period {
                    from: self.since,
                    until: epoch,
                    mode: self.mode,
                },
            );
            self.history
                .retain(|p| p.from < p.until && p.until > epoch - 1800000);
            self.history.truncate(16);
            self.since = epoch;
        }
        self.at = now;
        self.epoch = epoch;
        self.mode = mode;
        self.speed = speed;
        Ok(())
    }
}

impl Store {
    pub fn change_weather(
        &self,
        settings: Option<(usize, i64)>,
        offset: Option<i32>,
    ) -> Result<Control> {
        let mut next = self.climate.borrow().clone();
        if let Some((mode, speed)) = settings {
            next.change(mode, speed, now_ms())?;
        }
        if let Some(value) = offset {
            next.offset = value;
        }
        next.validate()?;
        self.server.execute(
            "INSERT OR REPLACE INTO meta VALUES('climate',?)",
            [serde_json::to_string(&next)?],
        )?;
        self.climate.send_replace(next.clone());
        Ok(next)
    }
}

impl WorldDb {
    pub fn start_calendar(&mut self) -> Result<()> {
        if self.info.calendar_ms.is_none() || self.info.season_shift.is_none() {
            let now = now_ms();
            let anchor = *self.info.calendar_ms.get_or_insert(now);
            let old_days = ((now - anchor) / DAY).max(0);
            self.info.season_shift = Some((old_days - days(anchor, now)).rem_euclid(4) as usize);
            self.db.execute(
                "UPDATE info SET data=? WHERE row=1",
                [serde_json::to_string(&self.info)?],
            )?;
        }
        Ok(())
    }
}

pub struct Sky {
    pub map: Map,
    generator: Generator,
    pub controls: watch::Receiver<Control>,
}

impl Sky {
    pub fn new(map: &Map, controls: watch::Receiver<Control>) -> Result<Self> {
        Ok(Self {
            map: map.clone(),
            generator: Generator::from_map(map)?,
            controls,
        })
    }
    pub fn clock(&self, now: i64, c: &Control) -> Calendar {
        calendar(
            self.map.calendar_ms.unwrap_or(now),
            now,
            c.offset,
            self.map.season_shift.unwrap_or(0),
        )
    }
}
