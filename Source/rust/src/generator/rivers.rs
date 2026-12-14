//! A drainage graph in the same warped coordinates as the terrain. Each
//! catchment sample has exactly one downhill exit or is a lake/ocean sink.
//! Tiles only accelerate queries. Neither coasts nor rivers end at tile edges.
use super::{Generator, landscape::Land, noise::smooth};
use std::{cell::RefCell, collections::HashMap};

const SIDE: usize = 8;
const LIMIT: usize = 14;
// Three more samples cover a crossing reach, the banks and the downstream
// end. One additional neighbour determines the steepest descent.
const PAD: usize = LIMIT + 4;
const GRID: usize = SIDE + 2 * PAD;

struct Node {
    x: f64,
    z: f64,
    height: f64,
    outlet: Option<usize>,
    area: usize,
}

struct Reach {
    x: f64,
    z: f64,
    dx: f64,
    dz: f64,
    length: f64,
    bend: f64,
    width: f64,
    widening: f64,
}

struct Tile {
    reaches: Vec<Reach>,
    cells: [Vec<usize>; SIDE * SIDE],
}

// Generator versions can share a seed and sea level but drain differently.
type TileKey = (u32, i32, u8, i32, i32);

thread_local! {
    // Scale is already applied to the query coordinates. Cache only the
    // lines, never world blocks or the temporary catchment grid.
    static TILES: RefCell<HashMap<TileKey, Tile>> = RefCell::new(HashMap::new());
}

impl Tile {
    fn build(g: Generator, tx: i32, tz: i32) -> Self {
        let spacing = g.drainage_spacing();
        let start = |i| i * SIDE as i32 - PAD as i32;
        let x0 = start(tx);
        let z0 = start(tz);
        let mut nodes = Vec::with_capacity(GRID * GRID);
        for j in 0..GRID {
            for i in 0..GRID {
                let (a, b) = (x0 + i as i32, z0 + j as i32);
                let x = (a as f64 + 0.25 + 0.5 * g.random(a, b, 151)) * spacing;
                let z = (b as f64 + 0.25 + 0.5 * g.random(a, b, 152)) * spacing;
                nodes.push(Node {
                    x,
                    z,
                    height: g.land(x, z).elevation,
                    outlet: None,
                    area: 0,
                });
            }
        }
        let mut order = Vec::new();
        for j in 1..GRID - 1 {
            for i in 1..GRID - 1 {
                let k = i + j * GRID;
                let p = &nodes[k];
                if p.height <= -0.5 {
                    continue;
                }
                let mut best = 0.;
                let mut outlet = None;
                for row in [k - GRID, k, k + GRID] {
                    for (offset, q) in nodes[row - 1..=row + 1].iter().enumerate() {
                        if q.height >= p.height {
                            continue;
                        }
                        let grade = (p.height - q.height)
                            / ((q.x - p.x).powi(2) + (q.z - p.z).powi(2)).sqrt();
                        if grade > best {
                            outlet = Some(row - 1 + offset);
                            best = grade;
                        }
                    }
                }
                nodes[k].outlet = outlet;
                order.push(k);
            }
        }
        // Every contributing cell adds one unit. Saturate after LIMIT
        // contributors so a tile's halo contains all influential sources.
        order.sort_unstable_by(|&a, &b| nodes[b].height.total_cmp(&nodes[a].height));
        for k in order {
            nodes[k].area = (nodes[k].area + 1).min(LIMIT);
            if let Some(next) = nodes[k].outlet {
                nodes[next].area += nodes[k].area;
            }
        }
        let mut tile = Self {
            reaches: Vec::new(),
            cells: std::array::from_fn(|_| vec![]),
        };
        let bank = |n: usize| 2.2 + 0.54 * n.min(LIMIT) as f64;
        for j in PAD - 3..PAD + SIDE + 3 {
            for i in PAD - 3..PAD + SIDE + 3 {
                let a = &nodes[i + j * GRID];
                // Do not cut canals to sea level across the high ridges.
                // A mountain catchment feeds springs in the foothills.
                if a.area < 3 || a.height > 17. {
                    continue;
                }
                let (gx, gz) = (x0 + i as i32, z0 + j as i32);
                let width = bank(a.area);
                let reach = if let Some(next) = a.outlet {
                    let b = &nodes[next];
                    let (dx, dz) = (b.x - a.x, b.z - a.z);
                    let length = dx.hypot(dz);
                    let bend = (g.random(gx, gz, 153) - 0.5) * length.min(spacing) * 0.32;
                    Reach {
                        x: a.x,
                        z: a.z,
                        dx,
                        dz,
                        length,
                        bend,
                        width,
                        widening: bank(b.area) - width,
                    }
                } else {
                    // Inland outlets widen into a lake. Nearby channels may
                    // intersect its shore, but no current crosses the basin.
                    Reach {
                        x: a.x,
                        z: a.z,
                        dx: 0.,
                        dz: 0.,
                        length: 0.,
                        bend: 0.,
                        width: (11. + width * 2.6) * g.region_scale(),
                        widening: 0.,
                    }
                };
                let margin = if reach.length == 0. {
                    reach.width * 1.5 + 44.
                } else {
                    // The curved centre line can leave the segment bounds.
                    reach.bend.abs() + reach.width + reach.widening.max(0.) + 44.
                };
                let range = |a: f64, b: f64, t: i32| {
                    let cell = |v: f64| (v / spacing).floor() as i32 - t * SIDE as i32;
                    cell(a.min(b) - margin).max(0)..=cell(a.max(b) + margin).min(SIDE as i32 - 1)
                };
                let index = tile.reaches.len();
                let mut used = false;
                for z in range(a.z, a.z + reach.dz, tz) {
                    for x in range(a.x, a.x + reach.dx, tx) {
                        tile.cells[z as usize * SIDE + x as usize].push(index);
                        used = true;
                    }
                }
                if used {
                    tile.reaches.push(reach);
                }
            }
        }
        tile
    }
}

