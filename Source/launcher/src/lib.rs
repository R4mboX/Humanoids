//! The launcher has its own version and trust root, independent of the game.
pub mod manifest;
pub const VERSION: &str = env!("CARGO_PKG_VERSION");
pub mod channel;
pub mod install;
pub mod starter;
pub mod state;
mod update;
pub fn tr(key: &'static str) -> &'static str {
    let po = include_str!("../../locales/de.po");
    po.split("\n\n")
        .find_map(|s| {
            let (id, value) = s.split_once("\nmsgstr ")?;
            (id.strip_prefix("msgid ")?.trim_matches('"') == key)
                .then(|| value.trim().trim_matches('"'))
        })
        .unwrap_or(key)
}
