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
    pub(super) fn coal(self, at: Key, blocks: &mut [u16]) {
        let w = CATALOG.world.width as i32;
        let height = CATALOG.world.height as i32;
        let range = |n: i32| (n * w - 2).div_euclid(SPACING)..=(n * w + w + 1).div_euclid(SPACING);
        let mut scratch = vec![0; blocks.len()];
        let rock = CATALOG.ids["rock"];
        let ore = CATALOG.ids["coal_ore"];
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
                    if r(0) >= CHANCE {
                        continue;
                    }
                    let start: Cell = std::array::from_fn(|i| {
                        [gx, gy, gz][i] * SPACING + (r(i as u64 + 1) * f64::from(SPACING)) as i32
                    });
                    if start[0] < at[0] * w - 2
                        || start[0] >= (at[0] + 1) * w + 2
                        || start[2] < at[1] * w - 2
                        || start[2] >= (at[1] + 1) * w + 2
                        || !is_rock(start)
                    {
                        continue;
                    }
                    let size = MIN_SIZE + (r(4) * (MAX_SIZE - MIN_SIZE + 1) as f64) as usize;
                    let mut vein = vec![start];
                    for i in 0..size as u64 * 5 {
                        let parent = vein[(r(5 + i * 2) * vein.len() as f64) as usize];
                        let step = FACES[(r(6 + i * 2) * 6.) as usize];
                        let next: Cell = std::array::from_fn(|j| parent[j] + step[j]);
                        if (0..3).any(|j| next[j].abs_diff(start[j]) > 2)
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
                        found.extend(vein);
                    }
                }
            }
        }
        for p in found {
            if let Some((key, index)) = address(p)
                && key == at
            {
                blocks[index] = ore;
            }
        }
    }
}
