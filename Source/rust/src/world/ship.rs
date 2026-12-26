//! Ship coordinates are relative to the integer centre of the landing pad.
use super::{Cell, Position};
use crate::CATALOG;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Ship {
    pub at: Cell,
    pub name: String,
    pub yaw: u8,
    pub damaged: bool,
    pub engines: bool,
    pub closed: bool,
}

impl Ship {
    pub fn pod(&self) -> Position {
        let [_, floor, rear, _, _, front] = CATALOG.shapes.pod_door;
        self.point([-2.6, floor, (rear + front) / 2.])
    }

    fn bounds(&self) -> impl Iterator<Item = &[f64; 6]> {
        CATALOG
            .shapes
            .ship
            .iter()
            .chain([&CATALOG.shapes.terminal])
            .chain(self.closed.then_some(&CATALOG.shapes.pod_door))
    }

    pub fn point(&self, [x, y, z]: Position) -> Position {
        let [a, b, c] = self.at.map(f64::from);
        [a + x, b + y, c + z]
    }

    pub fn footing(&self, x: f64, z: f64, low: f64, high: f64, r: f64) -> f64 {
        let [a, b, c] = self.at.map(f64::from);
        let (x, z) = (x - a, z - c);
        let mut top = f64::NEG_INFINITY;
        if x.abs() <= 5. + r && z.abs() <= 5. + r && high > b && low < b + 5. {
            for &[u, v, w, i, j, k] in self.bounds() {
                if x + r > u && x - r < i && z + r > w && z - r < k && low < b + j && high > b + v {
                    top = top.max(b + j);
                }
            }
        }
        top
    }
}

impl Ship {
    pub fn reserved(&self, [x, y, z]: Cell) -> bool {
        let [a, b, c] = self.at;
        (a - 5..a + 5).contains(&x) && (b..b + 5).contains(&y) && (c - 5..c + 5).contains(&z)
    }

    pub fn sees_terminal(&self, origin: Position, v: Position) -> bool {
        let [x, y, z] = self.at.map(f64::from);
        let [_, bottom, rear, front, top, end] = CATALOG.shapes.terminal;
        if v[0] >= -1e-8 {
            return false;
        }
        let d = (x + front - origin[0]) / v[0];
        (0.001..CATALOG.shapes.player.reach).contains(&d)
            && (bottom..=top).contains(&(origin[1] - y + d * v[1]))
            && (rear..=end).contains(&(origin[2] - z + d * v[2]))
            && !self.blocks_ray(origin, v, d - 0.0001)
    }

    pub fn blocks_ray(&self, origin: Position, v: Position, length: f64) -> bool {
        let o: Position = std::array::from_fn(|i| origin[i] - f64::from(self.at[i]));
        if o[0].abs() > length + 5. || o[2].abs() > length + 5. {
            return false;
        }
        self.bounds().any(|bounds| {
            let (mut lo, mut hi) = (0f64, length);
            for i in 0..3 {
                if v[i].abs() < 1e-10 {
                    if o[i] < bounds[i] || o[i] > bounds[i + 3] {
                        return false;
                    }
                } else {
                    let a = (bounds[i] - o[i]) / v[i];
                    let b = (bounds[i + 3] - o[i]) / v[i];
                    lo = lo.max(a.min(b));
                    hi = hi.min(a.max(b));
                }
            }
            lo < hi
        })
    }
}
