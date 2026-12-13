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
                    return Some(Site {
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
