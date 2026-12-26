use anyhow::{Context, Result, ensure};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fmt;
use std::str::FromStr;

pub const CHANNEL: &str = "https://github.com/R4mboX/Humanoids/releases/latest/download";
pub const RELEASES: &str = "https://github.com/R4mboX/Humanoids/releases/download";
pub const PLATFORM: &str = std::env::consts::OS;
pub const LIMIT: usize = 32768;

const KEY: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/public.bin"));

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Deserialize, Serialize)]
#[serde(try_from = "String", into = "String")]
pub struct Version([u32; 3]);
impl fmt::Display for Version {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let [a, b, c] = self.0;
        write!(f, "{a}.{b}.{c}")
    }
}
impl FromStr for Version {
    type Err = anyhow::Error;
    fn from_str(raw: &str) -> Result<Self> {
        let mut parts = raw.split('.');
        let mut next = || -> Result<u32> {
            Ok(parts
                .next()
                .context(crate::tr("launcher.version_missing"))?
                .parse()?)
        };
        let version = Self([next()?, next()?, next()?]);
        ensure!(
            version.to_string() == raw,
            crate::tr("launcher.version_invalid")
        );
        Ok(version)
    }
}
impl TryFrom<String> for Version {
    type Error = anyhow::Error;
    fn try_from(v: String) -> Result<Self> {
        v.parse()
    }
}
impl From<Version> for String {
    fn from(v: Version) -> Self {
        v.to_string()
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Asset {
    pub platform: String,
    pub arch: String,
    pub kind: String,
    pub url: String,
    pub size: u64,
    pub sha256: String,
}
impl Asset {
    pub fn file(&self) -> &str {
        self.url.rsplit('/').next().unwrap_or_default()
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Manifest {
    schema: u32,
    channel: String,
    pub version: Version,
    pub commit: String,
    pub protocols: Vec<u32>,
    pub min_launcher: Version,
    pub notes: String,
    pub issued: u64,
    expires: u64,
    pub assets: Vec<Asset>,
}

/// The highest accepted online document is separate from the version that
/// actually starts. Rolling back a broken local launch never lowers this floor.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
pub struct Seen {
    pub version: Version,
    pub digest: String,
    pub issued: u64,
}

fn hex(value: &str, size: usize) -> bool {
    value.len() == size
        && value
            .bytes()
            .all(|c| c.is_ascii_digit() || matches!(c, b'a'..=b'f'))
}

impl Manifest {
    fn signed(bytes: &[u8], signature: &[u8]) -> Result<Self> {
        ensure!(
            bytes.len() <= LIMIT && signature.len() == 64,
            crate::tr("launcher.manifest_length")
        );
        VerifyingKey::from_bytes(KEY.try_into().context(crate::tr("launcher.key"))?)?
            .verify_strict(bytes, &Signature::from_slice(signature)?)
            .context(crate::tr("launcher.signature"))?;
        let m: Self = serde_json::from_slice(bytes).context(crate::tr("launcher.parse"))?;
        ensure!(
            m.schema == 1 && m.channel == "stable" && hex(&m.commit, 40),
            crate::tr("launcher.channel")
        );
        ensure!(
            !m.protocols.is_empty()
                && m.protocols.len() <= 16
                && !m.protocols.contains(&0)
                && !m.notes.trim().is_empty()
                && m.notes.len() <= 8000,
            crate::tr("launcher.protocol")
        );
        let kinds = &["game", "starter"];
        ensure!(
            m.assets.len() == 2 * kinds.len(),
            crate::tr("launcher.partial")
        );
        for platform in ["linux", "windows"] {
            for kind in kinds {
                let item = m
                    .assets
                    .iter()
                    .find(|a| a.platform == platform && a.kind == *kind)
                    .context(crate::tr("launcher.platform"))?;
                let prefix = if *kind == "starter" {
                    "Humanoids-Start"
                } else {
                    "Humanoids"
                };
                let suffix = if platform == "linux" { "tar.gz" } else { "zip" };
                let url = format!(
                    "{RELEASES}/v{0}/{prefix}-{0}-{platform}-x86_64.{suffix}",
                    m.version
                );
                ensure!(
                    item.arch == "x86_64"
                        && item.url == url
                        && (1..=512 * 1024 * 1024).contains(&item.size)
                        && hex(&item.sha256, 64),
                    crate::tr("launcher.platform_invalid").replace("{platform}", platform)
                );
            }
        }
        ensure!(
            std::env::consts::ARCH == "x86_64" && matches!(PLATFORM, "windows" | "linux"),
            crate::tr("launcher.unsupported")
        );
        Ok(m)
    }

    pub fn online(
        bytes: &[u8],
        signature: &[u8],
        now: u64,
        local: Option<Version>,
        previous: Option<&Seen>,
    ) -> Result<(Self, Seen)> {
        let m = Self::signed(bytes, signature)?;
        ensure!(
            m.issued <= now.saturating_add(600)
                && m.expires > now
                && m.expires > m.issued
                && m.expires - m.issued <= 366 * 86400,
            crate::tr("launcher.expired")
        );
        let seen = Seen {
            version: m.version,
            digest: format!("{:x}", Sha256::digest(bytes)),
            issued: m.issued,
        };
        ensure!(
            local.is_none_or(|v| m.version >= v),
            crate::tr("launcher.downgrade")
        );
        if let Some(old) = previous {
            ensure!(
                *old == seen || (seen.version > old.version && seen.issued >= old.issued),
                crate::tr("launcher.replay")
            );
        }
        m.launcher()?;
        Ok((m, seen))
    }

    /// Signed trailer keeps the document compatible with 1.2.x.
    pub fn launcher(&self) -> Result<Version> {
        let Some(raw) = self
            .notes
            .lines()
            .last()
            .and_then(|s| s.strip_prefix("Humanoids-Launcher: "))
        else {
            return Ok(self.min_launcher);
        };
        let version = raw.parse()?;
        ensure!(
            version >= self.min_launcher,
            crate::tr("launcher.version_invalid")
        );
        Ok(version)
    }

    pub fn asset(&self, kind: &str) -> Result<&Asset> {
        self.assets
            .iter()
            .find(|a| a.platform == PLATFORM && a.kind == kind)
            .context(crate::tr("launcher.missing"))
    }
}
