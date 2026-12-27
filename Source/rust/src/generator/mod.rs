//! The saved generator version selects terrain for the map, climate and every chunk.
mod caves;
mod landscape;
mod noise;
mod ore;
mod rivers;
mod spawn;

use crate::{
    CATALOG, chunk_len,
    storage::{GENERATOR, Map},
    world::{Chunk, Key},
};
use anyhow::{Result, ensure};
use noise::smooth;
use serde::Serialize;
use serde_json::json;
pub use spawn::Site;
use std::sync::Arc;

// Percentage of eligible, already spaced tree sites retained per biome.
// Indices follow world.biomes in the catalog. Only new generator revisions
// may change a published distribution.
const BEECH_PERCENT: [u8; 13] = [
    100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 25, 100,
];

// Keep the former loose-stone sites clear, including for adjacent flax patches.
const CLEAR_GROUND: f64 = 0.013;

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub struct Generator {
    version: u32,
    seed: i32,
    scale: f64,
    sea: u8,
}

#[derive(Clone, Copy, Debug, Serialize)]
pub struct Column {
    pub top: u8,
    pub material: u16,
    pub biome: u8,
    pub slope: u8,
    pub moisture: f64,
    pub temperature: f64,
    pub object: Option<u8>,
}

struct Relief {
    ground: u8,
    river: f64,
    lake: f64,
}

impl Generator {
    pub fn new(seed: i32, scale: f64, sea: u8) -> Result<Self> {
        Self::versioned(GENERATOR, seed, scale, sea)
    }

    pub fn versioned(version: u32, seed: i32, scale: f64, sea: u8) -> Result<Self> {
        ensure!(
            (1..=GENERATOR).contains(&version),
            "Unbekannte Generatorversion {version}"
        );
        ensure!(
            (0.7..=2.).contains(&scale) && (21..=36).contains(&sea),
            "Maßstab oder Meeresspiegel außerhalb des Bereichs"
        );
        Ok(Self {
            version,
            seed,
            scale,
            sea,
        })
    }

    pub fn from_map(map: &Map) -> Result<Self> {
        map.validate()?;
        Self::versioned(map.generator, map.seed, map.scale, map.sea)
    }

    fn bend(self, valley: f64, z: f64) -> f64 {
        61. * self.field(valley, z, 96., 1)
            + 18. * self.field(valley, z, 39., 2)
            + 3. * self.field(valley, z, 14., 3)
    }

    fn relief(self, x: i32, z: i32) -> Relief {
        let (u, v) = (x as f64 / self.scale, z as f64 / self.scale);
        let n = |size, salt| self.field(u, v, size, salt);
        // Long, continuous channels. At each bend the floodplain gradually
        // takes over from the hills, with a shallower shelf near each bank.
        // Bands meet far outside the influence of either channel. Each has
        // its own winding center line, even at the boundary between two chunks.
        let valley = ((u + 200.) / 400.).floor() * 400.;
        let distance = (u - valley - self.bend(valley, v)).abs();
        let width = 6.2 + 1.6 * n(60., 4) + 0.65 * n(12., 5);
        let river = distance - width;
        let bank =
            -4.5 + 5.6 * smooth(-5., 1.5, river) + 1.2 * smooth(1., 13., river) + n(8., 6) * 0.7;
        let ridges = smooth(0.06, 0.83, n(184., 7) + 0.26 * n(64., 8));
        // Short banks of exposed rock cross the upper cave layer at walking height.
        let outcrop =
            smooth(0.22, 0.259, n(46., 9) + 0.13 * n(15., 10)) * smooth(-0.54, 0.28, n(130., 37));
        let upland = 8.
            + 6. * n(78., 11)
            + 2.6 * n(26., 12)
            + 0.77 * n(7., 13)
            + ridges * (25. + 5. * n(26., 14))
            + 12. * outcrop;
        let floodplain = smooth(6., 48., river);
        let land = bank + (upland - bank) * floodplain;
        // Flooded basins can merge with a river at the same water level.
        let lake = n(92., 15) + 0.19 * n(31., 16) + 0.045 * n(9., 17);
        let bed = land + (36. * (0.65 - lake) - land).min(0.) * smooth(-0.1, 0.52, lake);
        let floor = (f64::from(self.sea) + bed).round().clamp(5., 87.) as u8;
        Relief {
            ground: floor,
            river,
            lake,
        }
    }

    pub fn column(self, x: i32, z: i32) -> Column {
        let mut col = self.site_column(x, z);
        col.object = self.thin_deadwood(x, z, col.object);
        col
    }

    fn thin_deadwood(self, x: i32, z: i32, object: Option<u8>) -> Option<u8> {
        object.filter(|kind| {
            self.version < 10 || !matches!(kind, 1..=3) || self.random(x, z, 59) < 0.5
        })
    }

