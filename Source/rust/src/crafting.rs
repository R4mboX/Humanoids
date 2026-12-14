//! One FIFO per character or two-cell workbench. Ingredients leave the inventory
//! when a job is queued. A full destination holds the completed job at the front.
use crate::{CATALOG, Recipe, items::deposit, storage::Stack, world::Cell};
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
    pub product: Stack,
}

const LOG_MS: i64 = 180_000;
const FULL: &str = "Ausgabe voll. Nimm zuerst etwas heraus.";
const EMPTY: &str = "Kein Brennstoff vorhanden. Lege Holz nach.";

/// Wood includes the current log. A running fire stores the next deadline,
/// a paused one stores the unspent milliseconds of that same log.
#[derive(Clone, Deserialize, Serialize)]
pub struct Fire {
    pub wood: u16,
    pub left: i64,
    pub due: i64,
}

impl Fire {
    fn room(output: &[Option<Stack>]) -> u16 {
        let id = CATALOG.ids["coal"];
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
    pub fn until(&self, output: &[Option<Stack>]) -> i64 {
        let count = self.wood.min(Self::room(output));
        if self.due == 0 || count == 0 {
            0
        } else {
            self.due + i64::from(count - 1) * LOG_MS
        }
    }
    pub fn advance(&mut self, output: &mut [Option<Stack>], now: i64) -> bool {
        if self.due == 0 || now < self.due {
            return false;
        }
        while self.due > 0 && self.due <= now {
            if self.wood == 0
                || deposit(
                    output,
                    Stack {
                        id: CATALOG.ids["coal"],
                        n: 1,
                    },
                ) != 0
            {
                self.due = 0;
                break;
            }
            self.wood -= 1;
            self.left = LOG_MS;
            self.due = if self.wood > 0 && Self::room(output) > 0 {
                self.due + LOG_MS
            } else {
                0
            };
        }
        true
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
            "ignite" if self.due == 0 => self.due = now + self.left,
            "extinguish" if self.due > now => {
                self.left = self.due - now;
                self.due = 0;
            }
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
            base,
            turn,
            jobs: Vec::new(),
            output: vec![None; CATALOG.inventory.output],
        }
    }
    pub fn campfire(base: Cell, fresh: bool) -> Self {
        let mut b = Self::new(base, 0);
        b.fire = Some(Fire {
            wood: if fresh { 4 } else { 0 },
            left: LOG_MS,
            due: 0,
        });
        b.output.truncate(4);
        b
    }
    pub fn footprint(&self) -> Vec<Cell> {
        if self.fire.is_some() {
            return vec![self.base];
        }
        let [x, y, z] = self.base;
        let [dx, dz] = CATALOG.shapes.workbench[self.turn];
        vec![self.base, [x + dx, y, z + dz]]
    }
    pub fn empty(&self) -> bool {
        self.jobs.is_empty() && self.output.iter().all(Option::is_none)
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

pub fn enqueue(
    jobs: &mut Vec<Job>,
    slots: &mut [Option<Stack>],
    recipe: &Recipe,
    owner: &str,
    now: i64,
    bench: bool,
) -> Result<(), &'static str> {
    if jobs.len() >= CATALOG.inventory.jobs {
        return Err("Alle Auftragsplätze sind belegt.");
    }
    let ms = i64::from(if bench {
        recipe.bench_ms
    } else {
        recipe.hand_ms
    });
    if ms == 0 {
        return Err("Wähle einen anderen Herstellungsort.");
    }
    if !recipe.cost.iter().all(|&[id, n]| {
        slots
            .iter()
            .flatten()
            .filter(|s| s.id == id)
            .map(|s| s.n)
            .sum::<u16>()
            >= n
    }) {
        return Err("Es fehlen noch Zutaten.");
    }
    for &[id, mut left] in &recipe.cost {
        for slot in slots.iter_mut() {
            if let Some(s) = slot
                && s.id == id
            {
                let taken = s.n.min(left);
                s.n -= taken;
                left -= taken;
                if s.n == 0 {
                    *slot = None
                }
                if left == 0 {
                    break;
                }
            }
        }
    }
    jobs.push(Job {
        id: Uuid::new_v4().to_string(),
        owner: owner.into(),
        recipe: recipe.code,
        ms,
        end_ms: if jobs.is_empty() { now + ms } else { 0 },
        cost: recipe.cost.clone(),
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
    for [id, n] in job.cost {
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
