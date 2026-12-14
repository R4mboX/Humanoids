use super::*;
use crate::generator::Column;
use serde_json::{Value, json};

type Cell = [f64; 11];
const SIZE: f64 = 64.;
const INTERVAL: i64 = 6000;

#[derive(Serialize)]
pub struct Region {
    pub paused: bool,
    pub now: i64,
    pub clock: Calendar,
    pub left: f64,
    pub top: f64,
    pub mode: usize,
    pub frames: [[Cell; 9]; 2],
    pub horizon: [f64; 8],
}

fn hash(x: i32, z: i32, seed: i32) -> f64 {
    let mut h = (x as u32).wrapping_mul(0x354619ab)
        ^ (z as u32).wrapping_mul(0x6a3bdabb)
        ^ (seed as u32).wrapping_mul(0x2d3f7219);
    h = (h ^ (h >> 16)).wrapping_mul(0x7feb352d);
    h = (h ^ (h >> 15)).wrapping_mul(0x846ca68b);
    f64::from(h ^ (h >> 16)) / 4294967296.
}

fn noise(x: f64, z: f64, period: f64, seed: i32) -> f64 {
    let (a, b) = (x / period, z / period);
    let (i, k) = (a.floor() as i32, b.floor() as i32);
    let fade = |n: f64| n * n * (3. - 2. * n);
    let row = |j| {
        mix(
            hash(i, j, seed),
            hash(i.wrapping_add(1), j, seed),
            fade(a - a.floor()),
        )
    };
    mix(row(k), row(k.wrapping_add(1)), fade(b - b.floor())) * 2. - 1.
}

fn field(seed: i32, x: f64, z: f64, elapsed: i64, sky: Calendar, mode: usize) -> Cell {
    let seasonal = |v: [f64; 4]| mix(v[sky.prev], v[sky.season], sky.blend);
    let t = elapsed as f64 / 1000.;
    let phi = f64::from(seed % 12);
    let (a, b) = (t / 3400. + phi, t / 3800. + phi);
    let (u, v) = (
        x - 0.124 * t - 165. * a.sin(),
        z - 0.047 * t - 296. * b.sin(),
    );
    let wave = |r, k| noise(u, v, r, seed.wrapping_add(k));
    let high = wave(2100., 1802);
    let low = wave(1020., 1803);
    let front = 0.45 * high + 0.55 * low + 0.54 * wave(542., 1804) + 0.14 * wave(189., 1805);
    let shower = wave(163., 1806);
    let cloud = clamp(0.5 + 0.91 * front + seasonal([0.08, -0.13, 0.205, 0.135]));
    let humidity = clamp(0.6 + 0.42 * front + 0.09 * shower);
    let precip = front + shower * 0.14 + seasonal([0.005, -0.13, 0.057, 0.12]);
    let rain = clamp((precip - 0.237) * 2.34);
    let charge = clamp((wave(228., 1810) + seasonal([-0.06, 0.58, -0.04, -0.49]) - 0.4) * 4.)
        * clamp((rain - 0.17) * 5.);
    let base = seasonal([9., 21., 8., -6.]) + high * 4. - 4. * low + wave(483., 1820) * 5.;
    let wind = clamp(
        0.195
            + 0.15 * high
            + 0.2 * low
            + 0.24 * rain
            + 0.34 * charge
            + seasonal([0.05, -0.015, 0.15, 0.06])
            + 0.47 * wave(201., 1821),
    );
    let angle = (0.047 + 0.078 * b.cos()).atan2(0.124 + 0.048 * a.cos())
        + 0.74 * low
        + 0.33 * wave(715., 1818);
    let fog =
        clamp((wave(386., 1819) + seasonal([0.19, -0.2, 0.34, 0.06]) - 0.45) * 3.) * (1. - rain);
    let pressure = 1015. - 14. * high - 13. * low;
    if mode == 0 {
        [
            pressure,
            base,
            humidity,
            angle.cos() * wind,
            angle.sin() * wind,
            cloud,
            rain,
            charge,
            fog,
            0.,
            0.,
        ]
    } else {
        let speed = [
            0., 0.14, 0.21, 0.23, 0.22, 0.42, 0.81, 0.22, 0.08, 0.91, 0.97,
        ][mode];
        [
            pressure,
            if matches!(mode, 7 | 10) {
                -6.
            } else {
                base.max(9.)
            },
            if mode >= 4 { 0.94 } else { 0.42 },
            angle.cos() * speed,
            angle.sin() * speed,
            [0., 0., 0.37, 0.9, 0.68, 0.85, 1., 0.91, 0.63, 0.94, 1.][mode],
            [0., 0., 0., 0., 0.12, 0.65, 1., 0.53, 0., 0.49, 1.][mode],
            f64::from(mode == 6),
            f64::from(mode == 8),
            0.,
            0.,
        ]
    }
}

