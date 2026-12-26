//! Only this inbox crosses into the tick thread. The caller waits for an
//! acknowledgement, the simulation never waits for the caller.
use super::*;
use std::sync::mpsc as sync;

pub enum Command {
    Players,
    Message(Option<String>, String),
    Recall(String),
    Kick(String),
}
pub struct Request(
    pub Command,
    pub sync::SyncSender<Result<Value, &'static str>>,
);

impl Game {
    pub fn console(&mut self) -> mpsc::Sender<Request> {
        let (send, recv) = mpsc::channel(16);
        self.control = Some(recv);
        send
    }

    pub(super) fn commands(&mut self, stats: &Stats) {
        for _ in 0..4 {
            let Some(Request(command, reply)) = self
                .control
                .as_mut()
                .and_then(|inbox| inbox.try_recv().ok())
            else {
                break;
            };
            let _ = reply.try_send(self.command(command, stats));
        }
    }

    fn command(&mut self, command: Command, stats: &Stats) -> Result<Value, &'static str> {
        let target = match &command {
            Command::Players => {
                return Ok(Value::Array(
                    self.players
                        .values()
                        .map(|p| {
                            let ping = p.peer.ping.load(Relaxed);
                            json!({"name":p.name,"ready":p.ready,"p":p.body.p,"hp":p.state.hp,
                       "ping_us":(ping>0).then_some(ping),"jobs":p.state.jobs.len()})
                        })
                        .collect(),
                ));
            }
            Command::Message(None, text) => {
                self.announce(text);
                return Ok(json!({"sent":self.players.len()}));
            }
            Command::Message(Some(name), _) | Command::Recall(name) | Command::Kick(name) => name,
        };
        let id = self
            .players
            .iter()
            .find(|(_, p)| p.name.eq_ignore_ascii_case(target))
            .map(|(id, _)| id.clone())
            .ok_or("Spieler nicht verbunden.")?;
        let positions = self
            .players
            .iter()
            .filter(|(k, p)| **k != id && p.ready && p.state.death.is_empty())
            .map(|(_, p)| p.body.p)
            .collect();
        let p = self.players.get_mut(&id).unwrap();
        match command {
            Command::Kick(_) => {
                p.peer.send(reject(
                    "kick",
                    "server.kick",
                ));
                p.peer.input.close();
                p.kicked = true;
                self.retire(stats);
            }
            Command::Message(_, text) => p
                .peer
                .send(json!({"t":"chat","from":"Spielleitung","sender_id":"server.staff","text":text,"system":true})),
            Command::Recall(_) => {
                if !p.ready {
                    return Err("Die Figur lädt noch.");
                }
                let t = Turn {
                    deliveries: Vec::new(),
                    world: self.world.as_mut().ok_or("Keine Welt.")?,
                    drops: &mut self.drops,
                    now: now_ms(),
                    changes: Vec::new(),
                    messages: Vec::new(),
                    positions,
                };
                p.recall(&t)?;
                self.save(stats, true).map_err(|err| {
                    stats.fail(err);
                    "Speicherfehler."
                })?;
            }
            Command::Players => unreachable!(),
        }
        if stats.failed.load(Relaxed) {
            return Err("Speicherfehler.");
        }
        Ok(json!({}))
    }
}
