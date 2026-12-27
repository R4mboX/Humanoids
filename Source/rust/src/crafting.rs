//! Common FIFO. Only the current station run is paid, except for prepaid legacy batches.
mod heat;
mod station;
use crate::{
    CATALOG, Recipe,
    items::{deposit, item},
    storage::Stack,
    world::Cell,
};
use heat::{Fire, Kiln};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use uuid::Uuid;
type Slots = [Option<Stack>];
type Action = Result<(), &'static str>;
fn one() -> u32 {
    1
}
#[derive(Clone, PartialEq, Deserialize, Serialize)]
struct Batch {
    runs: u32,
}

#[derive(Clone, PartialEq, Deserialize, Serialize)]
pub struct Job {
    pub id: String,
    pub owner: String,
    pub recipe: u16,
    pub ms: i64,
    pub end_ms: i64,
    #[serde(deserialize_with = "crate::storage::saved_cost")]
    pub cost: Vec<[u16; 2]>,
    pub product: Stack,
    #[serde(default = "one", alias = "runs")]
    pub count: u32,
    #[serde(default = "one")]
    pub paid: u32,
    #[serde(default)]
    left: i64,
    #[serde(default)]
    blocked: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    later: Vec<Batch>,
}
#[derive(Clone, Copy)]
pub struct Delivery {
    pub recipe: u16,
    pub output: u16,
    pub count: u16,
}

impl Job {
    fn delivery(&self) -> Delivery {
        Delivery {
            recipe: self.recipe,
            output: self.product.id,
            count: self.product.n,
        }
    }

    fn new(r: &Recipe, owner: &str, count: u32, hand: bool) -> Self {
        let ms = i64::from(if hand { r.hand_ms } else { r.bench_ms });
        Self {
            id: Uuid::new_v4().to_string(),
            owner: owner.into(),
            recipe: r.code,
            ms,
            end_ms: 0,
            cost: r.cost.clone(),
            product: Stack { id: r.out, n: r.n },
            count,
            paid: if hand { count } else { 0 },
            left: ms,
            blocked: false,
            later: vec![],
        }
    }
    fn reset(&mut self) {
        self.end_ms = 0;
        self.left = self.ms;
        self.blocked = false;
    }
    fn finish(&mut self) -> bool {
        self.count -= 1;
        self.paid -= 1;
        self.reset();
        self.count == 0
    }
}
#[derive(Clone, Deserialize, Serialize)]
pub struct Bench {
    #[serde(default)]
    pub fuel: [Option<Stack>; 2],
    #[serde(default)]
    pub mason: bool,
    #[serde(default)]
    pub carpenter: bool,
    #[serde(default)]
    pub mill: bool,
    #[serde(default)]
    pub kiln: Option<Kiln>,
    #[serde(default)]
    pub input: Vec<Option<Stack>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fire: Option<Fire>,
    pub id: String,
    pub rev: u64,
    pub base: Cell,
    pub turn: usize,
    pub jobs: Vec<Job>,
    pub output: Vec<Option<Stack>>,
}

#[derive(Default)]
pub struct Workshops {
    pub all: BTreeMap<String, Bench>,
    pub cells: BTreeMap<Cell, String>,
}

impl Bench {
    pub fn new(base: Cell, turn: usize) -> Self {
        Self {
            id: Uuid::new_v4().to_string(),
            rev: 1,
            fire: None,
            kiln: None,
            mason: false,
            carpenter: false,
            mill: false,
            fuel: [None; 2],
            input: vec![None; 16],
            base,
            turn,
            jobs: Vec::new(),
            output: vec![None; CATALOG.inventory.output],
        }
    }
    pub fn mason(base: Cell, turn: usize) -> Self {
        let mut b = Self::new(base, turn);
        b.mason = true;
        b
    }
    pub fn carpenter(base: Cell, turn: usize) -> Self {
        let mut b = Self::new(base, turn);
        b.carpenter = true;
        b
    }
    pub fn mill(base: Cell, turn: usize) -> Self {
        let mut b = Self::new(base, turn);
        b.mill = true;
        b
    }
    pub fn campfire(base: Cell, fresh: bool) -> Self {
        let mut b = Self::new(base, 0);
        if fresh {
            b.fuel[0] = Some(Stack { id: 80, n: 4 });
        }
        b.fire = Some(Fire {
            meal: None,
            waiting: Vec::new(),
            wood: 0,
            enabled: false,
            left: 0,
            due: 0,
        });
        b
    }
    pub fn footprint(&self) -> Vec<Cell> {
        if self.mill || self.fire.is_some() || self.kiln.is_some() {
            return vec![self.base];
        }
        let [x, y, z] = self.base;
        let [dx, dz] = CATALOG.shapes.workbench[self.turn];
        vec![self.base, [x + dx, y, z + dz]]
    }
    pub fn kiln(base: Cell, turn: usize) -> Self {
        let mut b = Self::new(base, turn);
        b.kiln = Some(Kiln::default());
        b
    }
    pub fn empty(&self) -> bool {
        self.jobs.is_empty()
            && self
                .input
                .iter()
                .chain(&self.output)
                .chain(&self.fuel)
                .all(Option::is_none)
    }
}
impl Workshops {
    pub fn insert(&mut self, bench: Bench) {
        for c in bench.footprint() {
            self.cells.insert(c, bench.id.clone());
        }
        self.all.insert(bench.id.clone(), bench);
    }
}