fn temperature(base: f64, place: Column, mode: usize, sky: Calendar) -> f64 {
    // The generator already includes elevation and moisture in its local temperature.
    let raw = base + (sky.sun - 0.15) * 3. + (place.temperature - 14.) * 0.72;
    match mode {
        0 => raw,
        7 | 10 => raw.min(-1.),
        _ => raw.max(1.),
    }
}

fn identify(c: Cell, s: Calendar, mode: usize) -> usize {
    let snow = c[1] < 0.7;
    if !snow && c[7] > 0.32 && c[6] > 0.13 {
        6
    } else if c[3].hypot(c[4]) > 0.78 && (!snow || s.season != 1 || mode != 0) {
        if snow && c[6] > 0.19 { 10 } else { 9 }
    } else if c[6] > 0.04 {
        if snow {
            7
        } else if c[6] < 0.3 {
            4
        } else {
            5
        }
    } else if c[8] > 0.43 {
        8
    } else if c[5] > 0.623 {
        3
    } else if c[5] > 0.31 {
        2
    } else {
        1
    }
}

impl Sky {
    fn cell(&self, x: f64, z: f64, c: &Control, now: i64, s: Calendar, surface: bool) -> Cell {
        let place = self.generator.column(x.floor() as i32, z.floor() as i32);
        let t = c.weather_time(now);
        let anchor = self.map.calendar_ms.unwrap_or(self.map.created_ms);
        let mut sample = field(self.map.seed, x, z, t - anchor, s, c.mode);
        if surface {
            let (mut wet, mut cover) = (0., 0.);
            for i in (0..12).rev() {
                let at = t - i * 150000;
                let active = if at >= c.since {
                    c.mode
                } else {
                    c.history
                        .iter()
                        .find(|p| at >= p.from && at < p.until)
                        .map_or(0, |p| p.mode)
                };
                let past = if i == 0 {
                    sample
                } else {
                    field(self.map.seed, x, z, at - anchor, s, active)
                };
                let cold = temperature(past[1], place, active, s) < 0.7;
                let dt = if i == 0 && c.since != 0 {
                    clamp((t - c.since) as f64 / 150000.)
                } else {
                    1.
                };
                wet = clamp(wet * (1. - 0.28 * dt) + if cold { 0. } else { past[6] * 0.83 * dt });
                cover = clamp(
                    cover
                        + if cold {
                            past[6] * 0.23 * dt
                        } else {
                            -0.16 * dt
                        },
                );
            }
            sample[9] = wet;
            sample[10] = cover;
        }
        sample[1] = temperature(sample[1], place, c.mode, s);
        if c.mode == 0 {
            let valley = clamp((f64::from(self.map.sea) + 20. - f64::from(place.top)) / 15.);
            sample[8] *= clamp(
                0.26 + 0.58 * valley
                    + place.moisture * 0.26
                    + if place.top < self.map.sea { 0.25 } else { 0. }
                    + 0.34 * (1. - s.sun.abs()),
            );
        }
        sample.map(|n| (n * 1000.).round() / 1000.)
    }

