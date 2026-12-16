use super::*;
use crate::{
    crafting::{self, Bench},
    storage::Stack,
    world::{
        address,
        grove::pos,
        target::{Hit, touches},
    },
};
const RANGE: &str = "Die Station ist außer Reichweite.";
const PLACE: &str = "Die Werkbank benötigt zwei freie Plätze mit festem Boden.";

impl World {
    fn record_bench(&mut self, id: &str) {
        if let Some(s) = &mut self.stream {
            s.dirty
                .benches
                .insert(id.into(), self.workshops.all.get(id).cloned());
        }
    }

    pub(super) fn production(&mut self, now: i64) -> bool {
        let mut changed = false;
        for (id, b) in &mut self.workshops.all {
            if b.fire
                .as_mut()
                .is_some_and(|f| f.advance(&mut b.output, now))
                || b.kiln
                    .as_mut()
                    .is_some_and(|k| k.due > 0 && k.advance(&mut b.input, &mut b.output, now))
                || crafting::complete(&mut b.jobs, &mut b.output, now, crate::items::deposit)
            {
                b.rev += 1;
                if let Some(stream) = &mut self.stream {
                    stream.dirty.benches.insert(id.clone(), Some(b.clone()));
                }
                changed = true;
            }
        }
        changed
    }

    fn bench_space(&self, [x, y, z]: Cell) -> bool {
        if self.get([x, y, z]) != Some(0)
            || self.get([x, y + 1, z]) != Some(0)
            || !self.get([x, y - 1, z]).is_some_and(|id| {
                id != 0 && id != CATALOG.ids["water"] && id != CATALOG.ids["workbench"]
            })
            || self.occupied([x, y, z])
        {
            return false;
        }
        let (cx, cz) = (x.div_euclid(16), z.div_euclid(16));
        for a in cx - 1..=cx + 1 {
            for b in cz - 1..=cz + 1 {
                let Some(chunk) = self.chunks.get(&[a, b]) else {
                    continue;
                };
                for item in &chunk.objects {
                    if item["kind"] == 7 {
                        continue;
                    }
                    let [u, v, w] = pos(item);
                    if (u - f64::from(x) - 0.5).abs() < 1.4
                        && (w - f64::from(z) - 0.5).abs() < 1.4
                        && (v - f64::from(y)).abs() < 1.
                    {
                        return false;
                    }
                }
            }
        }
        true
    }
}

impl Turn<'_> {
    fn halves(&mut self, b: &Bench, remove: bool) {
        for (side, cell) in b.footprint().into_iter().enumerate() {
            let [x, y, z] = cell.map(f64::from);
            let id = format!("{}-{side}", b.id);
            let data = (!remove).then(|| {
                json!({"id":id,"kind":7,"p":[x+0.5,y,z+0.5],
                "state":{"bench":b.id,"mason":b.mason,"kiln_until":b.kiln.as_ref().map(|k|k.until(&b.input,&b.output)),"fire_until":b.fire.as_ref().map(|f|f.until(&b.output)),"side":side,"turn":b.turn,"size":1,"angle":0,"form":0}})
            });
            self.world
                .set_object(address(cell).unwrap().0, &id, data, &mut self.changes);
            self.world.flow.wake(cell);
        }
        self.world.record_bench(&b.id);
    }

    pub(super) fn remove_bench(&mut self, cell: Cell) -> Result<(), &'static str> {
        let id = self.world.workshops.cells.get(&cell).ok_or(RANGE)?.clone();
        let b = &self.world.workshops.all[&id];
        if let Some(f) = &b.fire
            && (f.due > 0 || f.left != 180_000)
        {
            return Err("Lass das angebrochene Holz zuerst vollständig abbrennen.");
        }
        if !b.empty() {
            return Err("Leere zuerst die Station und warte laufende Vorgänge ab.");
        }
        if b.footprint().iter().any(|&c| self.world.get(c).is_none()) {
            return Err(RANGE);
        }
        let bench = self.world.workshops.all.remove(&id).unwrap();
        for c in bench.footprint() {
            self.world.workshops.cells.remove(&c);
        }
        self.halves(&bench, true);
        let [x, y, z] = cell.map(f64::from);
        let item = if let Some(f) = bench.fire {
            if f.wood > 0 {
                self.world.spawn_drop(
                    self.drops,
                    [x + 0.5, y + 0.45, z + 0.5],
                    Stack {
                        id: CATALOG.ids["wood"],
                        n: f.wood,
                    },
                    self.now,
                );
            }
            CATALOG.ids["hearth"]
        } else if bench.kiln.is_some() {
            CATALOG.ids["kiln"]
        } else {
            if bench.mason {
                CATALOG.ids["mason"]
            } else {
                CATALOG.ids["workbench"]
            }
        };
        self.world.spawn_drop(
            self.drops,
            [x + 0.5, y + 0.45, z + 0.5],
            Stack { id: item, n: 1 },
            self.now,
        );
        Ok(())
    }
}

