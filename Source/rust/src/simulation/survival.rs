use super::*;

#[derive(Default)]
pub(super) struct Survival {
    healing_ms: u64,
    last: Option<(u8, f64, u8, String)>,
}

impl Player {
    /// Only live simulation ticks count. Persist fractions of the 15 second interval.
    pub(super) fn hunger(&mut self) {
        let s = &mut self.state;
        let timing = &CATALOG.timing;
        if s.food > 0 {
            s.food_ms += timing.step_ms;
            if s.food_ms >= timing.food_ms {
                s.food -= 1;
                s.food_ms %= timing.food_ms;
            }
        }
        self.body.starving = s.food == 0;
    }

    pub(super) fn regenerate(&mut self) {
        let s = &mut self.state;
        if s.hp >= 100 || s.air <= 0. || s.food == 0 || !s.death.is_empty() {
            self.survival.healing_ms = 0;
            return;
        }
        self.survival.healing_ms += CATALOG.timing.step_ms;
        if self.survival.healing_ms >= CATALOG.timing.heal_ms {
            s.hp += 1;
            self.survival.healing_ms = 0;
        }
    }

    pub(super) fn vitals(&mut self) {
        if !self.ready {
            return;
        }
        let s = &self.state;
        let values = (s.hp, s.air, s.food, s.death.clone());
        if self.survival.last.as_ref() != Some(&values) {
            self.peer
                .send(json!({"t":"vitals","hp":s.hp,"air":s.air,"food":s.food,"death":s.death}));
            self.survival.last = Some(values);
        }
    }
}
