use super::*;
use crate::{climate::Sky, storage::now_ms};

#[derive(Default)]
pub(super) struct Station {
    last: i64,
    next_day: i64,
    center: [i32; 2],
}

impl Game {
    pub fn sky(&mut self, sky: Option<Sky>) {
        self.atmosphere = sky;
    }

    pub(super) fn weather(&mut self) {
        let Some(sky) = &mut self.atmosphere else {
            return;
        };
        let now = now_ms();
        let changed = sky.controls.has_changed().unwrap_or(false);
        let control = sky.controls.borrow_and_update().clone();
        for player in self.players.values_mut().filter(|p| p.ready) {
            let station = &mut player.station;
            let [x, _, z] = player.body.p;
            let center = [x, z].map(|n| (n / 64. + 0.5).floor() as i32);
            let reset = changed
                || station.last == 0
                || now < station.last
                || now >= station.next_day
                || center[0].abs_diff(station.center[0]) > 1
                || center[1].abs_diff(station.center[1]) > 1;
            if !reset && now - station.last < 3000 && station.center == center {
                continue;
            }
            let region = sky.region(x, z, &control, now);
            station.last = now;
            station.next_day = now + region.clock.next;
            station.center = center;
            player
                .peer
                .send(json!({"t":"weather","world":sky.map.id,"reset":reset,"region":region}));
        }
    }
}
