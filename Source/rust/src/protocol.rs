//! Transport-independent admission and message classes.
use super::{CATALOG, VERSION};
use serde::Deserialize;
use std::sync::LazyLock;

#[derive(Deserialize)]
pub struct Limits {
    pub client_bytes: usize,
    pub server_bytes: usize,
    pub text_chars: usize,
    pub id_bytes: usize,
    pub view_chunks: u8,
    pub input_window: usize,
    pub input_ms: u16,
    pub max_world_axis: i32,
}

#[derive(Deserialize)]
pub struct Protocol {
    pub protocol: u16,
    pub catalog: u16,
    pub minimum_client: String,
    pub limits: Limits,
    replaceable: Vec<String>,
}

pub static WIRE: LazyLock<Protocol> = LazyLock::new(|| {
    let spec: Protocol = serde_json::from_str(include_str!("../../contracts/protocol.json"))
        .expect("Netzwerkprotokoll");
    assert_eq!(spec.catalog, CATALOG.schema);
    assert!(release(&spec.minimum_client).unwrap() <= release(VERSION).unwrap());
    spec
});

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Platform {
    Web,
    Linux,
    Windows,
}

#[derive(Deserialize)]
pub struct Join {
    pub version: String,
    pub protocols: Vec<u16>,
    pub platform: Platform,
    pub catalog: u16,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Delivery {
    Ordered,
    Latest,
}

pub(crate) fn release(version: &str) -> Option<[u32; 3]> {
    let mut values = version.split('.');
    let mut parts = [0; 3];
    for part in &mut parts {
        let s = values.next()?;
        if (s.starts_with('0') && s.len() > 1) || !s.bytes().all(|n| n.is_ascii_digit()) {
            return None;
        }
        *part = s.parse().ok()?;
    }
    values.next().is_none().then_some(parts)
}

impl Protocol {
    pub fn delivery(&self, message: &str) -> Delivery {
        if self.replaceable.iter().any(|name| name == message) {
            Delivery::Latest
        } else {
            Delivery::Ordered
        }
    }

    pub fn accepts_version(&self, version: &str) -> bool {
        release(version).is_some_and(|v| v >= release(&self.minimum_client).unwrap())
    }

    pub fn negotiate(&self, offer: &Join) -> Result<u16, &'static str> {
        if offer.protocols.contains(&self.protocol)
            && offer.catalog == self.catalog
            && self.accepts_version(&offer.version)
        {
            return Ok(self.protocol);
        }
        Err(match offer.platform {
            Platform::Web => "server.update_web",
            _ => "server.update_launcher",
        })
    }
}

#[derive(Deserialize)]
#[serde(tag = "t", rename_all = "snake_case")]
pub enum Client {
    Join(Join),
    Ready {
        world: String,
    },
    Ping {
        seq: u64,
    },
    View {
        radius: u8,
    },
    Sync {
        world: String,
        at: [i32; 2],
    },
    Map {
        world: String,
        epoch: u64,
        at: [i32; 2],
        size: [u8; 2],
        #[serde(default)]
        known: Vec<[i32; 2]>,
    },
    Chat {
        uid: String,
        text: String,
    },
    Swing,
    Fish {
        op: String,
        ms: u16,
        #[serde(default)]
        bite: i64,
    },
    Contact {
        uid: String,
        strike: u16,
    },
    Input(Input),
    Action {
        uid: String,
        kind: String,
        args: serde_json::Value,
    },
}

#[derive(Clone, Copy, Default, Deserialize)]
pub struct Input {
    pub seq: u64,
    pub span_ms: f64,
    #[serde(default)]
    pub reset: bool,
    pub x: i8,
    pub z: i8,
    pub yaw: f64,
    pub pitch: f64,
    pub jump: bool,
    pub run: bool,
    pub slow: bool,
    pub active: bool,
    pub slot: u8,
}

pub const MAX_INT: u64 = (1_u64 << 53) - 1;