    // Reserve all original sites until flax and its neighbours have been placed.
    fn site_column(self, x: i32, z: i32) -> Column {
        if self.version >= 2 {
            return self.landscape_column(x, z);
        }
        let r = self.relief(x, z);
        let top = r.ground;
        let slope = [(1, 0), (-1, 0), (0, 1), (0, -1)]
            .into_iter()
            .map(|(i, k)| self.relief(x + i, z + k).ground.abs_diff(top))
            .max()
            .unwrap();
        let (u, v) = (x as f64 / self.scale, z as f64 / self.scale);
        let height = f64::from(top) - f64::from(self.sea);
        let moisture = (0.49
            + 0.32 * self.field(u, v, 102., 18)
            + 0.14 * self.field(u, v, 30., 19)
            + 0.18 * (1. - smooth(0., 18., r.river))
            + 0.12 * smooth(0.3, 0.75, r.lake))
        .clamp(0., 1.);
        let temperature = 19. + 4.5 * self.field(u, v, 215., 20) - 0.47 * height - 2.0 * moisture;
        let forest = smooth(0.34, 0.72, moisture + 0.16 * self.field(u, v, 55., 21))
            * smooth(1., 8., temperature)
            * (1. - smooth(1., 3., slope as f64));
        let material = if slope >= 3 {
            1
        } else if top <= self.sea {
            if moisture > 0.71 {
                7
            } else if moisture < 0.44 {
                6
            } else {
                4
            }
        } else if temperature < 1. {
            17
        } else if slope == 2 && self.random(x, z, 22) < 0.55 {
            6
        } else {
            3
        };
        let biome = if top < self.sea {
            if r.river < 1. { 8 } else { 7 }
        } else if top == self.sea {
            6
        } else if material == 17 {
            5
        } else if height > 26. {
            4
        } else if forest > 0.6 {
            10
        } else if r.river < 14. || r.lake > 0.54 {
            3
        } else if height > 16. {
            2
        } else if height > 9. {
            1
        } else {
            0
        };
        let mut column = Column {
            top,
            material,
            biome,
            slope,
            moisture,
            temperature,
            object: None,
        };
        column.object = self.vegetation(x, z, column, forest);
        column
    }

    fn vegetation(self, x: i32, z: i32, c: Column, forest: f64) -> Option<u8> {
        if c.top <= self.sea || c.slope > 1 {
            return None;
        }
        let pick = self.random(x, z, 23);
        if pick < CLEAR_GROUND || c.material != 3 {
            return None;
        }
        let tree = self.random(x, z, 24);
        if tree < 0.003 + forest * 0.065
            && (-2..=2).all(|dx| (-2..=2).all(|dz| tree <= self.random(x + dx, z + dz, 24)))
        {
            if self.version >= 5
                && self.random(x, z, 42) * 100. >= f64::from(BEECH_PERCENT[c.biome as usize])
            {
                return None;
            }
            return Some(0);
        }
        if pick < 0.028 + 0.009 * forest {
            return Some(1 + (self.random(x, z, 25) * 3.) as u8);
        }
        // Thin only natural berry sites, independently of the shared debris roll.
        if pick < 0.05 && c.moisture > 0.23 && c.temperature > 4. && self.random(x, z, 41) < 0.5 {
            return Some(if self.random(x, z, 26) < c.moisture {
                if self.version >= 6 && self.random(x, z, 43) >= 0.5 {
                    return None;
                }
                4
            } else {
                5
            });
        }
        None
    }

    // Site index 8 denotes the land strip by a flowing reach. Lakes alone
    // are not enough, and forest overrides even a qualifying reach.
    pub fn spruce_site(self, x: i32, z: i32, biome: u8) -> Option<(u8, u8)> {
        const PERCENT: [u8; 13] = [0, 6, 8, 0, 7, 0, 0, 0, 5, 0, 0, 0, 0];
        if biome == 10 {
            return None;
        }
        let (u, v) = self.landscape_point(x, z);
        let site = if self.version >= 2 && self.surface(u, v).1.river_bank {
            8
        } else {
            biome
        };
        let form = match site {
            1 => 1,
            2 => 2,
            4 | 8 => 0,
            _ => return None,
        };
        Some((form, PERCENT[site as usize]))
    }

    pub fn spruce(self, x: i32, z: i32, col: Column) -> Option<u8> {
        if self.version < 7 || col.object != Some(0) {
            return None;
        }
        let (form, rate) = self.spruce_site(x, z, col.biome)?;
        (self.random(x, z, 44) * 100. < f64::from(rate)).then_some(form)
    }

