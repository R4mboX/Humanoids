//! Only release metadata, the selected package and the public compatibility
//! status are requested. No game session or repository credentials are used.
use crate::{
    manifest::{Asset, CHANNEL, LIMIT, Manifest, Seen},
    state::{Server, State},
};
use anyhow::{Context, Result, ensure};
use std::{
    env,
    fs::File,
    io::Read,
    path::PathBuf,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

#[derive(Clone, Debug)]
pub struct Offer {
    pub info: Manifest,
    local: Option<PathBuf>,
}
fn limited(reader: impl Read, max: usize) -> Result<Vec<u8>> {
    let mut bytes = Vec::new();
    reader.take(max as u64 + 1).read_to_end(&mut bytes)?;
    ensure!(bytes.len() <= max, "Versionsdaten zu groß");
    Ok(bytes)
}
fn request(url: &str, timeout: u64) -> Result<Box<dyn Read>> {
    #[cfg(feature = "rehearsal")]
    if let Some(dir) = env::var_os("HUMANOIDS_TEST_CHANNEL") {
        let name = if url.starts_with("https://humanoids.r4server.eu/") {
            "server.json"
        } else {
            url.rsplit('/').next().unwrap()
        };
        return Ok(Box::new(File::open(PathBuf::from(dir).join(name))?));
    }
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .https_only(true)
        .max_redirects(6)
        .timeout_global(Some(Duration::from_secs(timeout)))
        .timeout_connect(Some(Duration::from_secs(6)))
        .timeout_recv_response(Some(Duration::from_secs(12)))
        .timeout_recv_body(Some(Duration::from_secs(20)))
        .build()
        .into();
    let body = agent
        .get(url)
        .header("User-Agent", "Humanoids-Launcher")
        .call()?
        .into_body();
    Ok(Box::new(body.into_reader()))
}

pub fn server() -> Result<Server> {
    let bytes = limited(
        request("https://humanoids.r4server.eu/api/compatibility", 8)?,
        LIMIT,
    )?;
    Ok(serde_json::from_slice(&bytes)?)
}
impl Offer {
    pub fn bundled() -> Result<Option<Self>> {
        let dir = env::current_exe()?
            .parent()
            .context("Programmordner fehlt")?
            .to_owned();
        let doc = dir.join("humanoids-install.json");
        if !doc.try_exists()? {
            return Ok(None);
        }
        let bytes = limited(File::open(&doc)?, LIMIT)?;
        let sig = limited(File::open(doc.with_extension("sig"))?, 64)?;
        Ok(Some(Self {
            info: Manifest::bundled(&bytes, &sig)?,
            local: Some(dir),
        }))
    }
    pub fn latest(state: &State) -> Result<(Self, Seen)> {
        let fetch = |ext: &str, limit| {
            limited(
                request(&format!("{CHANNEL}/humanoids-stable.{ext}"), 8)?,
                limit,
            )
        };
        let bytes =
            fetch("json", LIMIT).context("GitHub nicht erreichbar oder keine Veröffentlichung")?;
        let sig = fetch("sig", 64).context("Signatur konnte nicht geladen werden")?;
        let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
        let (info, seen) = Manifest::online(
            &bytes,
            &sig,
            now,
            state.active.as_ref().map(|g| g.version),
            state.seen.as_ref(),
        )?;
        // The signed legacy and current URLs differ, even at the same version.
        if let Some(old) = &state.legacy_seen {
            ensure!(
                seen.version >= old.version && seen.issued >= old.issued,
                "Älterer Updatekanal"
            );
        }
        Ok((Self { info, local: None }, seen))
    }
    pub fn is_local(&self) -> bool {
        self.local.is_some()
    }
    pub fn reader(&self, asset: &Asset) -> Result<Box<dyn Read>> {
        if let Some(dir) = &self.local {
            Ok(Box::new(
                File::open(dir.join(asset.file())).context("Archiv im Startpaket fehlt")?,
            ))
        } else {
            request(&asset.url, 600).context("Paket konnte nicht geladen werden")
        }
    }
}