impl Client {
    pub fn valid(&self) -> bool {
        let limits = &WIRE.limits;
        let identifier = |value: &str| !value.is_empty() && value.len() <= limits.id_bytes;
        match self {
            Self::Join(offer) => offer.protocols.len() <= 16 && offer.version.len() <= 32,
            Self::Ready { world } => identifier(world),
            Self::Ping { seq } => *seq <= MAX_INT,
            Self::View { radius } => (1..=limits.view_chunks).contains(radius),
            Self::Sync { at, world } => {
                identifier(world)
                    && at.iter().all(|n| {
                        n.unsigned_abs()
                            <= limits.max_world_axis as u32 / CATALOG.world.width as u32
                    })
            }
            Self::Map {
                world,
                at,
                size,
                known,
                ..
            } => {
                identifier(world)
                    && at.iter().all(|n| {
                        n.unsigned_abs()
                            <= limits.max_world_axis as u32 / CATALOG.world.tile as u32 + 16
                    })
                    && size.iter().all(|n| *n <= 16)
                    && known.len() <= 256
            }
            Self::Chat { uid, .. } => identifier(uid),
            Self::Swing => true,
            Self::Fish { op, ms, bite } => {
                matches!(
                    op.as_str(),
                    "hold" | "release" | "reel" | "hook" | "raise" | "lower"
                ) && *ms <= 3000
                    && (0..=MAX_INT as i64).contains(bite)
            }
            Self::Contact { uid, strike } => identifier(uid) && *strike > 0,
            Self::Input(i) => {
                i.seq <= MAX_INT
                    && (0.0..=f64::from(limits.input_ms)).contains(&i.span_ms)
                    && (-1..=1).contains(&i.x)
                    && (-1..=1).contains(&i.z)
                    && i.yaw.abs() < 1e6
                    && i.pitch.abs() <= 1.58
                    && i.slot <= 9
            }
            Self::Action { uid, kind, args } => {
                identifier(uid) && identifier(kind) && args.is_object()
            }
        }
    }
}

/// Wire 11 still has readers which display German fallback fields directly.
/// Game logic and saved action results use only the stable identifier.
pub fn legacy(id: &str) -> &str {
    static MESSAGES: LazyLock<std::collections::HashMap<String, String>> = LazyLock::new(|| {
        include_str!("../../locales/de.po")
            .split("\n\n")
            .filter_map(|entry| {
                let (id, value) = entry.strip_prefix("msgid ")?.split_once("\nmsgstr ")?;
                if !id.starts_with("\"server.") {
                    return None;
                }
                Some((
                    serde_json::from_str(id).ok()?,
                    serde_json::from_str(value.trim()).ok()?,
                ))
            })
            .collect()
    });
    MESSAGES.get(id).map_or(id, String::as_str)
}

pub fn reject(code: &str, reason: &str) -> serde_json::Value {
    serde_json::json!({"t":"reject","code":code,"reason":legacy(reason),"message_id":reason,"params":{},
        "minimum":WIRE.minimum_client,"protocol":WIRE.protocol})
}

/// Bulk traffic is FIFO, independent from action results and movement.
pub enum Packet {
    Json(serde_json::Value),
    Terrain {
        world: String,
        at: [i32; 2],
        rev: u64,
        current: [[i8; 2]; 9],
        blocks: std::sync::Arc<[u16]>,
        objects: Vec<serde_json::Value>,
    },
}

impl Packet {
    // Serialization and RLE run in the consumer, outside the fixed simulation step.
    pub fn split(self) -> std::collections::VecDeque<serde_json::Value> {
        use serde_json::json;
        let mut parts = std::collections::VecDeque::new();
        match self {
            Self::Json(value) => parts.push_back(value),
            Self::Terrain {
                world,
                at,
                rev,
                blocks,
                current,
                objects,
            } => {
                let runs = crate::encode_blocks(&blocks);
                let groups = runs.chunks(4096);
                let count = groups.len();
                for (i, data) in groups.enumerate() {
                    let mut part = json!({"t":"chunk","world":world,"at":at,"rev":rev,
                        "part":i,"parts":count,"data":data});
                    if i == 0 && current.iter().any(|v| *v != [0, 0]) {
                        part["current"] = json!(current);
                    }
                    parts.push_back(part);
                }
                let mut batches = vec![Vec::new()];
                let mut bytes = 0;
                for object in objects {
                    let len = object.to_string().len() + 1;
                    if bytes > 0 && bytes + len > 24576 {
                        batches.push(Vec::new());
                        bytes = 0;
                    }
                    bytes += len;
                    batches.last_mut().unwrap().push(object);
                }
                let count = batches.len();
                for (i, items) in batches.into_iter().enumerate() {
                    parts.push_back(json!({"t":"objects","world":world,"at":at,"rev":rev,
                        "part":i,"parts":count,"objects":items}));
                }
            }
        }
        parts
    }
}
