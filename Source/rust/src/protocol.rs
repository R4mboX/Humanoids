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

fn release(version: &str) -> Option<[u32; 3]> {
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

    pub fn negotiate(&self, offer: &Join) -> Result<u16, &'static str> {
        if offer.protocols.contains(&self.protocol)
            && offer.catalog == self.catalog
            && release(&offer.version)
                .is_some_and(|version| version >= release(&self.minimum_client).unwrap())
        {
            return Ok(self.protocol);
        }
        Err(match offer.platform {
            Platform::Web => "Spielversion passt nicht zum Server. Bitte die Seite neu laden.",
            _ => "Spielversion passt nicht zum Server. Bitte im Launcher nach Updates suchen.",
        })
    }
}
