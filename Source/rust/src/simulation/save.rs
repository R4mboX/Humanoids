use super::*;
use anyhow::Result;

impl Stats {
    pub fn fail(&self, err: anyhow::Error) {
        if !self.failed.swap(true, Relaxed) {
            eprintln!("Speicherfehler, Wartung erforderlich: {err:#}");
        }
        self.maintenance.store(true, Relaxed);
    }
}

impl Player {
    pub(super) fn snapshot(&mut self) {
        self.state.p = self.body.p;
        self.state.yaw = self.body.yaw;
        self.state.pitch = self.body.pitch;
    }
}

impl Game {
    pub(super) fn save(&mut self, stats: &Stats, force: bool) -> Result<()> {
        let request = stats.save_request.load(Relaxed);
        let wait = force || request != stats.save_done.load(Relaxed);
        if let Some(stream) = self.world.as_mut().and_then(|w| w.stream.as_mut()) {
            if wait || self.tick.is_multiple_of(CATALOG.timing.save_ticks) {
                for (id, p) in &mut self.players {
                    p.snapshot();
                    if p.state != p.checkpoint {
                        stream.dirty.players.insert(id.clone(), p.state.clone());
                        p.checkpoint.clone_from(&p.state);
                    }
                }
                let start = Instant::now();
                stream.commit(self.tick, wait)?;
                if wait {
                    stats
                        .save_us
                        .store(start.elapsed().as_micros() as u64, Relaxed);
                }
            } else {
                stream.confirmed(false)?;
            }
            stats.saved_tick.store(stream.saved_tick, Relaxed);
        }
        if wait {
            stats.save_done.store(request, Relaxed);
        }
        Ok(())
    }

    pub(super) fn retire(&mut self, stats: &Stats) {
        let maintenance = stats.maintenance.load(Relaxed);
        let leaving: Vec<String> = self
            .players
            .iter()
            .filter(|(_, p)| {
                maintenance || p.kicked || p.peer.stalled || p.peer.ordered.is_closed()
            })
            .map(|(id, _)| id.clone())
            .collect();
        if !leaving.is_empty()
            && let Err(err) = self.save(stats, true)
        {
            stats.fail(err);
        }
        for id in leaving {
            let mut player = self.players.remove(&id).unwrap();
            if maintenance {
                player
                    .peer
                    .send(reject("maintenance", "Der Server ist in Wartung."));
            }
            if player.peer.stalled {
                stats.overflow.fetch_add(1, Relaxed);
            }
            // A new HTTP handshake may have read the preceding committed state
            // just before this disconnect. Bridge that overlap for a short time.
            if player.ready {
                self.broadcast(social::presence(&player.name, false));
            }
            player.snapshot();
            self.recent.insert(id, (self.tick, player.state));
        }
        self.recent.retain(|_, (tick, _)| self.tick - *tick < 400);
    }
}
