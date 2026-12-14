use super::*;
use crate::{
    storage::save::Changes,
    world::{
        Position,
        atlas::{Request, Tiles},
        stream::Stream,
    },
};
use std::{
    collections::BTreeSet,
    sync::mpsc::{self as channel, TryRecvError},
};

#[derive(Default)]
pub(super) struct Atlas {
    pub epoch: u64,
    last: Option<Key>,
    nearby: BTreeMap<Key, Vec<u8>>,
    center_twice: Key,
    visible: BTreeSet<Key>,
    sent: BTreeSet<Key>,
    needed: BTreeSet<Key>,
    pending: Option<channel::Receiver<anyhow::Result<Tiles>>>,
}

impl Atlas {
    pub(super) fn opened(&self) -> bool {
        !self.visible.is_empty()
    }

    pub fn reset(&mut self) {
        *self = Self {
            epoch: self.epoch + 1,
            ..Default::default()
        };
    }

    pub fn view(&mut self, [x, z]: Key, [width, height]: [u8; 2], known: Vec<Key>) {
        self.pending = None;
        self.center_twice = [2 * x + i32::from(width) - 1, 2 * z + i32::from(height) - 1];
        self.visible.clear();
        self.needed.clear();
        let cached: BTreeSet<_> = known.into_iter().collect();
        for i in x..x + i32::from(width) {
            for j in z..z + i32::from(height) {
                let key = [i, j];
                self.visible.insert(key);
                if !cached.contains(&key) || !self.sent.contains(&key) {
                    self.needed.insert(key);
                }
            }
        }
    }

    pub fn visit(&mut self, owner: &str, p: Position, dirty: &mut Changes) {
        let [x, z] = [p[0], p[2]].map(|a| a.floor() as i32);
        if self.last == Some([x, z]) {
            return;
        }
        self.last = Some([x, z]);
        let radius = CATALOG.world.explore;
        let width = CATALOG.world.tile as i32;
        let bytes = (width * width / 8) as usize;
        let mut changed = BTreeSet::new();
        // Keep only nearby bits for deduplication. SQLite merges revisited areas.
        self.nearby.retain(|[i, j], _| {
            (i - x.div_euclid(width)).abs() <= 1 && (j - z.div_euclid(width)).abs() <= 1
        });
        for dz in -radius..=radius {
            let span = (radius * radius - dz * dz).isqrt();
            let row = (z + dz).rem_euclid(width) * width;
            for tx in (x - span).div_euclid(width)..=(x + span).div_euclid(width) {
                let at = [tx, (z + dz).div_euclid(width)];
                let bits = self.nearby.entry(at).or_insert_with(|| vec![0; bytes]);
                for i in (x - span - tx * width).max(0)..=(x + span - tx * width).min(width - 1) {
                    let index = (row + i) as usize;
                    let flag = 1 << (index % 8);
                    if bits[index / 8] & flag == 0 {
                        bits[index / 8] |= flag;
                        changed.insert(at);
                    }
                }
            }
        }
        for at in changed {
            let delta = dirty
                .exploration
                .entry((owner.to_owned(), at))
                .or_insert_with(|| vec![0; bytes]);
            for (dst, src) in delta.iter_mut().zip(&self.nearby[&at]) {
                *dst |= src
            }
            self.sent.remove(&at);
            if self.visible.contains(&at) {
                self.needed.insert(at);
            }
        }
    }

    fn poll(&mut self, stream: &Stream, owner: &str) -> anyhow::Result<Vec<Value>> {
        let mut out = Vec::new();
        if let Some(result) = &self.pending {
            let tiles = match result.try_recv() {
                Ok(data) => data?,
                Err(TryRecvError::Empty) => return Ok(out),
                Err(TryRecvError::Disconnected) => anyhow::bail!("Kartendienst ausgefallen"),
            };
            self.pending = None;
            if self.sent.len() > 512 {
                self.sent.clear()
            }
            for (at, tile) in tiles {
                if !self.needed.contains(&at) && self.visible.contains(&at) {
                    self.sent.insert(at);
                    out.push(tile);
                }
            }
        }
        if !self.needed.is_empty() {
            let mut keys: Vec<_> = self.needed.iter().copied().collect();
            let [cx, cz] = self.center_twice;
            keys.sort_unstable_by_key(|[x, z]| (x * 2 - cx).pow(2) + (z * 2 - cz).pow(2));
            keys.truncate(4);
            let cells = keys
                .iter()
                .map(|&at| {
                    (
                        at,
                        stream
                            .dirty
                            .exploration
                            .get(&(owner.to_owned(), at))
                            .cloned()
                            .unwrap_or_default(),
                    )
                })
                .collect();
            let (answer, pending) = channel::channel();
            if stream.map(Request {
                owner: owner.to_owned(),
                cells,
                answer,
            }) {
                for key in keys {
                    self.needed.remove(&key);
                }
                self.pending = Some(pending);
            }
        }
        Ok(out)
    }
}

impl Game {
    pub(super) fn send_maps(&mut self, stats: &Stats) {
        let Some(world) = &self.world else { return };
        let Some(stream) = &world.stream else { return };
        for p in self.players.values_mut() {
            if !p.ready || !p.state.death.is_empty() || p.peer.bulk.capacity() < 2 {
                continue;
            }
            match p.atlas.poll(stream, &p.owner) {
                Ok(tiles) if !tiles.is_empty() => {
                    // Same bounded FIFO as terrain, but only after terrain and with
                    // one slot kept free. The transport prioritizes movement.
                    let message =
                        json!({"t":"map","world":world.id,"epoch":p.atlas.epoch,"tiles":tiles});
                    if p.peer.bulk.try_send(Packet::Json(message)).is_err() {
                        p.atlas.sent.clear();
                        p.atlas.needed.clone_from(&p.atlas.visible);
                    }
                }
                Ok(_) => {}
                Err(error) => stats.fail(error),
            }
        }
    }
}
