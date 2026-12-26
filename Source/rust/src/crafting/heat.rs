use super::*;
const LOG: i64 = 180000;
#[derive(Clone, Default, Deserialize, Serialize)]
pub struct Kiln {
    pub left: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    fuel: Option<Stack>,
    #[serde(default)]
    due: i64,
    #[serde(default)]
    product: u16,
}
#[derive(Clone, Deserialize, Serialize)]
pub(super) struct Meal {
    raw: u16,
    #[serde(default = "one")]
    count: u32,
    left: i64,
    due: i64,
}
#[derive(Clone, Deserialize, Serialize)]
pub struct Fire {
    pub left: i64,
    pub due: i64,
    #[serde(default)]
    pub enabled: bool,
    // Fields for loading pre-0.7.40 campfires.
    #[serde(default)]
    pub(super) wood: u16,
    #[serde(default)]
    pub(super) meal: Option<Meal>,
    #[serde(default)]
    pub(super) waiting: Vec<Meal>,
}
fn burn(fuel: &mut Slots) -> i64 {
    let Some(s) = fuel.iter().flatten().next().copied() else {
        return 0;
    };
    consume(fuel, s.id, 1);
    if s.id == 98 { 2 * LOG } else { LOG }
}
fn fits(slots: &Slots, stack: Stack) -> bool {
    deposit(&mut slots.to_vec(), stack) == 0
}
fn coal() -> Stack {
    Stack { id: 98, n: 1 }
}
impl Bench {
    pub(super) fn upgrade_heat(&mut self) -> bool {
        let recipes = self.recipes();
        if let Some(k) = &mut self.kiln {
            self.fuel[0] = k.fuel.take();
            if k.due > 0 {
                let Some(r) = recipes.iter().find(|r| r.out == k.product) else {
                    return false;
                };
                let mut j = Job::new(r, "", 1, false);
                j.paid = 1;
                j.end_ms = std::mem::take(&mut k.due);
                k.product = 0;
                self.jobs.push(j);
            }
        }
        if let Some(f) = &mut self.fire {
            f.enabled = f.due > 0;
            let mut wood = std::mem::take(&mut f.wood);
            if f.enabled || f.left < LOG {
                wood = wood.saturating_sub(1)
            } else {
                f.left = 0
            }
            if deposit(&mut self.fuel, Stack { id: 80, n: wood }) > 0 {
                return false;
            }
            for m in f.meal.take().into_iter().chain(f.waiting.drain(..)) {
                let Some(r) = recipes.iter().find(|r| r.code == m.raw) else {
                    return false;
                };
                let mut j = Job::new(r, "", m.count, false);
                j.paid = m.count;
                j.left = m.left;
                j.end_ms = m.due;
                self.jobs.push(j);
            }
        }
        true
    }
    pub fn light(&mut self, on: bool, now: i64) -> Action {
        let f = self.fire.as_mut().ok_or("server.no_fire")?;
        if on && f.left == 0 && self.fuel.iter().all(Option::is_none) {
            return Err("server.add_wood");
        }
        if !on && f.due > 0 {
            f.left = (f.due - now).max(1);
            f.due = 0;
        }
        f.enabled = on;
        Ok(())
    }
    fn event(&self) -> Option<i64> {
        self.fire
            .as_ref()
            .map(|f| f.due)
            .into_iter()
            .chain(self.jobs.first().map(|j| j.end_ms))
            .filter(|&t| t > 0)
            .min()
    }
    // Simulate the same deadlines used by production for distant flame models.
    pub fn until(&self) -> i64 {
        let mut copy = self.clone();
        let mut at = 0;
        while let Some(t) = copy.event() {
            at = t;
            copy.advance(t, &mut |_, _| {});
        }
        at
    }
    pub fn advance(&mut self, now: i64, delivered: &mut impl FnMut(&str, Delivery)) -> bool {
        let mut changed = false;
        while let Some(at) = self.event().filter(|&t| t <= now) {
            changed = true;
            if let Some(f) = &mut self.fire
                && f.due == at
            {
                f.due = 0;
                f.left = if deposit(&mut self.output, coal()) == 0 {
                    0
                } else {
                    1
                };
            }
            if let Some(j) = self.jobs.first_mut()
                && j.end_ms == at
            {
                j.end_ms = 0;
                j.left = 0;
                j.blocked = true;
            }
            self.resume(at, delivered);
        }
        changed
    }
    pub fn resume(&mut self, at: i64, delivered: &mut impl FnMut(&str, Delivery)) {
        if self
            .jobs
            .first()
            .is_some_and(|j| j.blocked && fits(&self.output, j.product))
        {
            deposit(&mut self.output, self.jobs[0].product);
            delivered(&self.jobs[0].owner, self.jobs[0].delivery());
            if self.jobs[0].finish() {
                self.jobs.remove(0);
            }
        }
        let room = self
            .jobs
            .first()
            .is_none_or(|j| fits(&self.output, j.product));
        if let Some(f) = &mut self.fire {
            if !room || !fits(&self.output, coal()) || !f.enabled {
                if f.due > 0 {
                    f.left = (f.due - at).max(1);
                    f.due = 0;
                }
            } else if f.due == 0 {
                if f.left == 0 {
                    f.left = burn(&mut self.fuel);
                }
                if f.left > 0 {
                    f.due = at + f.left;
                }
            }
        }
        let Some(j) = self.jobs.first_mut() else {
            return;
        };
        if !room || self.fire.as_ref().is_some_and(|f| f.due == 0) {
            if j.end_ms > 0 {
                j.left = (j.end_ms - at).max(0);
                j.end_ms = 0;
            }
            return;
        }
        if j.end_ms > 0 {
            return;
        }
        if j.paid == 0 {
            if j.cost
                .iter()
                .any(|&[id, n]| amount(&self.input, id) < u32::from(n))
            {
                return;
            }
            if let Some(k) = &mut self.kiln {
                if k.left == 0 {
                    k.left = burn(&mut self.fuel)
                }
                if k.left < j.ms {
                    return;
                }
                k.left -= j.ms;
            }
            for &[id, n] in &j.cost {
                consume(&mut self.input, id, n);
            }
            j.paid = 1;
        }
        j.end_ms = at + j.left;
    }
}