#[derive(Default)]
pub(super) struct Water {
    pub biome: u8,
    pub wetness: f64,
    pub river_bank: bool,
    flow: [f64; 2],
}

impl Reach {
    fn carve(&self, g: Generator, x: f64, z: f64, land: &mut Land, water: &mut Water) {
        let (x, z) = (x - self.x, z - self.z);
        let lake = self.length == 0.;
        let t = if lake {
            0.
        } else {
            ((x * self.dx + z * self.dz) / self.length.powi(2)).clamp(0., 1.)
        };
        let across = 4. * t * (1. - t);
        let offset = self.bend * across.powi(2) / self.length.max(1.);
        let dx = x - t * self.dx + offset * self.dz;
        let dz = z - t * self.dz - offset * self.dx;
        let mut width = self.width + self.widening * t;
        if lake {
            // World-space shoreline detail independent of the order of tile loading.
            width *= 1.0
                + 0.34 * g.field(x + self.x, z + self.z, 32., 154)
                + 0.14 * g.field(x + self.x, z + self.z, 15., 155);
        }
        let r2 = dx * dx + dz * dz;
        if r2 > (width + 44.).powi(2) {
            return;
        }
        let distance = r2.sqrt() - width;
        let depth = if lake { 7. } else { 1.8 + width * 0.39 };
        let channel = -depth + (depth + 1.) * smooth(-width, 1.3, distance);
        let mut floodplain = 1. + 1.2 * smooth(0., 12., distance);
        if g.version >= 4 {
            // Reach the second block sooner on wide banks. The original
            // profile takes over again six blocks from the channel.
            floodplain = floodplain.max(1. + 0.6 * smooth(0., 4., distance));
        }
        let bed = if distance <= 1.3 { channel } else { floodplain };
        let blend = 1. - smooth(3., 44., distance);
        if land.elevation > bed {
            land.elevation += (bed - land.elevation) * blend;
            land.mountains *= 1. - blend;
            land.hills *= 1. - blend;
        }
        water.wetness = water.wetness.max(1. - smooth(0., 20., distance));
        if bed <= -0.5 && (lake || water.biome != 7) {
            water.biome = if lake { 7 } else { 8 };
        }
        if !lake && distance <= 8. {
            water.river_bank = true;
        }
        if !lake && distance < 4. {
            let slope = 8. * across * (1. - 2. * t) * self.bend / self.length;
            let speed = (1. - smooth(-1., 4., distance)) / self.length;
            water.flow[0] += speed * (self.dx - slope * self.dz);
            water.flow[1] += speed * (self.dz + slope * self.dx);
        }
    }
}

impl Generator {
    fn drainage_spacing(self) -> f64 {
        76. * self.region_scale()
    }

    pub(super) fn surface(self, u: f64, v: f64) -> (Land, Water) {
        let mut land = self.land(u, v);
        let mut water = Water::default();
        if land.elevation <= -0.5 {
            water.biome = 9;
            return (land, water);
        }
        let spacing = self.drainage_spacing();
        let (x, z) = ((u / spacing).floor() as i32, (v / spacing).floor() as i32);
        let side = SIDE as i32;
        let (tx, tz) = (x.div_euclid(side), z.div_euclid(side));
        let index = z.rem_euclid(side) as usize * SIDE + x.rem_euclid(side) as usize;
        TILES.with_borrow_mut(|tiles| {
            if tiles.len() >= 192 {
                tiles.clear()
            }
            let tile = tiles
                .entry((self.version, self.seed, self.sea, tx, tz))
                .or_insert_with(|| Tile::build(self, tx, tz));
            for &i in &tile.cells[index] {
                tile.reaches[i].carve(self, u, v, &mut land, &mut water);
            }
        });
        (land, water)
    }

    pub(crate) fn current(self, x: i32, z: i32) -> [i8; 2] {
        let (u, v) = self.landscape_point(x, z);
        let (_, water) = self.surface(u, v);
        if matches!(water.biome, 7 | 9) || water.flow == [0., 0.] {
            return [0, 0];
        }
        // Convert the local tangent back through the coordinate warp.
        let (a, b) = self.landscape_point(x + 1, z);
        let (c, d) = self.landscape_point(x, z + 1);
        let [fx, fz] = water.flow;
        let dx = (d - v) * fx - (c - u) * fz;
        let dz = (a - u) * fz - (b - v) * fx;
        let speed = 100. * fx.hypot(fz).min(1.) / dx.hypot(dz).max(0.001);
        [(dx * speed).round() as i8, (dz * speed).round() as i8]
    }
}
