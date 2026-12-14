use super::*;
use crate::{movement::Body, world::target::Hit};
use serde_json::json;
use std::collections::BTreeSet;

#[derive(Clone, PartialEq)]
pub struct ObjectHit {
    pub key: Key,
    pub id: String,
    pub part: i8,
}
pub struct Part {
    pub index: usize,
    pub number: i8,
    pub bounds: [f64; 5],
}

pub fn pos(obj: &Value) -> Position {
    std::array::from_fn(|i| obj["p"][i].as_f64().unwrap_or_default())
}
pub fn stage(s: &Value) -> usize {
    let ms = s["age"].as_u64().unwrap_or(u64::MAX);
    CATALOG
        .timing
        .tree_ms
        .iter()
        .filter(|&&threshold| ms >= threshold)
        .count()
}
pub fn log_point(obj: &Value, part: i8) -> Position {
    let s = &obj["state"];
    let size = s["size"].as_f64().unwrap_or(1.);
    let (sin, cos) = s["angle"].as_f64().unwrap_or(0.).sin_cos();
    let [x, y, z] = pos(obj);
    let spec = &CATALOG.shapes.log;
    let d = (spec.offset + (f64::from(part) + 0.5) * spec.length) * size;
    [
        x + d * cos,
        y + 0.52 * size + s["slope"].as_f64().unwrap_or(0.) * d,
        z + d * sin,
    ]
}

impl Chunk {
    /// All parts, including logs reaching into other chunks, belong to the root.
    pub fn rebuild_obstacles(&mut self) {
        self.parts.clear();
        self.obstacles.clear();
        self.growing = false;
        let shapes = &CATALOG.shapes;
        for (index, obj) in self.objects.iter().enumerate() {
            let s = &obj["state"];
            let [x, y, z] = pos(obj);
            let Some(kind) = obj["kind"].as_u64() else {
                continue;
            };
            let mut add = |bounds, number| {
                self.parts.push(Part {
                    index,
                    number,
                    bounds,
                });
                if kind == 0 {
                    self.obstacles.push(bounds)
                }
            };
            if kind != 0 {
                if let Some(dim) = shapes.objects.get(&kind.to_string()) {
                    let form = if kind == 6 {
                        s["form"].as_u64().unwrap_or(0) as usize % 3
                    } else {
                        0
                    };
                    add(
                        [x, y, z, dim[0], dim[form + 1]],
                        if kind == 8 {
                            -6
                        } else if kind == 6 {
                            -5
                        } else if kind >= 4 {
                            -4
                        } else {
                            -2
                        },
                    );
                }
                continue;
            }
            let size = s["size"].as_f64().unwrap_or(1.);
            if s["fallen"].as_f64().unwrap_or(0.) == 0. {
                let step = stage(s);
                self.growing |= step < 2;
                let [r, h] = shapes.tree[step];
                add([x, y, z, r * size, h * size], -1);
                continue;
            }
            if s["stump"] == true {
                add(
                    [x, y, z, shapes.stump[0] * size, shapes.stump[1] * size],
                    -3,
                )
            }
            let (sin, cos) = s["angle"].as_f64().unwrap_or(0.).sin_cos();
            let cuts = s["cuts"].as_u64().unwrap_or(0);
            for i in 0..shapes.log.segments as i8 {
                if cuts & (1 << i) != 0 {
                    continue;
                }
                let [a, b, c] = log_point(obj, i);
                for mark in &shapes.log.centers {
                    add(
                        [
                            a + cos * mark * size,
                            b - 0.43 * size,
                            c + sin * mark * size,
                            shapes.log.part[0] * size,
                            shapes.log.part[1] * size,
                        ],
                        i,
                    )
                }
            }
        }
    }
}

fn cylinder(o: Position, v: Position, [x, y, z, r, h]: [f64; 5]) -> Option<f64> {
    let a = v[0] * v[0] + v[2] * v[2] + 1e-12;
    let b = (x - o[0]) * v[0] + (z - o[2]) * v[2];
    let c = (x - o[0]).powi(2) + (z - o[2]).powi(2) - r * r;
    let disc = b * b - a * c;
    if disc < 0. {
        return None;
    }
    let q = disc.sqrt();
    let dy = if v[1] == 0. { 1e-12 } else { v[1] };
    let lo = (y - o[1]) / dy;
    let hi = (y + h - o[1]) / dy;
    let d = ((b - q) / a).max(0.).max(lo.min(hi));
    (d <= ((b + q) / a).min(lo.max(hi))).then_some(d)
}

