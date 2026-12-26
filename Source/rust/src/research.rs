//! Research uses an absolute server deadline so leaving the laboratory or
//! restarting the server cannot restart the timer or charge the player again.
use crate::{CATALOG, crafting, storage::PlayerState};
use serde::{Deserialize, Serialize};

#[derive(Clone, PartialEq, Deserialize, Serialize)]
pub struct Project {
    pub id: String,
    pub end_ms: i64,
}

impl PlayerState {
    pub fn migrate_fishing(&mut self) {
        if let Some(level) = self.legacy_fishing_level.take() {
            for node in &CATALOG.research {
                if node.fishing_height.is_some() && node.level <= level.min(4) {
                    self.researched.insert(node.id.clone());
                }
            }
            self.inv_rev += 1;
        }
    }

    // A project may predate its quest (including migrated levels).
    pub fn sync_research_quests(&mut self) {
        for quest in &CATALOG.quests {
            if self.quests.get(&quest.id).copied().unwrap_or_default() >= quest.goal {
                continue;
            }
            let crate::QuestTarget::Research(node) = &quest.target else {
                break;
            };
            if !self.researched.contains(node) {
                break;
            }
            self.quests.insert(quest.id.clone(), quest.goal);
        }
    }

    pub fn credit_delivery(&mut self, result: crafting::Delivery) -> bool {
        if !crafting::credit(&mut self.quests, result) {
            return false;
        }
        self.sync_research_quests();
        self.inv_rev += 1;
        true
    }

    pub fn fishing_height(&self) -> f64 {
        CATALOG
            .research
            .iter()
            .filter(|node| self.researched.contains(&node.id))
            .filter_map(|node| node.fishing_height)
            .fold(CATALOG.fishing_height, f64::max)
    }

    pub fn start_research(&mut self, id: &str, now: i64) -> Result<(), &'static str> {
        if self.research.is_some() {
            return Err("server.research_busy");
        }
        let node = CATALOG
            .research
            .iter()
            .find(|node| {
                node.id == id
                    && !self.researched.contains(id)
                    && node
                        .requires
                        .iter()
                        .all(|key| self.researched.contains(key))
            })
            .ok_or("server.research")?;
        let mut slots = self.slots.clone();
        for &[item, amount] in &node.cost {
            if crafting::consume(&mut slots, item, amount) != 0 {
                return Err("server.material");
            }
        }
        self.slots = slots;
        self.research = Some(Project {
            id: node.id.clone(),
            end_ms: now + i64::from(node.duration_ms),
        });
        self.inv_rev += 1;
        Ok(())
    }

    pub fn finish_research(&mut self, now: i64) {
        if let Some(project) = self.research.take_if(|job| job.end_ms <= now) {
            self.researched.insert(project.id);
            self.sync_research_quests();
            self.inv_rev += 1;
        }
    }
}
