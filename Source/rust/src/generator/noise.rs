//! A sample depends only on signed world coordinates, seed and field number.
use super::Generator;

fn mix(a: f64, b: f64, f: f64) -> f64 {
    a + f * (b - a)
}

pub fn smooth(start: f64, end: f64, v: f64) -> f64 {
    let t = ((v - start) / (end - start)).clamp(0., 1.);
    t * t * (3. - 2. * t)
}

impl Generator {
    pub(super) fn random(self, x: i32, z: i32, field: u64) -> f64 {
        let mut a = ((x as u32 as u64) << 32) | z as u32 as u64;
        a ^= (self.seed as u32 as u64).wrapping_mul(0x9e3779b97f4a7c15);
        a ^= field.wrapping_mul(0xd6e8feb86659fd93);
        a = (a ^ (a >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        a = (a ^ (a >> 27)).wrapping_mul(0x94d049bb133111eb);
        ((a ^ (a >> 31)) >> 11) as f64 / (1_u64 << 53) as f64
    }

    pub(super) fn field(self, x: f64, z: f64, period: f64, field: u64) -> f64 {
        let (u, v) = (x / period, z / period);
        let (i, k) = (u.floor() as i32, v.floor() as i32);
        let (fx, fz) = (smooth(0., 1., u - u.floor()), smooth(0., 1., v - v.floor()));
        let row = |j| mix(self.random(i, j, field), self.random(i + 1, j, field), fx);
        mix(row(k), row(k + 1), fz) * 2. - 1.
    }
}