impl Player {
    pub(super) fn place_bench(
        &mut self,
        t: &mut Turn,
        hit: Hit,
        turn: usize,
    ) -> Result<(), &'static str> {
        let hand = self.state.hand();
        let kiln = hand == CATALOG.ids["kiln"];
        let mason = hand == CATALOG.ids["mason"];
        let fire = !mason && !kiln && hand != CATALOG.ids["workbench"];
        let place = if mason {
            "Der Steinmetztisch braucht zwei freie Felder mit festem Boden."
        } else if kiln {
            "Der Brennofen braucht festen Boden."
        } else if fire {
            "Das Lagerfeuer braucht freien Platz auf festem Boden."
        } else {
            PLACE
        };
        if hit.before[1] != hit.cell[1] + 1 {
            return Err(place);
        }
        let bench = if mason {
            Bench::mason(hit.before, turn)
        } else if kiln {
            Bench::kiln(hit.before, turn)
        } else if fire {
            Bench::campfire(hit.before, hand == CATALOG.ids["campfire"])
        } else {
            Bench::new(hit.before, turn)
        };
        let eye = self.body.eye();
        for c in bench.footprint() {
            let d2 = (0..3)
                .map(|i| {
                    ((eye[i] - f64::from(c[i]) - 0.5).abs() - 0.5)
                        .max(0.)
                        .powi(2)
                })
                .sum::<f64>();
            if d2 > CATALOG.shapes.player.reach.powi(2)
                || !address(c).is_some_and(|(k, _)| self.known.contains_key(&k))
                || !t.world.bench_space(c)
                || t.positions.iter().any(|p| touches(*p, c))
            {
                return Err(place);
            }
        }
        t.world.workshops.insert(bench.clone());
        t.halves(&bench, false);
        self.state.take(self.state.selected.into(), 1);
        self.state.inv_rev += 1;
        Ok(())
    }

    fn looking_at(&self, world: &World, id: &str) -> bool {
        let Some(hit) = world.target(&self.body) else {
            return false;
        };
        hit.block == CATALOG.ids["workbench"]
            && address(hit.cell).is_some_and(|(k, _)| self.known.contains_key(&k))
            && world
                .workshops
                .cells
                .get(&hit.cell)
                .is_some_and(|v| v == id)
    }

    pub(super) fn bench_update(&mut self, world: &World, now: i64) {
        let Some((id, last)) = &self.bench else {
            return;
        };
        if let Some(b) = world.workshops.all.get(id)
            && self.looking_at(world, id)
        {
            if b.rev != *last {
                self.peer.send(json!({"t":"station","now":now,"closed":false,"id":id,"rev":b.rev,"jobs":b.jobs.iter().map(crafting::Job::summary).collect::<Vec<_>>(),"output":b.output,"mason":b.mason,"input":b.input,"kiln":b.kiln,"fire":b.fire}));
                self.bench = Some((id.clone(), b.rev));
            }
        } else {
            self.peer.send(json!({"t":"station","now":now,"closed":true,"id":id,"rev":0,"jobs":[],"output":[]}));
            self.bench = None;
        }
    }

    pub(super) fn workshop(
        &mut self,
        t: &mut Turn,
        kind: &str,
        a: &Value,
    ) -> Result<(), &'static str> {
        if kind == "use" {
            let id = a["target"].as_str().ok_or(RANGE)?;
            if id.is_empty() {
                self.bench = None;
                return Ok(());
            }
            if !self.looking_at(t.world, id) {
                return Err(RANGE);
            }
            self.bench = Some((id.into(), 0));
            return Ok(());
        }
        if a["rev"] != self.state.inv_rev {
            return Err("Inventar wurde inzwischen geändert.");
        }
        let id = a["station"].as_str().ok_or(RANGE)?;
        let level = self.state.level();
        let mining = CATALOG
            .mining_xp
            .partition_point(|&xp| self.state.mining_xp >= xp);
        let bench = !id.is_empty();
        let (jobs, input, output, mason) = if bench {
            if !self.looking_at(t.world, id) || self.bench.as_ref().is_none_or(|(key, _)| key != id)
            {
                return Err(RANGE);
            }
            let b = t.world.workshops.all.get_mut(id).ok_or(RANGE)?;
            if a["bench_rev"] != b.rev {
                return Err("Die Station wurde inzwischen benutzt.");
            }
            if matches!(kind, "transfer" | "kiln_recipe") {
                if kind == "kiln_recipe" {
                    let k = b.kiln.as_mut().ok_or("Wähle einen Brennofen.")?;
                    let recipe = CATALOG
                        .smelts
                        .iter()
                        .find(|r| {
                            r.out == a["recipe"]
                                && r.level <= level
                                && usize::from(r.mining) <= mining
                        })
                        .ok_or("Dieses Ofenrezept ist nicht verfügbar.")?;
                    k.recipe = recipe.out;
                } else {
                    b.transfer(&mut self.state.slots, a)?;
                }
                b.rev += 1;
                self.state.inv_rev += 1;
                if let Some(k) = &mut b.kiln {
                    k.advance(&mut b.input, &mut b.output, t.now);
                    let station = b.clone();
                    t.halves(&station, false);
                } else {
                    t.world.record_bench(id);
                }
                return Ok(());
            }
            if b.kiln.is_some() && kind != "withdraw" {
                return Err("Der Brennofen arbeitet automatisch.");
            }
            if let Some(f) = &mut b.fire
                && kind != "withdraw"
            {
                if kind == "cook" {
                    let raw = a["item"]
                        .as_u64()
                        .and_then(|v| u16::try_from(v).ok())
                        .ok_or("Wähle einen Fisch.")?;
                    f.cook(raw, &mut self.state.slots, &b.output, t.now)?;
                } else {
                    f.action(kind, &mut self.state.slots, &b.output, t.now)?;
                }
                b.rev += 1;
                self.state.inv_rev += 1;
                let station = b.clone();
                t.halves(&station, false);
                return Ok(());
            }
            (
                &mut b.jobs,
                b.input.as_mut_slice(),
                Some(b.output.as_mut_slice()),
                b.mason,
            )
        } else {
            (&mut self.state.jobs, [].as_mut_slice(), None, false)
        };
        match kind {
            "craft" => {
                let recipe = CATALOG
                    .recipes
                    .iter()
                    .find(|r| r.code == a["recipe"])
                    .ok_or("Unbekanntes Rezept.")?;
                if mason != recipe.mason {
                    return Err("Wähle die passende Station.");
                }
                if usize::from(recipe.mining) > mining {
                    return Err("Deine Bergbaustufe ist zu niedrig.");
                }
                if recipe.level > level {
                    return Err("Dafür brauchst du Holzfällen auf Stufe 1.");
                }
                crafting::enqueue(
                    jobs,
                    &mut self.state.slots,
                    recipe,
                    &self.owner,
                    t.now,
                    output.map(|out| (input, out)),
                    a["all"] == true,
                )?;
            }
            "cancel_job" => {
                let target = a["target"].as_str().ok_or("Kein Auftrag ausgewählt.")?;
                let excess = crafting::cancel(
                    jobs,
                    &mut self.state.slots,
                    input,
                    output.unwrap_or_default(),
                    target,
                    &self.owner,
                    t.now,
                )?;
                let [x, y, z] = self.body.p;
                for stack in excess {
                    t.world.spawn_drop(t.drops, [x, y + 0.5, z], stack, t.now);
                }
            }
            "withdraw" => {
                let slot = a["slot"].as_u64().ok_or("Ungültiges Ausgabefach.")? as usize;
                let output = output.ok_or("Nur an der Werkbank.")?;
                let stack = output
                    .get(slot)
                    .copied()
                    .flatten()
                    .ok_or("Das Fach ist leer.")?;
                let mut slots = self.state.slots.clone();
                if crate::items::crafted(&mut slots, stack) != 0 {
                    return Err("Inventar voll.");
                }
                self.state.slots = slots;
                output[slot] = None;
            }
            _ => return Err("Unbekannte Aktion."),
        }
        self.state.inv_rev += 1;
        if let Some(b) = t.world.workshops.all.get_mut(id) {
            b.rev += 1;
            if let Some(k) = &mut b.kiln {
                k.advance(&mut b.input, &mut b.output, t.now);
                let station = b.clone();
                t.halves(&station, false);
            } else if let Some(f) = &mut b.fire {
                f.resume_meal(&b.output, t.now);
                let station = b.clone();
                t.halves(&station, false);
            } else {
                t.world.record_bench(id)
            }
        }
        Ok(())
    }
}
