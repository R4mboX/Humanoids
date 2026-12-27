use super::*;
const FULL: &str = "server.input_full";
impl Bench {
    pub fn icon(&self) -> u16 {
        CATALOG.ids[if self.fire.is_some() {
            "campfire"
        } else if self.kiln.is_some() {
            "kiln"
        } else if self.mill {
            "mill"
        } else if self.carpenter {
            "carpenter"
        } else if self.mason {
            "mason"
        } else {
            "workbench"
        }]
    }
    pub fn recipes(&self) -> Vec<Recipe> {
        if self.fire.is_some() {
            CATALOG
                .items
                .iter()
                .filter(|i| i.raw_fish)
                .map(|i| Recipe {
                    code: i.id,
                    cost: vec![[i.id, 1]],
                    out: CATALOG.ids["roast"],
                    n: 1,
                    bench_ms: CATALOG.timing.roast_ms as u32,
                    hand_ms: 0,
                    level: 0,
                    mining: 0,
                    station: None,
                })
                .collect()
        } else if self.kiln.is_some() {
            CATALOG
                .smelts
                .iter()
                .map(|r| Recipe {
                    code: r.out,
                    cost: r.cost.clone(),
                    out: r.out,
                    n: 1,
                    bench_ms: 30000,
                    hand_ms: 0,
                    level: r.level,
                    mining: r.mining,
                    station: None,
                })
                .collect()
        } else {
            let station = self.icon();
            let default = CATALOG.ids["workbench"];
            CATALOG
                .recipes
                .iter()
                .filter(|r| r.bench_ms > 0 && r.station.unwrap_or(default) == station)
                .cloned()
                .collect()
        }
    }
    fn accepts(&self, id: u16) -> bool {
        (self.fire.is_some() || self.kiln.is_some())
            && (id == 80 || self.kiln.is_some() && id == 98)
    }
    fn can_refund(&self, input: &Slots) -> bool {
        let mut copy = input.to_vec();
        self.jobs.first().filter(|j| j.paid > 0).is_none_or(|j| {
            j.cost
                .iter()
                .all(|&[id, n]| deposit(&mut copy, Stack { id, n }) == 0)
        })
    }
    // Reserve waiting runs in FIFO order without hiding the stacks from players.
    fn reconcile(&mut self) {
        let mut available = self.input.clone();
        self.jobs.retain_mut(|j| {
            let mut n = j.count - j.paid;
            for &[id, c] in &j.cost {
                n = n.min(amount(&available, id) / u32::from(c))
            }
            for &[id, c] in &j.cost {
                consume(&mut available, id, n as u16 * c);
            }
            j.count = j.paid + n;
            j.count > 0
        });
    }
    pub fn order(&mut self, slots: &mut Slots, r: &Recipe, owner: &str, count: u16) -> Action {
        let (mut input, mut output, mut bag) =
            (self.input.clone(), self.output.clone(), slots.to_vec());
        for &[id, c] in &r.cost {
            let reserved: u32 = self
                .jobs
                .iter()
                .flat_map(|j| {
                    j.cost
                        .iter()
                        .filter(move |cost| cost[0] == id)
                        .map(|cost| u32::from(cost[1]) * (j.count - j.paid))
                })
                .sum();
            let missing =
                (reserved + u32::from(c) * u32::from(count)).saturating_sub(amount(&input, id));
            let n = u16::try_from(missing).map_err(|_| MISSING)?;
            let left = consume(&mut output, id, n);
            if consume(&mut bag, id, left) > 0 {
                return Err(MISSING);
            }
            if deposit(&mut input, Stack { id, n }) != 0 {
                return Err(FULL);
            }
        }
        if !self.can_refund(&input) {
            return Err(FULL);
        }
        queue(&mut self.jobs, r, owner, count, false)?;
        self.input = input;
        self.output = output;
        slots.copy_from_slice(&bag);
        Ok(())
    }
    fn compartment<'a>(
        &'a mut self,
        slots: &'a mut Slots,
        area: &str,
        index: usize,
    ) -> Result<&'a mut Option<Stack>, &'static str> {
        let cells: &mut Slots = match area {
            "bag" => slots,
            "input" => &mut self.input,
            "output" => &mut self.output,
            "fuel" if self.fire.is_some() || self.kiln.is_some() => &mut self.fuel,
            _ => return Err("server.compartment"),
        };
        cells.get_mut(index).ok_or("server.compartment")
    }

    pub fn relocate(&mut self, slots: &mut Slots, a: &serde_json::Value) -> Action {
        let invalid = "server.compartment";
        let from = a["from"].as_str().ok_or(invalid)?;
        let to = a["to"].as_str().ok_or(invalid)?;
        let index = |key: &str| {
            a[key]
                .as_u64()
                .and_then(|i| usize::try_from(i).ok())
                .ok_or(invalid)
        };
        let (i, j) = (index("slot")?, index("target_slot")?);
        if (from == to && i == j) || (to == "output" && from != "output") {
            return Err(invalid);
        }
        let src = self
            .compartment(slots, from, i)?
            .ok_or("server.empty_compartment")?;
        let dst = *self.compartment(slots, to, j)?;
        if to == "fuel" && !self.accepts(src.id) {
            return Err("server.fuel");
        }
        let (left, placed) = match dst {
            Some(mut stack) if stack.id == src.id => {
                let cap = item(src.id).ok_or(invalid)?.stack;
                let moved = src.n.min(cap.saturating_sub(stack.n));
                if moved == 0 {
                    return Err(invalid);
                }
                stack.n += moved;
                (
                    (src.n > moved).then_some(Stack {
                        n: src.n - moved,
                        ..src
                    }),
                    stack,
                )
            }
            Some(stack) if from == "fuel" && !self.accepts(stack.id) => return Err("server.fuel"),
            Some(_) if from == "output" && to != "output" => return Err(invalid),
            _ => (dst, src),
        };
        // Validate the final layout before committing either side of the transfer.
        if from == "input" || to == "input" {
            let mut input = self.input.clone();
            if from == "input" {
                input[i] = left;
            }
            if to == "input" {
                input[j] = Some(placed);
            }
            if !self.can_refund(&input) {
                return Err(FULL);
            }
        }
        *self.compartment(slots, from, i)? = left;
        *self.compartment(slots, to, j)? = Some(placed);
        if from == "input" || to == "input" {
            self.reconcile();
        }
        Ok(())
    }

    pub fn transfer(&mut self, slots: &mut Slots, a: &serde_json::Value, output: bool) -> Action {
        let i = a["slot"].as_u64().ok_or("server.compartment")? as usize;
        let put = !output && a["put"] == true;
        let fuel = a["fuel"] == true;
        let src: &Slots = if put {
            slots
        } else if output {
            &self.output
        } else if fuel {
            &self.fuel
        } else {
            &self.input
        };
        let mut s = src
            .get(i)
            .copied()
            .flatten()
            .ok_or("server.empty_compartment")?;
        if a["single"] == true {
            s.n = 1;
        }
        if fuel && !self.accepts(s.id) {
            return Err("server.fuel");
        }
        if put {
            let mut next = if fuel {
                self.fuel.to_vec()
            } else {
                self.input.clone()
            };
            if deposit(&mut next, s) > 0 {
                return Err("server.station_full");
            }
            if fuel {
                self.fuel.copy_from_slice(&next)
            } else {
                if !self.can_refund(&next) {
                    return Err(FULL);
                }
                self.input = next;
            }
            consume(&mut slots[i..=i], s.id, s.n);
        } else {
            let mut bag = slots.to_vec();
            if crate::items::crafted(&mut bag, s) > 0 {
                return Err("server.inventory_full");
            }
            slots.copy_from_slice(&bag);
            let from: &mut Slots = if output {
                &mut self.output
            } else if fuel {
                &mut self.fuel
            } else {
                &mut self.input
            };
            consume(&mut from[i..=i], s.id, s.n);
            self.reconcile();
        }
        Ok(())
    }
    pub fn upgrade(&mut self) -> bool {
        let spec = &CATALOG.inventory;
        if self.input.len() != 16 {
            if !matches!(self.input.len(), 0 | 4 | 8) {
                return false;
            }
            self.input.resize(16, None);
            for stack in self
                .output
                .drain(spec.output.min(self.output.len())..)
                .flatten()
            {
                if deposit(&mut self.input, stack) > 0 {
                    return false;
                }
            }
            self.output.resize(spec.output, None);
            for j in &mut self.jobs {
                j.count += j.later.drain(..).map(|b| b.runs).sum::<u32>();
                j.paid = j.count;
                if j.end_ms == 0 {
                    j.left = j.ms;
                }
            }
            if !self.upgrade_heat() {
                return false;
            }
        }
        self.input
            .iter()
            .chain(&self.output)
            .all(|s| s.is_none_or(|s| s.valid()))
            && self
                .fuel
                .iter()
                .flatten()
                .all(|s| s.valid() && self.accepts(s.id))
            && self.output.len() == spec.output
            && self.jobs.len() <= spec.jobs
            && self.jobs.iter().all(|j| {
                j.count > 0
                    && j.paid <= j.count
                    && j.ms > 0
                    && j.product.valid()
                    && j.cost.iter().all(|&[id, n]| item(id).is_some() && n > 0)
            })
            && [
                self.mason,
                self.carpenter,
                self.mill,
                self.fire.is_some(),
                self.kiln.is_some(),
            ]
            .into_iter()
            .filter(|v| *v)
            .count()
                <= 1
            && self.kiln.as_ref().is_none_or(|k| {
                self.fire.is_none() && (0..=360000).contains(&k.left) && k.left % 30000 == 0
            })
            && self
                .fire
                .as_ref()
                .is_none_or(|f| (0..=180000).contains(&f.left))
    }
}
