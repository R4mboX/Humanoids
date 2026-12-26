//! Ship coordinates are relative to the integer centre of the landing pad.
use super::{Cell, Position};
use crate::CATALOG;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Ship {
    pub at: Cell,
    pub damaged: bool,
    pub engines: bool,
    pub closed: bool,
}

impl Ship {
    pub fn point(&self, [x, y, z]: Position) -> Position {
        let [a, b, c] = self.at.map(f64::from);
        [a + x, b + y, c + z]
    }

    pub fn footing(&self, x: f64, z: f64, low: f64, high: f64, r: f64) -> f64 {
        let [a, b, c] = self.at.map(f64::from);
        let (x, z) = (x - a, z - c);
        let mut top = f64::NEG_INFINITY;
        if x.abs() <= 5. + r && z.abs() <= 5. + r && high > b && low < b + 5. {
            for &[u, v, w, i, j, k] in &CATALOG.shapes.ship {
                if x + r > u && x - r < i && z + r > w && z - r < k && low < b + j && high > b + v {
                    top = top.max(b + j);
                }
            }
        }
        top
    }
}
