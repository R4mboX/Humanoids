use super::*;

#[derive(Clone, Default, Deserialize, Serialize)]
pub struct Kiln {
    pub fuel: Option<Stack>,
    // Fuel and material for the current firing are reserved at start.
    pub left: i64,
    pub due: i64,
    pub product: u16,
    // Existing saves finish the paid product before waiting for a selection.
    #[serde(default)]
    pub recipe: u16,
}

impl Kiln {
    pub fn valid(&self, input: &[Option<Stack>]) -> bool {
        self.fuel
            .is_none_or(|s| s.valid() && matches!(s.id, 80 | 98))
            && (self.recipe == 0 || CATALOG.smelts.iter().any(|r| r.out == self.recipe))
            && (0..=360000).contains(&self.left)
            && self.left % 30000 == 0
            && ((self.product == 0 && self.due == 0)
                || (self.due > 0 && CATALOG.smelts.iter().any(|r| r.out == self.product)))
            && input
                .iter()
                .flatten()
                .all(|s| s.valid() && Self::accepts(s.id))
    }
    fn accepts(id: u16) -> bool {
        CATALOG
            .smelts
            .iter()
            .any(|r| r.cost.iter().any(|c| c[0] == id))
    }
    pub fn until(&self, input: &[Option<Stack>], output: &[Option<Stack>]) -> i64 {
        let mut k = self.clone();
        let (mut src, mut dst) = (input.to_vec(), output.to_vec());
        let mut end = 0;
        while k.due > 0 {
            end = k.due;
            if !k.advance(&mut src, &mut dst, end) {
                break;
            }
        }
        end
    }

    pub fn advance(
        &mut self,
        input: &mut [Option<Stack>],
        output: &mut [Option<Stack>],
        now: i64,
    ) -> bool {
        let mut changed = false;
        let mut start = now;
        loop {
            if self.due != 0 {
                if self.due > now
                    || deposit(
                        output,
                        Stack {
                            id: self.product,
                            n: 1,
                        },
                    ) != 0
                {
                    break;
                }
                start = self.due;
                self.due = 0;
                self.product = 0;
                changed = true;
            }
            if self.left == 0 && self.fuel.is_none() {
                break;
            }
            let Some(r) = CATALOG.smelts.iter().find(|r| r.out == self.recipe) else {
                break;
            };
            if Fire::space(output, r.out) == 0
                || !r.cost.iter().all(|&[id, n]| {
                    input
                        .iter()
                        .flatten()
                        .filter(|v| v.id == id)
                        .map(|v| v.n)
                        .sum::<u16>()
                        >= n
                })
            {
                break;
            }
            if self.left == 0 {
                let f = self.fuel.as_mut().unwrap();
                self.left = if f.id == 98 { 360000 } else { LOG_MS };
                f.n -= 1;
                if f.n == 0 {
                    self.fuel = None;
                }
            }
            for &[id, n] in &r.cost {
                consume(input, id, n);
            }
            self.left -= 30000;
            self.product = r.out;
            self.due = start + 30000;
            changed = true;
        }
        changed
    }
}

impl Bench {
    pub fn kiln(base: Cell, turn: usize) -> Self {
        let mut b = Self::new(base, turn);
        b.kiln = Some(Kiln::default());
        b.input.resize(4, None);
        b.output.truncate(4);
        b
    }
    pub fn transfer(
        &mut self,
        slots: &mut [Option<Stack>],
        a: &serde_json::Value,
    ) -> Result<(), &'static str> {
        let slot = a["slot"].as_u64().ok_or("Ungültiges Fach.")? as usize;
        let put = a["put"] == true;
        let is_kiln = self.kiln.is_some();
        let storage = if let Some(k) = &mut self.kiln {
            if a["fuel"] == true {
                std::slice::from_mut(&mut k.fuel)
            } else {
                self.input.as_mut_slice()
            }
        } else {
            self.input.as_mut_slice()
        };
        let (source, dest) = if put {
            (slots, storage)
        } else {
            (storage, &mut slots[CATALOG.inventory.hotbar..])
        };
        let cell = source.get_mut(slot).ok_or("Ungültiges Fach.")?;
        let mut stack = cell.ok_or("Das Fach ist leer.")?;
        if put
            && is_kiln
            && !(if a["fuel"] == true {
                matches!(stack.id, 80 | 98)
            } else {
                Kiln::accepts(stack.id)
            })
        {
            return Err("Dieser Gegenstand passt nicht in den Ofen.");
        }
        if a["single"] == true {
            stack.n = 1;
        }
        let moved = stack.n - deposit(dest, stack);
        if moved == 0 {
            if put && is_kiln && a["fuel"] == true {
                return Err(if dest[0].is_some_and(|s| s.id != stack.id) {
                    "Nimm zuerst den anderen Brennstoff heraus."
                } else {
                    "Das Brennstofffach ist voll."
                });
            }
            return Err("Kein passender Platz frei.");
        }
        cell.as_mut().unwrap().n -= moved;
        if cell.unwrap().n == 0 {
            *cell = None;
        }
        Ok(())
    }
}
