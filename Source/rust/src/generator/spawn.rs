use super::Generator;
use crate::world::{Key, Position};
use serde::Serialize;
use std::collections::{BTreeSet, VecDeque};

#[derive(Serialize, Clone, Debug)]
pub struct Site {
    pub spawn: Position,
    pub wood: Key,
    pub berries: Key,
    pub water: Key,
    pub biome: u8,
    pub plot: u8,
    pub rise: u8,
    pub plain: bool,
}

impl Generator {
    /// A walkable 3×3 clearing with foraging and a bank in walking distance.
    pub fn site(self, x: i32, z: i32) -> Option<Site> {
        let center = self.column(x, z);
        if center.material != 3 || center.top <= self.sea || center.top > self.sea + 7 {
            return None;
        }
        for i in -1..=1 {
            for j in -1..=1 {
                let col = self.column(x + i, z + j);
                if col.material != 3 || col.top != center.top || col.object.is_some() {
                    return None;
                }
            }
        }
        let (mut wood, mut berries, mut water) = (None, None, None);
        let mut visited = BTreeSet::from([[x, z]]);
        let mut queue = VecDeque::from([([x, z], center.top, 0)]);
        while let Some(([cx, cz], h, steps)) = queue.pop_front() {
            if steps >= 24 {
                continue;
            }
            for key in [[cx - 1, cz], [cx + 1, cz], [cx, cz - 1], [cx, cz + 1]] {
                if visited.contains(&key) {
                    continue;
                }
                let c = self.column(key[0], key[1]);
                if c.top < self.sea {
                    if h <= self.sea + 1 {
                        water.get_or_insert(key);
                    }
                } else if c.top.abs_diff(h) <= 1 && c.object != Some(0) {
                    visited.insert(key);
                    if let Some(kind) = c.object {
                        if (1..=3).contains(&kind) {
                            wood.get_or_insert(key);
                        }
                        if (4..=5).contains(&kind) {
                            berries.get_or_insert(key);
                        }
                    }
                    queue.push_back((key, c.top, steps + 1));
                }
                if let (Some(wood), Some(berries), Some(water)) = (wood, berries, water) {
                    let (plot, rise, plain) = if self.version >= 2 {
                        self.building_plot(x, z, center.top, center.biome)
                    } else {
                        (3, 0, false)
                    };
                    return Some(Site {
                        biome: center.biome,
                        plot,
                        rise,
                        plain,
                        spawn: [x as f64 + 0.5, f64::from(center.top) + 1., z as f64 + 0.5],
                        wood,
                        berries,
                        water,
                    });
                }
            }
        }
        None
    }

    pub fn sites(self, count: usize) -> Vec<Site> {
        if self.version >= 2 {
            return self.starting_areas(count);
        }
        let mut sites: Vec<Site> = Vec::new();
        // Alternate north and south along the river instead of scanning all land.
        for n in 0..96 {
            if sites.len() >= count {
                break;
            }
            let z = if n % 2 == 0 { n * 9 } else { -n * 9 };
            let mid = self.bend(0., z as f64 / self.scale);
            for offset in [13., -13., 16., -16., 11., -11., 18., -18.] {
                let x = ((mid + offset) * self.scale).round() as i32;
                if let Some(site) = self.site(x, z) {
                    sites.push(site);
                    break;
                }
            }
        }
        sites
    }
}

// A square perimeter in clockwise order. Each corner belongs to one side.
fn ring(radius: i32) -> impl Iterator<Item = Key> {
    (-radius..radius).flat_map(move |p| [[p, -radius], [radius, p], [-p, radius], [-radius, -p]])
}

impl Site {
    pub fn distance_squared(&self) -> i64 {
        let [x, _, z] = self.spawn;
        (x * x + z * z) as i64
    }
}

impl Generator {
    /// Largest centred square up to 25 blocks wide. Permit a few isolated
    /// trees around the clearing, but no water, cliffs or dense forest.
    fn building_plot(self, x: i32, z: i32, top: u8, biome: u8) -> (u8, u8, bool) {
        let (mut low, mut high, mut trees) = (top, top, 0);
        let mut rise = 0;
        for radius in 2..=12 {
            for [dx, dz] in ring(radius) {
                let col = self.column(x + dx, z + dz);
                low = low.min(col.top);
                high = high.max(col.top);
                trees += usize::from(col.object == Some(0));
                if low <= self.sea || high - low > 2 || trees > 3 || col.slope > 1 {
                    return ((radius * 2 - 1) as u8, rise, false);
                }
            }
            rise = high - low;
        }
        let plain = biome == 11
            && (self.version < 4 || rise == 0)
            && ring(32)
                .step_by(9)
                .all(|[a, b]| self.terrain_height(x + a, z + b) <= self.sea + 10);
        (25, rise, plain)
    }

    fn starting_areas(self, count: usize) -> Vec<Site> {
        let mut choices = Vec::new();
        if count == 0 {
            return choices;
        }
        let mut flat = 0;
        // Search outwards from the origin. Sample the water first so most
        // candidates are in walking distance of an actual shore. Check the
        // complete route and construction area only for promising sites.
        let stride = 16;
        // On larger maps search the same extent of the regional fields.
        // Use the full 24-step walking radius to make room for a level plot.
        let (offset, max_rise, limit) = if self.version >= 4 {
            (24, 0, (192. * self.scale.max(1.)) as i32)
        } else {
            (22, 2, 192)
        };
        'search: for radius in 1..=limit {
            for [a, b] in ring(radius) {
                let (u, v) = (stride * a, stride * b);
                let depth = self.sea.saturating_sub(self.terrain_height(u, v));
                if depth == 0 || depth > 9 {
                    continue;
                }
                for [i, k] in [[1, 0], [0, 1], [-1, 0], [0, -1]] {
                    let (x, z) = (u + i * offset, v + k * offset);
                    let height = self.terrain_height(x, z);
                    if height <= self.sea || height > self.sea + 7 {
                        continue;
                    }
                    if choices
                        .iter()
                        .any(|s: &Site| (s.spawn[0] - x as f64).hypot(s.spawn[2] - z as f64) < 96.)
                    {
                        continue;
                    }
                    if choices.len() >= count {
                        // Test the corners before the full 625 columns.
                        if self.column(x, z).biome != 11
                            || [-12, 12].into_iter().any(|dx| {
                                [-12, 12].into_iter().any(|dz| {
                                    let h = self.terrain_height(x + dx, z + dz);
                                    h <= self.sea || h.abs_diff(height) > max_rise
                                })
                            })
                        {
                            continue;
                        }
                    }
                    if let Some(site) = self.site(x, z) {
                        if site.plain {
                            flat += 1
                        } else if choices.len() >= count {
                            continue;
                        }
                        choices.push(site);
                        if choices.len() >= count && flat >= count.min(2) {
                            break 'search;
                        }
                    }
                }
            }
        }
        choices.sort_by_key(|s| {
            (
                !s.plain,
                std::cmp::Reverse(s.plot),
                s.rise,
                s.distance_squared(),
            )
        });
        choices.truncate(count);
        choices
    }
}
