use super::*;
use crate::{
    storage::Stack,
    world::{
        Position,
        grove::{self, ObjectHit},
        stream,
        target::{Hit, touches},
    },
};
use uuid::Uuid;
const GONE: &str = "Dieses Objekt ist nicht mehr da.";

pub(super) fn random() -> f64 {
    f64::from(getrandom::u32().expect("Zufallsquelle")) / 4294967296.
}

impl Player {
    pub(super) fn collect_object(&mut self, t: &mut Turn, a: &Value) -> Result<(), &'static str> {
        if self.state.inv_rev != a["rev"] {
            return Err("Inventar wurde inzwischen geändert.");
        }
        let obj = self
            .aimed(t.world)
            .and_then(|h| h.object)
            .filter(|o| matches!(o.part, -6 | -5 | -2) && a["target"] == o.id)
            .ok_or("Kein Sammelobjekt in Reichweite.")?;
        let stack = if obj.part == -6 {
            Stack {
                id: CATALOG.ids["torch"],
                n: 1,
            }
        } else if obj.part == -5 {
            Stack {
                id: CATALOG.ids["rubble"],
                n: 1,
            }
        } else {
            let kind = t.world.object(&obj).ok_or(GONE)?["kind"]
                .as_u64()
                .ok_or(GONE)?;
            let (base, range) = match kind {
                1 => (1, 2.),
                2 => (3, 3.),
                3 => (2, 2.),
                _ => return Err(GONE),
            };
            Stack {
                id: CATALOG.ids["wood"],
                n: base + (random() * range) as u16,
            }
        };
        if !self.state.give(stack) {
            return Err("Inventar voll.");
        }
        t.world.set_object(obj.key, &obj.id, None, &mut t.changes);
        self.state.inv_rev += 1;
        Ok(())
    }

    pub(super) fn harvest(&mut self, t: &mut Turn, a: &Value) -> Result<(), &'static str> {
        if self.state.inv_rev != a["rev"] {
            return Err("Inventar wurde inzwischen geändert.");
        }
        let target = self
            .aimed(t.world)
            .and_then(|h| h.object)
            .filter(|o| o.part == -4 && o.id == a["target"])
            .ok_or("Keine Pflanze in Reichweite.")?;
        let mut obj = t.world.object(&target).ok_or(GONE)?.clone();
        let crop = CATALOG
            .crops
            .iter()
            .find(|c| c.kind == obj["kind"])
            .ok_or(GONE)?;
        let state = &mut obj["state"];
        if state["ripeAt"].as_i64().unwrap_or(0) > t.now {
            return Err("Noch nicht reif.");
        }
        let flax = crop.fruit == CATALOG.ids["flax"];
        let seed = flax && random() < CATALOG.seed_chance["flax"];
        let original = seed.then(|| self.state.slots.clone());
        if !self.state.give(Stack {
            id: crop.fruit,
            n: crop.count,
        }) {
            return Err("Kein Platz für die Ernte.");
        }
        if let Some(slots) = original
            && !self.state.give(Stack {
                id: crop.seed,
                n: 1,
            })
        {
            self.state.slots = slots;
            return Err("Kein Platz für Flachs und Samen.");
        }
        let remaining = if flax {
            None
        } else {
            state.as_object_mut().unwrap().remove("planted");
            state["ripeAt"] = json!(t.now + CATALOG.timing.regrow_ms);
            Some(obj)
        };
        t.world
            .set_object(target.key, &target.id, remaining, &mut t.changes);
        self.state.inv_rev += 1;
        Ok(())
    }

    pub(super) fn plant(&mut self, t: &mut Turn, hit: Hit, kind: u8) -> Result<(), &'static str> {
        let [x, y, z] = hit.before;
        if ![CATALOG.ids["grass"], CATALOG.ids["soil"]].contains(&hit.block)
            || hit.cell != [x, y - 1, z]
        {
            return Err("Pflanze auf der freien Oberseite eines Erd- oder Grasblocks.");
        }
        let p = [f64::from(x) + 0.5, f64::from(y), f64::from(z) + 0.5];
        let key = stream::center(p);
        let spawn = t.world.spawn;
        let tree = kind == 0;
        if tree && (p[0] - spawn[0]).hypot(p[2] - spawn[2]) < 3. {
            return Err("Zu nah am Einstieg.");
        }
        if (0..if tree { 15 } else { 1 }).any(|h| t.world.get([x, y + h, z]) != Some(0))
            || t.positions.iter().any(|&v| touches(v, hit.before))
            || t.world.occupied(hit.before)
        {
            return Err("Kein Platz zum Wachsen.");
        }
        for i in key[0] - 1..=key[0] + 1 {
            for j in key[1] - 1..=key[1] + 1 {
                let Some(chunk) = t.world.chunks.get(&[i, j]) else {
                    continue;
                };
                for object in &chunk.objects {
                    let [a, _, c] = grove::pos(object);
                    if (a - p[0]).hypot(c - p[2]) < if tree { 3. } else { 1. } {
                        return Err("Hier wächst schon etwas.");
                    }
                }
            }
        }
        let id = Uuid::new_v4().to_string();
        let state = if tree && self.state.hand() == CATALOG.ids["spruce_seed"] {
            let form = t
                .world
                .rivers
                .and_then(|g| g.spruce_site(x, z, g.column(x, z).biome))
                .map_or_else(|| (random() * 3.) as u8, |(form, _)| form);
            json!({"spruce":true,"age":0,"form":form,"size":0.8+random()*0.33,"angle":random()*std::f64::consts::TAU})
        } else if tree {
            json!({"age":0,"form":(random()*6.) as u8,"size":0.8+random()*0.33,"angle":random()*std::f64::consts::TAU})
        } else {
            json!({"angle":random()*std::f64::consts::TAU,"form":0,"size":1.0,
                    "planted":t.now,"ripeAt":t.now+CATALOG.timing.regrow_ms})
        };
        t.world.set_object(
            key,
            &id,
            Some(json!({"id":id,"kind":kind,"p":p,"state":state})),
            &mut t.changes,
        );
        self.state.take(self.state.selected.into(), 1);
        self.state.inv_rev += 1;
        Ok(())
    }

    pub(super) fn cutting_hits(
        &mut self,
        t: &Turn,
        o: &ObjectHit,
        tool: u16,
    ) -> Result<u16, &'static str> {
        let obj = t.world.object(o).ok_or(GONE)?;
        let s = &obj["state"];
        let tool = crate::items::item(tool)
            .and_then(|i| i.tool_base)
            .unwrap_or(tool);
        match o.part {
            -6 | -5 | -2 => Err("Zum Aufheben die Benutzen-Taste drücken."),
            -4 if tool == CATALOG.ids["sword"] => Ok(CATALOG.cut_hits["shrub"]),
            -4 => Err("Zum Entfernen brauchst du ein Schwert."),
            -1 if grove::stage(s) < 2 => Err("Der Baum wächst noch."),
            _ if tool != CATALOG.ids["axe"] => {
                if tool == 0 {
                    self.injure(t.now)
                }
                Err("Für den Stamm brauchst du eine Axt.")
            }
            -1 => Ok(CATALOG.cut_hits["tree"]),
            -3 => Ok(CATALOG.cut_hits["stump"]),
            _ if t.now - s["fallen"].as_i64().unwrap_or(0) < 1550 => Err("Der Stamm fällt noch."),
            _ => Ok(CATALOG.cut_hits["segment"]),
        }
    }

    pub(super) fn cut(&mut self, t: &mut Turn, o: &ObjectHit) -> Result<(), &'static str> {
        let mut obj = t.world.object(o).ok_or(GONE)?.clone();
        let [x, y, z] = grove::pos(&obj);
        let mut keep = true;
        match o.part {
            -4 => {
                if random() < CATALOG.seed_chance["shrub"] {
                    let crop = CATALOG
                        .crops
                        .iter()
                        .find(|c| c.kind == obj["kind"])
                        .ok_or(GONE)?;
                    t.world.spawn_drop(
                        t.drops,
                        [x, y + 0.4, z],
                        Stack {
                            id: crop.seed,
                            n: 1,
                        },
                        t.now,
                    );
                }
                keep = false;
            }
            -1 => {
                let (angle, slope) =
                    fall(t, &obj, self.body.p).ok_or("Der Baum hat keinen Platz zum Fallen.")?;
                let s = &mut obj["state"];
                s["fallen"] = json!(t.now);
                s["stump"] = json!(true);
                s["standingAngle"] = json!(s["angle"].as_f64().unwrap_or(0.));
                s["angle"] = json!(angle);
                s["slope"] = json!(slope);
                s["cuts"] = json!(0);
                if random() < CATALOG.seed_chance["tree"] {
                    t.world.spawn_drop(
                        t.drops,
                        [x, y + 1., z],
                        Stack {
                            id: CATALOG.ids[if s["spruce"] == true {
                                "spruce_seed"
                            } else {
                                "beech_seed"
                            }],
                            n: 1,
                        },
                        t.now,
                    );
                }
            }
            -3 if obj["state"]["stump"] == true => obj["state"]["stump"] = json!(false),
            i if (0..CATALOG.shapes.log.segments as i8).contains(&i) => {
                let cuts = obj["state"]["cuts"].as_u64().unwrap_or(0);
                if cuts & (1 << i) != 0 {
                    return Err(GONE);
                }
                obj["state"]["cuts"] = json!(cuts | (1 << i));
                if self.state.level() == 0 {
                    self.state.xp += 1;
                    self.state.inv_rev += 1;
                }
                t.world.spawn_drop(
                    t.drops,
                    grove::log_point(&obj, i),
                    Stack {
                        id: CATALOG.ids["log"],
                        n: 1,
                    },
                    t.now,
                );
            }
            _ => return Err(GONE),
        }
        if obj["state"]["stump"] == false
            && obj["state"]["cuts"] == (1_u64 << CATALOG.shapes.log.segments) - 1
        {
            keep = false
        }
        t.world
            .set_object(o.key, &o.id, keep.then_some(obj), &mut t.changes);
        Ok(())
    }
}

