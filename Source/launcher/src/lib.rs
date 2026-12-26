//! The launcher has its own version and trust root, independent of the game.
pub mod manifest;
pub const VERSION: &str = env!("CARGO_PKG_VERSION");
pub mod channel;
pub mod install;
mod language;
pub mod starter;
pub mod state;
mod update;
pub use language::{language, tr};
