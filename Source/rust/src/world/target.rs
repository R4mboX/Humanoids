//! Step to the next grid plane. Crossing one axis at a time also disambiguates edges.
use super::*;
use crate::movement::Body;

#[derive(Clone, PartialEq)]
pub struct Hit {
    pub cell: Cell,
    pub before: Cell,
    pub block: u16,
    pub object: Option<grove::ObjectHit>,
}

pub fn trace(world: &World, body: &Body) -> Option<(Hit, f64)> {
    let o = body.eye();
    let v = body.look();
    let mut c = o.map(|a| a.floor() as i32);
    let mut before = c;
    let mut t = 0.;
    let reach = CATALOG.shapes.player.reach;
    while t < reach {
        let id = if c[1] >= CATALOG.world.height as i32 {
            0
        } else {
            world.get(c)?
        };
        if id != 0 && id != CATALOG.ids["water"] {
            return Some((
                Hit {
                    cell: c,
                    before,
                    block: id,
                    object: None,
                },
                t,
            ));
        }
        let mut axis = 0;
        let mut next = f64::INFINITY;
        for i in 0..3 {
            if v[i].abs() < 1e-10 {
                continue;
            }
            let d = (f64::from(c[i] + i32::from(v[i] > 0.)) - o[i]) / v[i];
            if d < next {
                next = d;
                axis = i
            }
        }
        before = c;
        c[axis] += if v[axis] > 0. { 1 } else { -1 };
        t = next;
    }
    None
}

pub fn touches(p: Position, c: Cell) -> bool {
    let s = &CATALOG.shapes.player;
    let [x, y, z] = c.map(f64::from);
    (p[0] - x - 0.5).abs() < s.radius + 0.5
        && (p[2] - z - 0.5).abs() < s.radius + 0.5
        && p[1] < y + 1.
        && p[1] + s.height > y
}

impl World {
    pub fn occupied(&self, c: Cell) -> bool {
        if self.ships.values().any(|s| s.reserved(c)) {
            return true;
        }
        let [x, y, z] = c.map(f64::from);
        let [cx, cz] = stream::center([x, y, z]);
        for i in cx - 1..=cx + 1 {
            for j in cz - 1..=cz + 1 {
                let Some(chunk) = self.chunks.get(&[i, j]) else {
                    continue;
                };
                for &[ox, oy, oz, r, h] in &chunk.obstacles {
                    let dx = (ox - x - 0.5).abs() - 0.5;
                    let dz = (oz - z - 0.5).abs() - 0.5;
                    if oy < y + 1. && oy + h > y && dx.max(0.).hypot(dz.max(0.)) < r {
                        return true;
                    }
                }
                for obj in &chunk.objects {
                    if obj["kind"] == 0 {
                        continue;
                    }
                    if let Ok([a, b, d]) = serde_json::from_value::<Position>(obj["p"].clone())
                        && [a, b, d].map(|n| n.floor() as i32) == c
                    {
                        return true;
                    }
                }
            }
        }
        false
    }
}
