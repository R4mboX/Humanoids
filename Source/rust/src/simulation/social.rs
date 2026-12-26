//! Reliable short messages and replaceable, viewer-specific motion snapshots.
use super::*;
use crate::{items::distance, world::stream::center};
use std::collections::VecDeque;

#[derive(Default)]
pub(super) struct Chat {
    times: VecDeque<(i64, String)>,
    pending: VecDeque<Value>,
    warning_until: i64,
}

fn message(from: &str, text: &str, system: bool) -> Value {
    json!({"t":"chat","from":from,"text":text,"system":system})
}

pub(super) fn presence(name: &str, joined: bool) -> Value {
    let id = if joined {
        "server.joined"
    } else {
        "server.left"
    };
    json!({"t":"chat","from":crate::protocol::legacy("server.world"),"sender_id":"server.world",
        "text":crate::protocol::legacy(id).replace("{name}",name),"system":true,
        "message_id":id,"params":{"name":name}})
}

impl Chat {
    fn push(&mut self, line: Value) {
        if self.pending.len() >= 60 {
            self.pending.pop_front();
        }
        self.pending.push_back(line);
    }

    pub(super) fn flush(&mut self, peer: &mut Peer) {
        for _ in 0..4 {
            if peer.ordered.capacity() <= 4 {
                break;
            }
            let Some(line) = self.pending.pop_front() else {
                break;
            };
            peer.send(line)
        }
    }

    pub(super) fn say(&mut self, t: &mut Turn, name: &str, uid: String, raw: String) {
        if raw.encode_utf16().count() > WIRE.limits.text_chars {
            return;
        }
        let clean:String=raw.chars().map(|c| if c.is_control() ||
            matches!(c,'\u{200b}'..='\u{200f}'|'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}'){' '}else{c}).collect();
        let text = clean.split_whitespace().collect::<Vec<_>>().join(" ");
        if text.is_empty() {
            return;
        }
        self.times.retain(|(at, _)| t.now - *at < 5000);
        if self.times.iter().any(|(_, id)| id == &uid) {
            return;
        }
        if self.times.len() >= 4 {
            if t.now >= self.warning_until {
                self.push(json!({"t":"chat","system":true,"from":"Server","sender_id":"server.sender",
                    "text":crate::protocol::legacy("server.chat_wait"),"message_id":"server.chat_wait","params":{}}));
                self.warning_until = t.now + 1000;
            }
            return;
        }
        self.times.push_back((t.now, uid));
        t.messages.push(message(name, &text, false));
    }
}

impl Player {
    fn avatar(&self, world: &World, now: i64) -> Value {
        let input = self.clock.keys;
        let active = input.active && now - self.last_input < 360;
        let work = match self.task.as_ref().map(|t| &t.work) {
            Some(Work::Eat(_)) => "eat",
            Some(Work::Break(_)) => "mine",
            None if now - self.gesture.1 < 340
                && !matches!(self.gesture.0.as_str(), "mine" | "eat") =>
            {
                &self.gesture.0
            }
            _ => "",
        };
        let [x, y, z] = self.body.p.map(|a| a.floor() as i32);
        json!({
            "id":self.owner,"name":self.name,"body":self.body,
            "dead":!self.state.death.is_empty(),"air":self.state.air,
            "incarnation":self.incarnation,"run":active&&input.run,"slow":active&&input.slow,
            "swim":world.get([x,y+1,z])==Some(CATALOG.ids["water"]),
            "work":work,"started":self.gesture.1,"eating":work=="eat",
            "line":self.fishing.line,"haul":self.fishing.haul,
            "hand":self.state.hand(),"gear":self.state.gear
        })
    }
}

impl Game {
    pub(super) fn broadcast(&mut self, message: Value) {
        for player in self.players.values_mut().filter(|p| p.ready) {
            player.chat.push(message.clone());
        }
    }

    pub fn announce(&mut self, text: &str) {
        self.broadcast(message("Server", text, true));
    }

    pub(super) fn frames(&mut self, now: i64, stats: &Stats) {
        let Some(world) = &self.world else { return };
        let mut avatars = Vec::new();
        let mut markers = Vec::new();
        let mapping = self.players.values().any(|p| p.atlas.opened());
        for p in self.players.values().filter(|p| p.ready) {
            let alive = p.state.death.is_empty();
            if mapping && alive {
                markers.push(json!({"id":p.owner,"name":p.name,"p":p.body.p,"yaw":p.body.yaw}));
            }
            avatars.push((p.owner.clone(), p.body.p, alive, p.avatar(world, now)));
        }
        stats.players.store(avatars.len() as u64, Relaxed);
        for p in self.players.values_mut().filter(|p| p.ready) {
            let drops = p.local_drops(&self.drops, now);
            let players: Vec<_> = avatars
                .iter()
                .filter(|(id, pos, alive, _)| {
                    id == &p.owner
                        || (*alive
                            && distance(p.body.p, *pos) < 65.
                            && p.known.get(&center(*pos)).is_some_and(|&n| n > 0)
                            && p.view.contains(&center(*pos)))
                })
                .map(|(_, _, _, actor)| actor)
                .collect();
            let pins = if p.atlas.opened() {
                markers.as_slice()
            } else {
                &[]
            };
            p.peer.send(
                json!({"t":"frame","now":now,"drops":drops,"tick":self.tick,"markers":pins,
                    "seq":p.clock.confirmed,"discarded":p.clock.discarded,"players":players}),
            );
        }
    }
}
