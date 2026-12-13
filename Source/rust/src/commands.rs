//! Offline administration shares the same data-directory lock as the service.
use anyhow::{Context, Result, bail};
use r4craft::storage::{Map, Store};
use std::path::Path;

pub fn execute(store: &mut Store, args: &[String]) -> Result<()> {
    let (cmd, params) = args.split_first().context("Befehl fehlt")?;
    match (cmd.as_str(), params) {
        ("import-v3", [snapshot]) => {
            let (new, old) = store.import_v3(Path::new(snapshot))?;
            println!("{new} übernommen, {old} unverändert");
        }
        ("backup", []) => println!("{}", store.backup()?.display()),
        ("world-new", [name, seed, scale, sea, x, y, z]) => {
            let map = Map::new(
                name,
                seed.parse()?,
                scale.parse()?,
                sea.parse()?,
                [x.parse()?, y.parse()?, z.parse()?],
            )?;
            let db = store.create_world(map)?;
            println!("{}", serde_json::to_string(&db.info)?);
        }
        ("world-info", []) => {
            let world = store.active_world()?.context("Keine aktive Welt")?;
            println!("{}", serde_json::to_string(&world.info)?);
        }
        ("character", [id]) => {
            let mut world = store.active_world()?.context("Keine aktive Welt")?;
            let player = store.enter(&mut world, id)?;
            println!("{}", serde_json::to_string(&player)?);
        }
        _ => bail!("Unbekannter Befehl oder ungültige Argumente"),
    }
    Ok(())
}
