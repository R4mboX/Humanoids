//! Signed world coordinates drive both the local column and the ore walk's
//! queries outside a chunk. No carving pass can cut a finished vein in half.
use super::{Column, Generator, smooth};

impl Generator {
    pub(super) fn cavern_column(
        self,
        x: i32,
        z: i32,
        c: Column,
        blocks: &mut [u16],
        stride: usize,
    ) {
        let (x, z) = (f64::from(x), f64::from(z));
        let noise = |period, field| self.field(x, z, period, field);
        // Warp two crossing families of passages. Distances are periodic,
        // including through x=0 and z=0. Only the junctions widen into halls.
        let spacing = 64. * self.scale.sqrt();
        let u = x + 17. * noise(62., 401) + 4. * noise(19., 402);
        let v = z + 16. * noise(56., 403) + 5. * noise(22., 404);
        let phase = |n: f64| (n + spacing / 2.).rem_euclid(spacing) - spacing / 2.;
        let (a, b) = (phase(u), phase(v));
        let width = 2.85 + 0.85 * noise(17., 405);
        let main = a.abs().min(b.abs()) / width;
        let hall = a.hypot(b) / (7.8 + 2.4 * noise(37., 406));
        // A smaller lateral passage leaves each north/south gallery. Its
        // rounded end stops well short of the next gallery.
        let sign = if (u / spacing).round() as i32 & 1 == 0 {
            1.
        } else {
            -1.
        };
        let reach = spacing * (0.33 + 0.08 * noise(42., 407));
        let branch = (a * sign - (a * sign).clamp(0., reach))
            .hypot(phase(v - spacing * 0.32 - 3. * noise(16., 408)))
            / 1.85;
        let distance = main.min(hall).min(branch);
        let floor = (f64::from(self.sea) * 0.43 + 6.5 * noise(47., 409) + 1.6 * noise(19., 410))
            .round()
            .min(f64::from(c.top) - 7.)
            .max(3.);
        let vault = if distance < 1. {
            let crown = (1. - distance * distance).sqrt();
            floor
                + (crown * (if branch < main { 3. } else { 4.4 }) + 4. * (1. - hall).max(0.))
                    .round()
                    .max(1.)
        } else {
            0.
        };
        // A second, higher route follows the relief through mountain rock.
        // The middle of its ramp meets the deep route at alternating junctions.
        let sea = f64::from(self.sea);
        let ramp = smooth(0., 1., phase(u * 0.5).abs() * 2. / spacing);
        let ridge = floor + (sea + 4. + 4. * noise(44., 411) - floor) * ramp;
        let lateral = (b + 6. * noise(33., 412) * ramp).abs() / 2.6;
        let arch = 3.1 * (1. - lateral * lateral).max(0.).sqrt();
        for y in 0..=c.top.max(self.sea) {
            let d = f64::from(y);
            let depth = c.top.saturating_sub(y);
            let wall = c.material == 1 && c.slope >= 2 && depth >= 1 && d > sea + 1.;
            let cave = depth >= 4 && d >= floor && d <= vault;
            let gallery = (depth >= 4 || wall)
                && lateral < 1.
                && d >= ridge.round()
                && d <= ridge.round() + arch;
            blocks[usize::from(y) * stride] = if y == 0 {
                18
            } else if y > c.top {
                5
            } else if depth == 0 {
                c.material
            } else if cave || gallery {
                0
            } else if depth < 3 && matches!(c.material, 3 | 17) {
                2
            } else {
                1
            };
        }
    }
}
