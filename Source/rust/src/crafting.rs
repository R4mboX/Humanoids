//! One FIFO per character or two-cell workbench. Ingredients leave their source
//! when a job is queued. A full destination holds the completed job at the front.
mod kiln;
use crate::{CATALOG, Recipe, items::deposit, storage::Stack, world::Cell};
use kiln::Kiln;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use uuid::Uuid;

#[derive(Clone, PartialEq, Deserialize, Serialize)]
pub struct Job {
    pub id: String,
    pub owner: String,
    pub recipe: u16,
    pub ms: i64,
    pub end_ms: i64,
    pub cost: Vec<[u16; 2]>,
    // Per cost entry. Older jobs drew exclusively from player slots.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub from_output: Vec<u16>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub from_input: Vec<u16>,
    pub product: Stack,
}

const LOG_MS: i64 = 180_000;
const FULL: &str = "Ausgabe voll. Nimm zuerst etwas heraus.";
const EMPTY: &str = "Kein Brennstoff vorhanden. Lege Holz nach.";

#[derive(Clone, Deserialize, Serialize)]
pub struct Meal {
    pub raw: u16,
    #[serde(default = "one_portion")]
    pub count: u16,
    pub left: i64,
    pub due: i64,
}

fn one_portion() -> u16 {
    1
}

/// Wood includes the current log. A running fire stores the next deadline,
/// a paused one stores the unspent milliseconds of that same log.
#[derive(Clone, Deserialize, Serialize)]
pub struct Fire {
    #[serde(default)]
    pub meal: Option<Meal>,
    #[serde(default)]
    pub waiting: Vec<Meal>,
    pub wood: u16,
    pub left: i64,
    pub due: i64,
}

impl Fire {
    fn room(output: &[Option<Stack>]) -> u16 {
        Self::space(output, CATALOG.ids["coal"])
    }
    fn space(output: &[Option<Stack>], id: u16) -> u16 {
        let limit = crate::items::item(id).unwrap().stack;
        output
            .iter()
            .map(|s| match s {
                None => limit,
                Some(s) if s.id == id => limit.saturating_sub(s.n),
                _ => 0,
            })
            .sum()
    }
    // Project the same events for the flame timer in distant chunks, even
    // when the pending meal will take the last free output slot.
    pub fn until(&self, output: &[Option<Stack>]) -> i64 {
        if self.due == 0 {
            return 0;
        }
        let mut fire = self.clone();
        let mut slots = output.to_owned();
        loop {
            let at = fire.next_event();
            fire.advance(&mut slots, at);
            if fire.due == 0 {
                return at;
            }
        }
    }

