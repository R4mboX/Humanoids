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
const RANGE: &str = "server.range";
const PLACE: &str = "server.bench_space";

impl World {
    fn record_bench(&mut self, id: &str) {
        if let Some(s) = &mut self.stream {
            s.dirty
                .benches
                .insert(id.into(), self.workshops.all.get(id).cloned());
        }
    }

    pub(super) fn production(
        &mut self,
        now: i64,
        deliveries: &mut Vec<(String, crate::crafting::Delivery)>,
    ) -> bool {
        let mut changed = false;
        for (id, b) in &mut self.workshops.all {
            if b.advance(now, &mut |owner, delivery| {
                deliveries.push((owner.to_owned(), delivery))
            }) {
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
                "state":{"bench":b.id,"icon":b.icon(),"kiln_until":b.kiln.as_ref().map(|_|b.until()),"fire_until":b.fire.as_ref().map(|_|b.until()),"side":side,"turn":b.turn,"size":1,"angle":0,"form":0}})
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
            && (f.due > 0 || f.left != 0)
        {
            return Err("server.burning");
        }
        if !b.empty() {
            return Err("server.empty_station");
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
        let item = if bench.fire.is_some() {
            CATALOG.ids["hearth"]
        } else {
            bench.icon()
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
        let carpenter = hand == CATALOG.ids["carpenter"];
        let fire = !carpenter && !mason && !kiln && hand != CATALOG.ids["workbench"];
        let place = if carpenter {
            "server.carpenter_space"
        } else if mason {
            "server.mason_space"
        } else if kiln {
            "server.kiln_space"
        } else if fire {
            "server.campfire_space"
        } else {
            PLACE
        };
        if hit.before[1] != hit.cell[1] + 1 {
            return Err(place);
        }
        let bench = if carpenter {
            Bench::carpenter(hit.before, turn)
        } else if mason {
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
                self.peer.send(json!({"t":"station","now":now,"closed":false,"id":id,"rev":b.rev,"jobs":b.jobs,"icon":b.icon(),"recipes":b.recipes(),"fuel":b.fuel,"output":b.output,"mason":b.mason,"input":b.input,"kiln":b.kiln,"fire":b.fire}));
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
            return Err("server.inventory_changed");
        }
        if kind == "research" {
            if !t
                .world
                .ships
                .values()
                .any(|s| s.sees_terminal(self.body.eye(), self.body.look()))
            {
                return Err(RANGE);
            }
            let node = CATALOG
                .research
                .iter()
                .find(|r| r.id == a["id"])
                .filter(|r| {
                    !self.state.researched.contains(&r.id)
                        && r.requires
                            .iter()
                            .all(|id| self.state.researched.contains(id))
                })
                .ok_or("server.research")?;
            let mut slots = self.state.slots.clone();
            for &[id, n] in &node.cost {
                if crafting::consume(&mut slots, id, n) != 0 {
                    return Err("server.material");
                }
            }
            self.state.slots = slots;
            self.state.researched.insert(node.id.clone());
            self.state.inv_rev += 1;
            return Ok(());
        }
        let id = a["station"].as_str().ok_or(RANGE)?;
        let level = self.state.level();
        let mining = CATALOG
            .mining_xp
            .partition_point(|&xp| self.state.mining_xp >= xp);
        let mut station = if id.is_empty() {
            None
        } else {
            if !self.looking_at(t.world, id) || self.bench.as_ref().is_none_or(|(key, _)| key != id)
            {
                return Err(RANGE);
            }
            let b = t.world.workshops.all.get_mut(id).ok_or(RANGE)?;
            if a["bench_rev"] != b.rev {
                return Err("server.station_changed");
            }
            Some(b)
        };
        let mut excess = vec![];
        match kind {
            "craft" => {
                let count = if a.get("count").is_none() {
                    1
                } else {
                    a["count"]
                        .as_u64()
                        .and_then(|n| u16::try_from(n).ok())
                        .filter(|n| *n > 0)
                        .ok_or("server.quantity")?
                };
                let r = if let Some(b) = station.as_ref() {
                    b.recipes().into_iter().find(|r| r.code == a["recipe"])
                } else {
                    CATALOG
                        .recipes
                        .iter()
                        .find(|r| r.hand_ms > 0 && r.code == a["recipe"])
                        .cloned()
                }
                .filter(|r| {
                    let mut nodes = CATALOG
                        .research
                        .iter()
                        .filter(|n| n.recipes.contains(&r.code))
                        .peekable();
                    if nodes.peek().is_some() {
                        nodes.all(|n| self.state.researched.contains(&n.id))
                    } else {
                        r.level <= level && usize::from(r.mining) <= mining
                    }
                })
                .ok_or("server.recipe")?;
                if let Some(b) = station.as_mut() {
                    b.order(&mut self.state.slots, &r, &self.owner, count)?
                } else {
                    crafting::hand(
                        &mut self.state.jobs,
                        &mut self.state.slots,
                        &r,
                        &self.owner,
                        count,
                        t.now,
                    )?
                }
            }
            "cancel_job" => {
                let target = a["target"].as_str().ok_or("server.job_missing")?;
                let (jobs, input) = if let Some(b) = station.as_mut() {
                    (&mut b.jobs, Some(b.input.as_mut_slice()))
                } else {
                    (&mut self.state.jobs, None)
                };
                excess = crafting::cancel(
                    jobs,
                    input,
                    &mut self.state.slots,
                    target,
                    &self.owner,
                    a["all"] == true,
                    t.now,
                )?;
            }
            "ignite" | "extinguish" => station
                .as_mut()
                .ok_or(RANGE)?
                .light(kind == "ignite", t.now)?,
            "withdraw" | "transfer" => station.as_mut().ok_or(RANGE)?.transfer(
                &mut self.state.slots,
                a,
                kind == "withdraw",
            )?,
            _ => return Err("server.action"),
        }
        self.state.inv_rev += 1;
        if let Some(b) = station {
            b.resume(t.now, &mut |owner, delivery| {
                t.deliveries.push((owner.to_owned(), delivery))
            });
            b.rev += 1;
            if b.kiln.is_some() || b.fire.is_some() {
                let copy = b.clone();
                t.halves(&copy, false)
            } else {
                t.world.record_bench(id)
            }
        }
        let [x, y, z] = self.body.p;
        for stack in excess {
            t.world.spawn_drop(t.drops, [x, y + 0.5, z], stack, t.now);
        }
        Ok(())
    }
}

impl Game {
    // A withdrawal can unblock someone else's order, even after they left.
    pub(super) fn credit_stations(
        world: &mut World,
        players: &mut BTreeMap<String, Player>,
        recent: &mut BTreeMap<String, (u64, PlayerState)>,
        deliveries: &mut Vec<(String, crate::crafting::Delivery)>,
    ) {
        for (owner, delivery) in deliveries.drain(..) {
            if let Some(player) = players.get_mut(&owner) {
                if crafting::credit(&mut player.state.quests, delivery) {
                    player.state.inv_rev += 1;
                }
            } else if let Some(stream) = &mut world.stream {
                if let Some((_, state)) = recent.get_mut(&owner)
                    && crafting::credit(&mut state.quests, delivery)
                {
                    state.inv_rev += 1;
                }
                stream.dirty.deliveries.push((owner, delivery));
            }
        }
    }
}