pub(crate) fn consume(slots: &mut [Option<Stack>], id: u16, mut left: u16) -> u16 {
    for slot in slots {
        if left == 0 {
            break;
        }
        if let Some(s) = slot
            && s.id == id
        {
            let taken = s.n.min(left);
            s.n -= taken;
            left -= taken;
            if s.n == 0 {
                *slot = None;
            }
        }
    }
    left
}

fn amount(slots: &Slots, id: u16) -> u32 {
    slots
        .iter()
        .flatten()
        .filter(|s| s.id == id)
        .map(|s| u32::from(s.n))
        .sum()
}
fn queue(jobs: &mut Vec<Job>, r: &Recipe, owner: &str, n: u16, hand: bool) -> Action {
    let stackable = item(r.out).is_some_and(|i| i.stack > 1);
    let count = u32::from(n);
    if stackable
        && let Some(j) = jobs
            .iter_mut()
            .find(|j| j.recipe == r.code && j.owner == owner && j.cost == r.cost)
    {
        j.count += count;
        if hand {
            j.paid += count
        }
        return Ok(());
    }
    let places = if stackable { 1 } else { usize::from(n) };
    if jobs.len() + places > CATALOG.inventory.jobs {
        return Err("server.queue_full");
    }
    for _ in 0..places {
        jobs.push(Job::new(r, owner, if stackable { count } else { 1 }, hand));
    }
    Ok(())
}
const MISSING: &str = "server.ingredients";
pub fn hand(
    jobs: &mut Vec<Job>,
    slots: &mut Slots,
    r: &Recipe,
    owner: &str,
    n: u16,
    now: i64,
) -> Action {
    let mut next = slots.to_owned();
    for &[id, c] in &r.cost {
        if consume(&mut next, id, c.checked_mul(n).ok_or(MISSING)?) > 0 {
            return Err(MISSING);
        }
    }
    queue(jobs, r, owner, n, true)?;
    slots.copy_from_slice(&next);
    if jobs[0].end_ms == 0 {
        jobs[0].end_ms = now + jobs[0].ms
    }
    Ok(())
}
pub fn cancel(
    jobs: &mut Vec<Job>,
    mut input: Option<&mut Slots>,
    slots: &mut Slots,
    target: &str,
    owner: &str,
    all: bool,
    now: i64,
) -> Result<Vec<Stack>, &'static str> {
    let i = jobs
        .iter()
        .position(|j| j.id == target && (j.owner == owner || j.owner.is_empty()))
        .ok_or("server.job_owner")?;
    let j = &mut jobs[i];
    let keep = u32::from(j.blocked || j.end_ms > 0 && j.end_ms <= now);
    if j.count == keep {
        return Err("server.job_finished");
    }
    let n = if all { j.count - keep } else { 1 };
    let refund = (j.paid - keep).min(n);
    let mut excess = vec![];
    // Prepaid batches from previous versions may exceed the new station capacity.
    for _ in 0..refund {
        for &[id, n] in &j.cost {
            let n = deposit(input.as_deref_mut().unwrap_or_default(), Stack { id, n });
            let mut left = deposit(&mut slots[CATALOG.inventory.hotbar..], Stack { id, n });
            while left > 0 {
                let n = left.min(item(id).unwrap().stack);
                excess.push(Stack { id, n });
                left -= n;
            }
        }
    }
    j.count -= n;
    j.paid -= refund;
    if keep == 0 {
        j.reset()
    }
    if j.count == 0 {
        jobs.remove(i);
    }
    if input.is_none()
        && i == 0
        && let Some(next) = jobs.first_mut()
        && next.end_ms == 0
    {
        next.end_ms = now + next.ms;
    }
    Ok(excess)
}
// Only the first unfinished quest can advance. Call after a successful deposit.
pub fn credit(progress: &mut BTreeMap<String, u32>, result: Delivery) -> bool {
    if let Some(q) = CATALOG
        .quests
        .iter()
        .find(|q| progress.get(&q.id).copied().unwrap_or(0) < q.goal)
        && match q.target {
            crate::QuestTarget::Recipe(id) => id == result.recipe,
            crate::QuestTarget::Output(id) => id == result.output,
            crate::QuestTarget::Research(_) => false,
        }
    {
        *progress.entry(q.id.clone()).or_default() += 1;
        return true;
    }
    false
}

pub fn complete(
    jobs: &mut Vec<Job>,
    slots: &mut Slots,
    now: i64,
    store: fn(&mut Slots, Stack) -> u16,
    owner: &str,
    mut delivered: impl FnMut(Delivery),
) -> bool {
    let mut changed = false;
    while let Some(j) = jobs.first_mut().filter(|j| j.end_ms <= now) {
        let mut next = slots.to_owned();
        if store(&mut next, j.product) > 0 {
            changed |= !j.blocked;
            j.blocked = true;
            break;
        }
        slots.copy_from_slice(&next);
        if j.owner == owner {
            delivered(j.delivery());
        }
        let at = if j.blocked { now } else { j.end_ms };
        if j.finish() {
            jobs.remove(0);
        }
        if let Some(head) = jobs.first_mut() {
            head.end_ms = at + head.ms;
        }
        changed = true;
    }
    changed
}