    fn next_event(&self) -> i64 {
        self.meal
            .as_ref()
            .filter(|m| m.due > 0)
            .map_or(self.due, |m| self.due.min(m.due))
    }
    fn pause(&mut self, now: i64) {
        if self.due > 0 {
            self.left = (self.due - now).max(1);
            self.due = 0;
        }
        if let Some(m) = &mut self.meal
            && m.due > 0
        {
            m.left = (m.due - now).max(0);
            m.due = 0;
        }
    }
    pub fn resume_meal(&mut self, output: &[Option<Stack>], now: i64) {
        if self.due > 0
            && let Some(m) = &mut self.meal
            && m.due == 0
            && Self::space(output, CATALOG.ids["roast"]) > 0
        {
            m.due = now + m.left;
        }
    }
    pub fn cook(
        &mut self,
        raw: u16,
        slots: &mut [Option<Stack>],
        output: &[Option<Stack>],
        now: i64,
    ) -> Result<(), &'static str> {
        let limit = crate::items::item(raw)
            .filter(|i| i.raw_fish)
            .ok_or("Wähle einen rohen Fisch.")?
            .stack;
        let full = self.waiting.len() >= 2;
        let existing = self
            .meal
            .iter_mut()
            .chain(&mut self.waiting)
            .find(|m| m.raw == raw && m.count < limit);
        if existing.is_none() && full {
            return Err("Alle drei Kochplätze sind belegt.");
        }
        let slot = slots
            .iter_mut()
            .find(|s| s.is_some_and(|v| v.id == raw))
            .ok_or("Kein passender Fisch im Inventar.")?;
        let fish = slot.as_mut().unwrap();
        fish.n -= 1;
        if fish.n == 0 {
            *slot = None;
        }
        if let Some(m) = existing {
            m.count += 1;
        } else {
            let portion = Meal {
                raw,
                count: 1,
                left: CATALOG.timing.roast_ms,
                due: 0,
            };
            if self.meal.is_none() {
                self.meal = Some(portion);
                self.resume_meal(output, now);
            } else {
                self.waiting.push(portion);
            }
        }
        Ok(())
    }

    pub fn advance(&mut self, output: &mut [Option<Stack>], now: i64) -> bool {
        let mut changed = false;
        while self.due > 0 && self.next_event() <= now {
            let at = self.next_event();
            changed = true;
            // Coal gets priority on a tie. Never remove the raw ingredient
            // from the pending order until its product fits.
            if self.due == at {
                if self.wood == 0
                    || deposit(
                        output,
                        Stack {
                            id: CATALOG.ids["coal"],
                            n: 1,
                        },
                    ) != 0
                {
                    self.pause(at);
                    break;
                }
                self.wood -= 1;
                self.left = LOG_MS;
                self.due = if self.wood > 0 { at + LOG_MS } else { 0 };
            }
            if let Some(m) = &mut self.meal
                && m.due > 0
            {
                if m.due <= at
                    && deposit(
                        output,
                        Stack {
                            id: CATALOG.ids["roast"],
                            n: 1,
                        },
                    ) == 0
                {
                    m.count -= 1;
                    if m.count > 0 {
                        m.due = 0;
                        m.left = CATALOG.timing.roast_ms;
                    } else {
                        self.meal = if self.waiting.is_empty() {
                            None
                        } else {
                            Some(self.waiting.remove(0))
                        };
                    }
                    self.resume_meal(output, at);
                } else if Self::space(output, CATALOG.ids["roast"]) == 0 {
                    m.left = (m.due - at).max(0);
                    m.due = 0;
                }
            }
            if self.due == 0 || Self::room(output) == 0 {
                self.pause(at);
            }
        }
        changed
    }

    pub fn action(
        &mut self,
        action: &str,
        slots: &mut [Option<Stack>],
        output: &[Option<Stack>],
        now: i64,
    ) -> Result<(), &'static str> {
        match action {
            "ignite" if self.wood == 0 => return Err(EMPTY),
            "ignite" if Self::room(output) == 0 => return Err(FULL),
            "ignite" if self.due == 0 => {
                self.due = now + self.left;
                self.resume_meal(output, now);
            }
            "extinguish" if self.due > now => self.pause(now),
            "fuel" => {
                let before = self.wood;
                if before >= 20 {
                    return Err("Der Brennstoffplatz ist voll.");
                }
                for slot in slots {
                    if let Some(s) = slot
                        && s.id == CATALOG.ids["wood"]
                    {
                        let take = s.n.min(20 - self.wood);
                        self.wood += take;
                        s.n -= take;
                        if s.n == 0 {
                            *slot = None;
                        }
                        if self.wood == 20 {
                            break;
                        }
                    }
                }
                if before == self.wood {
                    return Err("Kein Holz im Inventar.");
                }
            }
            _ => return Err("Prüfe den Feuerstatus."),
        }
        Ok(())
    }
}

