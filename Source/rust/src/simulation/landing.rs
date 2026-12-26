//! Reserve on the simulation thread. Only the terrain worker generates chunks.
use super::*;
use crate::world::{Position, address, grove, ship::Ship, stream};

pub(super) fn welcome(world: &World, id: &str, p: Position, tick: u64) -> Value {
    json!({"t":"welcome","sea":world.sea,"now":now_ms(),"initial_chunks":stream::FIRST,
        "pod":world.ships.get(id).is_some_and(|ship| ship.closed),
        "world":world.id,"self":id,"p":p,"tick":tick,"version":VERSION,
        "protocol":WIRE.protocol,"catalog":WIRE.catalog})
}

#[derive(Clone, Copy)]
pub(super) enum Respawn {
    Death,
    Reset { rev: u64 },
}

impl Respawn {
    pub(super) fn validate(self, state: &PlayerState) -> Result<(), &'static str> {
        match self {
            Self::Death if state.death.is_empty() => Err("Du lebst noch."),
            Self::Reset { rev } if !state.death.is_empty() || state.inv_rev != rev => {
                Err("Zurücksetzen abgebrochen. Prüfe deinen Rucksack.")
            }
            _ => Ok(()),
        }
    }
}

impl Player {
    pub(super) fn landing_area(&self, world: &World) -> Option<Vec<Key>> {
        if let Some(ship) = &self.state.ship {
            return Some(stream::around(
                stream::center(ship.pod()),
                1,
                0.,
                stream::FIRST,
            ));
        }
        let at = *stream::around(stream::center(world.spawn), 7, 0., 160).get(self.landing_zone)?;
        Some(stream::around(at, 1, 0., stream::FIRST))
    }

    // A previous character can need a first landing after death or reset. Use the same
    // search as for new arrivals and reserve the site only on the simulation thread.
    fn prepare_ship(
        &mut self,
        world: &World,
        players: &[Position],
    ) -> Result<Option<Ship>, &'static str> {
        let keys = self
            .landing_area(world)
            .ok_or("Kein freier Landeplatz gefunden. Bitte versuche es später erneut.")?;
        if !keys.iter().all(|key| world.chunks.contains_key(key)) {
            return Ok(None);
        }
        if let Some(ship) = &self.state.ship {
            return Ok(Some(ship.clone()));
        }
        let Some(at) = site(world, &keys, players) else {
            self.landing_zone += 1;
            return Ok(None);
        };
        Ok(Some(Ship {
            at,
            name: self.name.clone(),
            yaw: 0,
            damaged: true,
            engines: false,
            closed: true,
        }))
    }

    pub(super) fn land(&mut self, world: &mut World, players: &[Position], tick: u64) {
        let ship = match self.prepare_ship(world, players) {
            Ok(Some(ship)) => ship,
            Ok(None) => return,
            Err(reason) => {
                self.peer.send(reject("spawn", reason));
                self.kicked = true;
                return;
            }
        };
        let p = ship.pod();
        self.body = Body::from_position(p);
        self.body.yaw = -std::f64::consts::FRAC_PI_2;
        self.state.needs_ship = false;
        self.state.ship = Some(ship.clone());
        world.ships.insert(self.owner.clone(), ship);
        self.peer.send(welcome(world, &self.owner, p, tick));
    }

    pub(super) fn try_respawn(&mut self, t: &mut Turn) {
        let Some((uid, reason)) = self.pending_respawn.take() else {
            return;
        };
        // Loading a distant ship can span many ticks. A changed inventory
        // invalidates the reset confirmation before any progress is cleared.
        let outcome = match reason
            .validate(&self.state)
            .and_then(|_| self.prepare_ship(t.world, &t.positions))
        {
            Ok(None) => {
                self.pending_respawn = Some((uid, reason));
                return;
            }
            Ok(Some(ship)) => self.respawn(t, ship, reason),
            Err(reason) => Err(reason),
        };
        self.landing_zone = 0;
        self.result(uid, outcome);
    }

    pub(super) fn send_ships(&mut self, world: &World) {
        let center = stream::center(self.body.p);
        let r = i32::from(self.radius) + 1;
        let visible = world.ships.iter().filter(|(_, s)| {
            let [x, _, z] = s.at;
            (x.div_euclid(16) - center[0]).abs() <= r && (z.div_euclid(16) - center[1]).abs() <= r
        });
        if !self.sent_ships.iter().eq(visible.clone()) {
            let nearby: BTreeMap<_, _> = visible.map(|(id, s)| (id.clone(), s.clone())).collect();
            self.peer
                .send(json!({"t":"ships","world":world.id,"ships":nearby}));
            self.sent_ships = nearby;
        }
    }
}

fn site(world: &World, keys: &[Key], players: &[Position]) -> Option<Cell> {
    // Cache the top of each column once per search tile. Reject water, edits
    // and overhangs. Only the outer wing tips may overhang a one-block slope.
    let [cx, cz] = keys[0];
    let (left, back) = (cx * 16 - 5, cz * 16 - 5);
    let mut floor = [[0; 26]; 26];
    for (i, row) in floor.iter_mut().enumerate() {
        for (j, h) in row.iter_mut().enumerate() {
            let (x, z) = (left + i as i32, back + j as i32);
            let (key, column) = address([x, 0, z])?;
            let chunk = &world.chunks[&key];
            for y in (0..CATALOG.world.height).rev() {
                let idx = column + 256 * y;
                let id = chunk.blocks[idx];
                if id == 0 {
                    continue;
                }
                if matches!(id, 1..=4 | 6 | 7 | 17)
                    && y + 5 < CATALOG.world.height
                    && !chunk.edited.contains(&idx)
                {
                    *h = y as i32 + 1;
                }
                break;
            }
        }
    }
    let mut objects = Vec::new();
    for key in keys {
        let c = &world.chunks[key];
        for obj in &c.objects {
            let [x, _, z] = grove::pos(obj);
            objects.push((x, z, if obj["kind"] == 0 { 1.8 } else { 0.25 }));
        }
        for &[x, _, z, r, _] in &c.obstacles {
            objects.push((x, z, r));
        }
    }
    let mut candidates: Vec<_> = (5usize..21)
        .flat_map(|i| (5usize..21).map(move |j| (i, j)))
        .collect();
    candidates.sort_by_key(|&(i, j)| i.abs_diff(13).pow(2) + j.abs_diff(13).pow(2));
    for (i, j) in candidates {
        let (x, y, z) = (left + i as i32, floor[i][j], back + j as i32);
        if y < 2
            || world
                .ships
                .values()
                .any(|s| (s.at[0] - x).abs() < 12 && (s.at[2] - z).abs() < 12)
        {
            continue;
        }
        let near = |a: f64, b: f64, r: f64| {
            (a - f64::from(x)).abs() < 5. + r && (b - f64::from(z)).abs() < 5. + r
        };
        if players.iter().any(|p| near(p[0], p[2], 0.5))
            || objects.iter().any(|&(a, b, r)| near(a, b, r))
        {
            continue;
        }
        let ok = (i - 5..i + 5).all(|a| {
            (j - 5..j + 5).all(|b| {
                let h = floor[a][b];
                h == y || (h == y - 1 && (a < i - 3 || b < j - 3 || b >= j + 3))
            })
        });
        if !ok {
            continue;
        }
        if world
            .workshops
            .cells
            .keys()
            .any(|&[a, _, b]| near(f64::from(a) + 0.5, f64::from(b) + 0.5, 0.))
        {
            continue;
        }
        return Some([x, y, z]);
    }
    None
}