    pub fn region(&self, x: f64, z: f64, c: &Control, now: i64) -> Region {
        let left = (x / SIZE + 0.5).floor() * SIZE - SIZE;
        let top = (z / SIZE + 0.5).floor() * SIZE - SIZE;
        let clock = self.clock(now, c);
        let frames = [now, now + INTERVAL].map(|t| {
            let s = self.clock(t, c);
            std::array::from_fn(|i| {
                self.cell(
                    left + (i % 3) as f64 * SIZE,
                    top + (i / 3) as f64 * SIZE,
                    c,
                    t,
                    s,
                    true,
                )
            })
        });
        let elapsed = c.weather_time(now) - self.map.calendar_ms.unwrap_or(self.map.created_ms);
        let horizon = std::array::from_fn(|i| {
            let a = i as f64 * std::f64::consts::FRAC_PI_4;
            let f = field(
                self.map.seed,
                x + a.cos() * 415.,
                z + a.sin() * 415.,
                elapsed,
                clock,
                c.mode,
            );
            ((f[6] + f[7]) * 100.).round() / 100.
        });
        Region {
            paused: c.speed == 0,
            now,
            clock,
            left,
            top,
            mode: c.mode,
            frames,
            horizon,
        }
    }

    pub fn report(&self, x: f64, z: f64, c: &Control, now: i64) -> Value {
        let r = self.region(x, z, c, now);
        let a = (x - r.left) / SIZE;
        let b = (z - r.top) / SIZE;
        let k = b.floor() as usize * 3 + a.floor() as usize;
        let [v, u] = r.frames.map(|f| -> Cell {
            std::array::from_fn(|i| {
                mix(
                    mix(f[k][i], f[k + 1][i], a.fract()),
                    mix(f[k + 3][i], f[k + 4][i], a.fract()),
                    b.fract(),
                )
            })
        });
        let id = identify(v, r.clock, c.mode);
        let trend = if u[6] > v[6] {
            "zunehmend"
        } else if u[6] < v[6] {
            "abnehmend"
        } else {
            "gleichbleibend"
        };
        json!({"id":id,"name":if id==1&&r.clock.day>0.5{"Sonnig"}else{MODES[id]},
            "temp":v[1],"pressure":v[0],"humidity":v[2],"dx":v[3],"dz":v[4],"strength":v[3].hypot(v[4]),
            "cloud":v[5],"amount":v[6],"storm":id==6,"snow":v[1]<0.7,"fog":v[8],"wet":v[9],"cover":v[10],"trend":trend})
    }

    pub fn chart(&self, x: f64, z: f64, now: i64) -> Value {
        self.chart_at_scale(x, z, now, SIZE as u16)
    }

    pub fn chart_at_scale(&self, x: f64, z: f64, now: i64, step: u16) -> Value {
        let ctrl = self.controls.borrow().clone();
        let clock = self.clock(now, &ctrl);
        let cells: Vec<_> = (0..41 * 41)
            .map(|i| {
                let f = self.cell(
                    x + f64::from(i % 41 - 20) * f64::from(step),
                    z + f64::from(i / 41 - 20) * f64::from(step),
                    &ctrl,
                    now,
                    clock,
                    false,
                );
                [
                    identify(f, clock, ctrl.mode) as i32,
                    f[1].round() as i32,
                    (100. * f[3]).round() as i32,
                    (100. * f[4]).round() as i32,
                    (100. * f[6]).round() as i32,
                ]
            })
            .collect();
        let forecast = [0, 15, 30, 60, 120].map(|min| {
            let mut item = self.report(x, z, &ctrl, now + min * 60000);
            item["min"] = min.into();
            item
        });
        json!({"x":x,"z":z,"step":step,"clock":clock,"cells":cells,"forecast":forecast,"control":ctrl})
    }
}