    // A site belongs to a patch only if both ends of a horizontal edge
    // are free. Evaluate the same edge from either chunk, including at x/z=0.
    fn patch(self, x: i32, z: i32, col: Column, field: u64) -> bool {
        let eligible = |c: Column, x, z| {
            c.material == 3
                && c.object.is_none()
                && c.top > self.sea
                && c.slope <= 1
                && c.temperature > 4.
                && self.random(x, z, 23) >= CLEAR_GROUND
        };
        if !eligible(col, x, z) {
            return false;
        }
        let center = |a, b| self.random(a, b, field) < 0.0025;
        let here = center(x, z);
        [(1, 0), (-1, 0), (0, 1), (0, -1)]
            .into_iter()
            .any(|(dx, dz)| {
                let (a, b) = (x + dx, z + dz);
                if !here && !center(a, b) {
                    return false;
                }
                let other = self.site_column(a, b);
                eligible(other, a, b) && other.top.abs_diff(col.top) <= 1
                    // Flax owns both ends of its edges. A grain patch cannot borrow
                    // a flax neighbour or it could leave a single isolated stalk.
                    && (field == 58 || !self.patch(a,b,other,58))
            })
    }

    pub fn chunk(self, at: Key) -> Chunk {
        let w = CATALOG.world.width;
        let mut blocks = vec![0; chunk_len()];
        let mut objects = Vec::new();
        for local in 0..w * w {
            let x = at[0] * w as i32 + (local % w) as i32;
            let z = at[1] * w as i32 + (local / w) as i32;
            let col = self.site_column(x, z);
            self.fill_column(x, z, col, &mut blocks[local..]);
            if let Some(kind) = self
                .thin_deadwood(x, z, col.object)
                .or_else(|| (self.version >= 9 && self.patch(x, z, col, 58)).then_some(9))
                .or_else(|| (self.version >= 13 && self.patch(x, z, col, 202)).then_some(10))
            {
                let pos = [x as f64 + 0.5, f64::from(col.top) + 1., z as f64 + 0.5];
                let mut state = json!({"form":(self.random(x,z,27)*6.) as u8,
                    "angle":self.random(x,z,28)*std::f64::consts::TAU,"size":if kind==0 {0.84+0.32*self.random(x,z,29)}else{1.}});
                if let Some(form) = self.spruce(x, z, col) {
                    state["spruce"] = json!(true);
                    state["form"] = json!(form);
                }
                objects.push(json!({"id":format!("g{x}_{z}"),"kind":kind,"p":pos,"state":state}));
            }
        }
        if self.version >= 8 {
            self.veins(at, &mut blocks);
        }
        let mut chunk = Chunk::new(Arc::from(blocks), objects, 1);
        // Nine shared world-space samples. Adjacent chunks compute identical
        // vectors on their common edge, even at negative coordinates.
        chunk.current = std::array::from_fn(|i| {
            let x = at[0] * 16 + (i as i32 % 3) * 8;
            let z = at[1] * 16 + (i as i32 / 3) * 8;
            if self.version >= 2 {
                return self.current(x, z);
            }
            let u = x as f64 / self.scale;
            let v = z as f64 / self.scale;
            let valley = ((u + 200.) / 400.).floor() * 400.;
            let dx = (self.bend(valley, v + 2.) - self.bend(valley, v - 2.)) / 4.;
            let speed = (1. - smooth(-1., 7., self.relief(x, z).river)) * 100. / dx.hypot(1.);
            [(dx * speed).round() as i8, speed.round() as i8]
        });
        chunk
    }

    fn fill_column(self, x: i32, z: i32, c: Column, blocks: &mut [u16]) {
        if self.version >= 13 {
            return self.cavern_column(x, z, c, blocks, CATALOG.world.width.pow(2));
        }
        let (u, v) = (x as f64 / self.scale, z as f64 / self.scale);
        let sample = |width, field| self.field(u, v, width, field);
        let deep = 14. + 6. * sample(54., 31) + 2. * sample(17., 32);
        let tunnel = (sample(32., 33) + 0.16 * sample(9., 34)).abs();
        let upper = f64::from(self.sea) + 9. + 7. * sample(39., 35);
        let gallery = sample(27., 36).abs();
        let stride = CATALOG.world.width.pow(2);
        // Keep a continuous roof beneath grass. Open galleries laterally
        // into natural rock faces, never as shafts through the surface.
        for y in 0..=c.top.max(self.sea) {
            let depth = c.top.saturating_sub(y);
            let d = f64::from(y);
            let cave = (tunnel * 3.2).powi(2) + ((d - deep) / 2.8).powi(2) < 1.;
            let hall = (gallery * 2.7).powi(2) + ((d - upper) / 3.2).powi(2) < 1.;
            blocks[usize::from(y) * stride] = if y == 0 {
                18
            } else if y > c.top {
                5
            } else if depth == 0 {
                c.material
            } else if y >= 3 && depth >= 3 && (cave || (hall && y > self.sea + 1)) {
                0
            } else if depth < 3 && [3, 17].contains(&c.material) {
                2
            } else {
                1
            };
        }
    }
}