/// Prefer the direction away from the cutter. Sample the full trunk against the
/// terrain. A steep slope or a collision with a standing tree rules it out.
fn fall(t: &Turn, obj: &Value, player: Position) -> Option<(f64, f64)> {
    let [x, y, z] = grove::pos(obj);
    let direction = (z - player[2]).atan2(x - player[0]);
    let size = obj["state"]["size"].as_f64().unwrap_or(1.);
    let log = &CATALOG.shapes.log;
    let length = (log.offset + log.length * f64::from(log.segments)) * size;
    let mut best = f64::INFINITY;
    let mut result = None;
    'direction: for offset in [
        0.,
        0.5,
        -0.5,
        1.,
        -1.,
        1.57,
        -1.57,
        2.4,
        -2.4,
        std::f64::consts::PI,
    ] {
        let angle = direction + offset;
        let (sin, cos) = angle.sin_cos();
        let mut slope = -0.55_f64;
        let mut r = log.offset * size;
        while r <= length {
            let (a, c) = (x + r * cos, z + r * sin);
            let mut height = y as i32 + 5;
            while height > y as i32 - 8 {
                let Some(id) = t
                    .world
                    .get([a.floor() as i32, height - 1, c.floor() as i32])
                else {
                    continue 'direction;
                };
                if id != 0 && id != CATALOG.ids["water"] {
                    break;
                }
                height -= 1;
            }
            slope = slope.max((f64::from(height) - y) / r);
            if slope > 0.8 {
                continue 'direction;
            }
            r += 0.4;
        }
        let cost = offset.abs() + slope.abs() * 4.;
        if cost >= best {
            continue;
        }
        let mut r = 1.3;
        let [cx, cz] = stream::center([x, y, z]);
        while r <= length {
            let [a, b, c] = [x + r * cos, y + slope * r, z + r * sin];
            if t.positions
                .iter()
                .any(|p| (a - p[0]).hypot(c - p[2]) < 0.9 && p[1] < b + 1. && p[1] + 1.8 > b)
            {
                continue 'direction;
            }
            for i in cx - 1..=cx + 1 {
                for j in cz - 1..=cz + 1 {
                    if let Some(chunk) = t.world.chunks.get(&[i, j])
                        && chunk.obstacles.iter().any(|&[u, v, w, radius, h]| {
                            (a - u).hypot(c - w) < radius + 0.48 && v < b + 1. && v + h > b
                        })
                    {
                        continue 'direction;
                    }
                }
            }
            r += 0.4;
        }
        best = cost;
        result = Some((angle, slope));
    }
    result
}