impl World {
    pub fn target(&self, body: &Body) -> Option<Hit> {
        let o = body.eye();
        let v = body.look();
        let block = target::trace(self, body);
        let mut best = block.as_ref().map_or(CATALOG.shapes.player.reach, |b| b.1);
        let mut hit = block.map(|b| b.0);
        let [cx, cz] = stream::center(o);
        for x in cx - 2..=cx + 2 {
            for z in cz - 2..=cz + 2 {
                let key = [x, z];
                let Some(chunk) = self.chunks.get(&key) else {
                    continue;
                };
                for part in &chunk.parts {
                    let Some(d) = cylinder(o, v, part.bounds) else {
                        continue;
                    };
                    if d >= best {
                        continue;
                    }
                    let obj = &chunk.objects[part.index];
                    let cell = pos(obj).map(|p| p.floor() as i32);
                    let Some(id) = obj["id"].as_str() else {
                        continue;
                    };
                    hit = Some(Hit {
                        cell,
                        before: cell,
                        block: 0,
                        object: Some(ObjectHit {
                            key,
                            id: id.into(),
                            part: part.number,
                        }),
                    });
                    best = d;
                }
            }
        }
        hit
    }

    pub fn object(&self, target: &ObjectHit) -> Option<&Value> {
        self.chunks
            .get(&target.key)?
            .objects
            .iter()
            .find(|obj| obj["id"] == target.id)
    }

    pub fn set_object(
        &mut self,
        key: Key,
        id: &str,
        value: Option<Value>,
        changes: &mut Vec<(Key, Value)>,
    ) {
        let chunk = self
            .chunks
            .get_mut(&key)
            .expect("Objekt ohne geladenen Ursprung");
        chunk.objects.retain(|v| v["id"] != id);
        if let Some(o) = &value {
            chunk.objects.push(o.clone())
        }
        chunk.rev += 1;
        chunk.rebuild_obstacles();
        if let Some(s) = &mut self.stream {
            s.dirty.objects.insert((key, id.into()), value.clone());
            s.dirty.revisions.insert(key, chunk.rev);
        }
        changes.push((
            key,
            json!({"t":"object","world":self.id,"at":key,"id":id,"rev":chunk.rev,"value":value}),
        ));
    }

    /// The nine simulation chunks are shared by all nearby players. Extra terrain
    /// requested for rendering never contributes to growth.
    pub fn grow(
        &mut self,
        players: impl Iterator<Item = Position>,
        changes: &mut Vec<(Key, Value)>,
    ) {
        let mut live = BTreeSet::new();
        for p in players {
            let [x, z] = stream::center(p);
            for i in x - 1..=x + 1 {
                for j in z - 1..=z + 1 {
                    live.insert([i, j]);
                }
            }
        }
        let max = CATALOG.timing.tree_ms[1];
        for key in live {
            let Some(c) = self.chunks.get_mut(&key).filter(|c| c.growing) else {
                continue;
            };
            let mut changed = false;
            for obj in &mut c.objects {
                if obj["kind"] != 0 {
                    continue;
                }
                let Some(ms) = obj["state"]["age"].as_u64().filter(|t| *t < max) else {
                    continue;
                };
                let old = stage(&obj["state"]);
                obj["state"]["age"] = json!((ms + CATALOG.timing.step_ms).min(max));
                let id = obj["id"].as_str().unwrap();
                if old != stage(&obj["state"]) {
                    c.rev += 1;
                    changed = true;
                    changes.push((key,json!({"t":"object","world":self.id,"at":key,"id":id,"rev":c.rev,"value":obj})));
                }
                if let Some(s) = &mut self.stream {
                    s.dirty.objects.insert((key, id.into()), Some(obj.clone()));
                    s.dirty.revisions.insert(key, c.rev);
                }
            }
            if changed {
                c.rebuild_obstacles()
            }
        }
    }
}
