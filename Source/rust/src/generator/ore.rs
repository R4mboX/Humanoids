//! Each grid cell may seed one vein. Both sides of a chunk boundary replay
//! the same short walk through unedited rock before clipping to the chunk.
use super::*;
use crate::world::{Cell, address};

const SPACING: i32 = 10;
const CHANCE: f64 = 0.42;
const MIN_SIZE: usize = 3;
const MAX_SIZE: usize = 8;
const FACES: [Cell; 6] = [
    [0, -1, 0],
    [1, 0, 0],
    [-1, 0, 0],
    [0, 0, 1],
    [0, 0, -1],
    [0, 1, 0],
];

impl Generator {
    fn vein_seed(self, [gx, gy, gz]: Cell) -> (f64, Cell) {
        let r = |k| self.random(gx, gz, 1000 + gy as u64 * 256 + k);
        (
            r(0u64),
            std::array::from_fn(|i| {
                [gx, gy, gz][i] * SPACING + (r(i as u64 + 1) * f64::from(SPACING)) as i32
            }),
        )
    }

    fn mineral(self, chance: f64, y: i32) -> Option<u16> {
        if chance < CHANCE {
            return Some(CATALOG.ids["coal_ore"]);
        }
        if self.version < 11 || y < 2 {
            return None;
        }
        let copper = if y >= 10 { 0.24 } else { 0.11 };
        let iron = if y <= 18 { 0.22 } else { 0.10 };
        if chance < CHANCE + copper {
            return Some(CATALOG.ids["copper_ore"]);
        }
        if chance < CHANCE + copper + iron {
            return Some(CATALOG.ids["iron_ore"]);
        }
        if self.version >= 12 && y < i32::from(self.sea) {
            return Some(CATALOG.ids["dolomite"]);
        }
        None
    }

    pub(super) fn veins(self, at: Key, blocks: &mut [u16]) {
        let w = CATALOG.world.width as i32;
        let height = CATALOG.world.height as i32;
        let range = |n: i32| (n * w - 2).div_euclid(SPACING)..=(n * w + w + 1).div_euclid(SPACING);
        let mut scratch = vec![0; blocks.len()];
        let rock = CATALOG.ids["rock"];
        let coal = CATALOG.ids["coal_ore"];
        let mut is_rock = |p: Cell| {
            let Some((key, index)) = address(p) else {
                return false;
            };
            if key == at {
                return blocks[index] == rock;
            }
            let [x, y, z] = p;
            let col = self.column(x, z);
            if y > i32::from(col.top) {
                return false;
            }
            self.fill_column(x, z, col, &mut scratch);
            scratch[y as usize * CATALOG.world.width.pow(2)] == rock
        };
        let mut found = Vec::new();
        for gx in range(at[0]) {
            for gz in range(at[1]) {
                for gy in 0..=(height - 1) / SPACING {
                    let r = |k: u64| self.random(gx, gz, 1000 + gy as u64 * 256 + k);
                    let grid = [gx, gy, gz];
                    let (chance, start) = self.vein_seed(grid);
                    let Some(ore) = self.mineral(chance, start[1]) else {
                        continue;
                    };
                    if start[0] < at[0] * w - 2
                        || start[0] >= (at[0] + 1) * w + 2
                        || start[2] < at[1] * w - 2
                        || start[2] >= (at[1] + 1) * w + 2
                        || !is_rock(start)
                    {
                        continue;
                    }
                    // Preserve historical coal walks. Other veins stay inside their
                    // own grid cell and avoid the reach of nearby coal starts.
                    let mut reserved = Vec::new();
                    if ore != coal {
                        let span =
                            |n: i32| (n - 4).div_euclid(SPACING)..=(n + 4).div_euclid(SPACING);
                        for x in span(start[0]) {
                            for y in span(start[1]).filter(|y| *y >= 0) {
                                for z in span(start[2]) {
                                    let (chance, center) = self.vein_seed([x, y, z]);
                                    if chance < CHANCE {
                                        reserved.push(center);
                                    }
                                }
                            }
                        }
                    }
                    let blocked = |p: Cell| {
                        ore != coal
                            && (p.map(|n| n.div_euclid(SPACING)) != grid
                                || reserved
                                    .iter()
                                    .any(|c| (0..3).all(|j| p[j].abs_diff(c[j]) <= 2)))
                    };
                    if blocked(start) {
                        continue;
                    }
                    let size = MIN_SIZE + (r(4) * (MAX_SIZE - MIN_SIZE + 1) as f64) as usize;
                    let mut vein = vec![start];
                    for i in 0..size as u64 * 5 {
                        let parent = vein[(r(5 + i * 2) * vein.len() as f64) as usize];
                        let step = FACES[(r(6 + i * 2) * 6.) as usize];
                        let next: Cell = std::array::from_fn(|j| parent[j] + step[j]);
                        if (0..3).any(|j| next[j].abs_diff(start[j]) > 2)
                            || blocked(next)
                            || vein.contains(&next)
                            || !is_rock(next)
                        {
                            continue;
                        }
                        vein.push(next);
                        if vein.len() == size {
                            break;
                        }
                    }
                    if vein.len() >= MIN_SIZE {
                        found.extend(vein.into_iter().map(|p| (p, ore)));
                    }
                }
            }
        }
        for (p, ore) in found {
            if let Some((key, index)) = address(p)
                && key == at
            {
                blocks[index] = ore;
            }
        }
    }
}
