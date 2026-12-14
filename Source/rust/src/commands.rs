//! Offline administration shares the same data-directory lock as the service.
use anyhow::{Context, Result, bail};
use humanoids::{
    generator::Generator,
    storage::{GENERATOR, Map, Store},
};
use serde_json::json;
use std::path::Path;

pub fn execute(store: &mut Store, args: &[String]) -> Result<()> {
    let (cmd, params) = args.split_first().context("Befehl fehlt")?;
    match (cmd.as_str(), params) {
        ("access", []) => humanoids::auth::offline::access(store)?,
        ("reset" | "logout" | "ban" | "unban", [name, extras @ ..]) => {
            humanoids::auth::offline::maintain(store, cmd, name, extras)?
        }
        ("import-v3", [snapshot]) => {
            let (new, old) = store.import_v3(Path::new(snapshot))?;
            println!("{new} übernommen, {old} unverändert");
        }
        ("backup", []) => println!("{}", store.backup()?.display()),
        ("backup", [mode]) => {
            let kind = match mode.as_str() {
                "auto" => humanoids::storage::backup::Kind::Auto,
                "pre" => humanoids::storage::backup::Kind::Pre,
                _ => bail!("Unbekannte Sicherungsart"),
            };
            println!("{}", store.backup_as(kind)?.display());
        }
        ("restore-world", [folder]) => println!(
            "{}",
            serde_json::to_string(&store.restore_world(Path::new(folder))?)?
        ),
        ("climate", [mode, speed]) => {
            let value = store.change_weather(Some((mode.parse()?, speed.parse()?)), None)?;
            println!("{}", serde_json::to_string(&value)?);
        }
        ("offset", [minutes]) => {
            let value = store.change_weather(None, Some(minutes.parse()?))?;
            println!("{}", serde_json::to_string(&value)?);
        }
        ("chart", [x, z, when @ ..]) => {
            let db = store.active_world()?.context("Keine aktive Welt")?;
            let sky = humanoids::climate::Sky::new(&db.info, store.climate.subscribe())?;
            let (x, z) = (x.parse::<i32>()?, z.parse::<i32>()?);
            let now = match when {
                [] => humanoids::storage::now_ms(),
                [t] => t.parse()?,
                _ => bail!("Optionalen Zeitpunkt in Millisekunden angeben"),
            };
            anyhow::ensure!(
                (0..=253402300799000).contains(&now)
                    && x.unsigned_abs() <= 10000000
                    && z.unsigned_abs() <= 10000000,
                "Ungültige Wetterkoordinaten oder Zeit"
            );
            println!("{}", sky.chart(f64::from(x), f64::from(z), now));
        }
        ("preview", [scale, sea, seeds @ ..]) if !seeds.is_empty() => {
            for seed in seeds {
                let generator = Generator::new(seed.parse()?, scale.parse()?, sea.parse()?)?;
                let sites = generator.sites(4);
                println!(
                    "{}",
                    json!({"generator":GENERATOR,"terrain":generator,"sites":sites})
                );
            }
        }
        ("world-new", [name, seed, scale, sea, point @ ..]) => {
            let (seed, scale, sea) = (seed.parse()?, scale.parse()?, sea.parse()?);
            let generator = Generator::new(seed, scale, sea)?;
            let site = match point {
                [] => generator.sites(1).pop(),
                [x, z] => generator.site(x.parse()?, z.parse()?),
                _ => bail!("Optional X und Z der Startfläche angeben"),
            }
            .context("Keine geeignete trockene Startfläche mit Holz, Nahrung und Wasser")?;
            let map = Map::new(name, seed, scale, sea, site.spawn)?;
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