#[derive(Clone, Deserialize, Serialize)]
pub struct Bench {
    #[serde(default)]
    pub mason: bool,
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
            input: vec![None; 8],
            base,
            turn,
            jobs: Vec::new(),
            output: vec![None; CATALOG.inventory.output],
        }
    }
    pub fn mason(base: Cell, turn: usize) -> Self {
        let mut b = Self::new(base, turn);
        b.mason = true;
        b.output.truncate(4);
        b
    }
    pub fn campfire(base: Cell, fresh: bool) -> Self {
        let mut b = Self::new(base, 0);
        b.input.clear();
        b.fire = Some(Fire {
            meal: None,
            waiting: Vec::new(),
            wood: if fresh { 4 } else { 0 },
            left: LOG_MS,
            due: 0,
        });
        b.output.truncate(4);
        b
    }
    pub fn footprint(&self) -> Vec<Cell> {
        if self.fire.is_some() || self.kiln.is_some() {
            return vec![self.base];
        }
        let [x, y, z] = self.base;
        let [dx, dz] = CATALOG.shapes.workbench[self.turn];
        vec![self.base, [x + dx, y, z + dz]]
    }
    pub fn empty(&self) -> bool {
        self.fire.as_ref().is_none_or(|f| f.meal.is_none())
            && self
                .kiln
                .as_ref()
                .is_none_or(|k| k.fuel.is_none() && k.due == 0)
            && self.input.iter().all(Option::is_none)
            && self.jobs.is_empty()
            && self.output.iter().all(Option::is_none)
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

fn consume(slots: &mut [Option<Stack>], id: u16, mut left: u16) -> u16 {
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

pub fn enqueue(
    jobs: &mut Vec<Job>,
    slots: &mut [Option<Stack>],
    recipe: &Recipe,
    owner: &str,
    now: i64,
    input: &mut [Option<Stack>],
    output: Option<&mut [Option<Stack>]>,
) -> Result<(), &'static str> {
    if jobs.len() >= CATALOG.inventory.jobs {
        return Err("Alle Auftragsplätze sind belegt.");
    }
    let ms = i64::from(if output.is_some() {
        recipe.bench_ms
    } else {
        recipe.hand_ms
    });
    if ms == 0 {
        return Err("Wähle einen anderen Herstellungsort.");
    }
    // Stage all sources so missing ingredients cannot consume a partial cost.
    let output = output.unwrap_or_default();
    let mut next_input = input.to_owned();
    let mut from_input = Vec::new();
    let mut next_output = output.to_owned();
    let mut next_slots = slots.to_owned();
    let mut from_output = Vec::new();
    for &[id, n] in &recipe.cost {
        let remaining = consume(&mut next_input, id, n);
        let left = consume(&mut next_output, id, remaining);
        if consume(&mut next_slots, id, left) != 0 {
            return Err("Es fehlen noch Zutaten.");
        }
        if !output.is_empty() {
            from_input.push(n - remaining);
            from_output.push(remaining - left);
        }
    }
    input.copy_from_slice(&next_input);
    output.copy_from_slice(&next_output);
    slots.copy_from_slice(&next_slots);
    jobs.push(Job {
        id: Uuid::new_v4().to_string(),
        owner: owner.into(),
        recipe: recipe.code,
        ms,
        end_ms: if jobs.is_empty() { now + ms } else { 0 },
        cost: recipe.cost.clone(),
        from_input,
        from_output,
        product: Stack {
            id: recipe.out,
            n: recipe.n,
        },
    });
    Ok(())
}

pub fn cancel(
    jobs: &mut Vec<Job>,
    slots: &mut [Option<Stack>],
    input: &mut [Option<Stack>],
    output: &mut [Option<Stack>],
    id: &str,
    owner: &str,
    now: i64,
) -> Result<Vec<Stack>, &'static str> {
    let i = jobs
        .iter()
        .position(|j| j.owner == owner && j.id == id)
        .ok_or("Das ist kein eigener Auftrag.")?;
    if i == 0 && jobs[0].end_ms <= now {
        return Err("Der Auftrag ist bereits fertig.");
    }
    let job = jobs.remove(i);
    if i == 0
        && let Some(next) = jobs.first_mut()
    {
        next.end_ms = now + next.ms
    }
    let mut excess = Vec::new();
    for (i, [id, n]) in job.cost.into_iter().enumerate() {
        let stored = job.from_input.get(i).copied().unwrap_or(0).min(n);
        let returned = deposit(input, Stack { id, n: stored });
        let n = n - stored;
        let reserved = job.from_output.get(i).copied().unwrap_or(0).min(n);
        let overflow = deposit(output, Stack { id, n: reserved });
        let n = n - reserved + overflow + returned;
        if n == 0 {
            continue;
        }
        let left = deposit(&mut slots[CATALOG.inventory.hotbar..], Stack { id, n });
        if left > 0 {
            excess.push(Stack { id, n: left })
        }
    }
    Ok(excess)
}

pub fn complete(
    jobs: &mut Vec<Job>,
    slots: &mut [Option<Stack>],
    now: i64,
    store: fn(&mut [Option<Stack>], Stack) -> u16,
) -> bool {
    let mut changed = false;
    while let Some(head) = jobs.first().filter(|j| j.end_ms <= now) {
        let mut next = slots.to_owned();
        if store(&mut next, head.product) > 0 {
            break;
        }
        slots.copy_from_slice(&next);
        let done = jobs.remove(0);
        if let Some(head) = jobs.first_mut() {
            head.end_ms = done.end_ms + head.ms;
        }
        changed = true;
    }
    changed
}
