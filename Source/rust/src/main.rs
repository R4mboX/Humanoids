#[cfg(target_os = "linux")]
mod admin;
mod commands;
mod service;
use humanoids::{
    VERSION,
    simulation::{Game, Stats},
    storage::Store,
    transport,
};
use std::{
    env, io,
    net::SocketAddr,
    path::Path,
    sync::{Arc, atomic::Ordering::Relaxed},
    thread,
};
use tokio::sync::{mpsc, watch};

#[tokio::main(worker_threads = 2)]
async fn main() -> anyhow::Result<()> {
    let args: Vec<_> = env::args().skip(1).collect();
    if args == ["--version"] {
        println!("{VERSION}");
        return Ok(());
    }
    if let [op, src, dest] = args.as_slice()
        && op == "restore-full"
    {
        return humanoids::storage::backup::restore_full(Path::new(src), Path::new(dest));
    }
    let bind: SocketAddr = env::var("HUMANOIDS_BIND")
        .unwrap_or_else(|_| "127.0.0.1:4071".into())
        .parse()
        .map_err(|_| io::Error::other("Ungültige Adresse in HUMANOIDS_BIND"))?;
    if !bind.ip().is_loopback() {
        anyhow::bail!("HUMANOIDS_BIND muss auf Loopback liegen");
    }
    let path = env::var_os("HUMANOIDS_DATA")
        .filter(|p| !p.is_empty())
        .ok_or_else(|| io::Error::other("Eigene Datenablage mit HUMANOIDS_DATA angeben"))?;
    #[cfg(target_os = "linux")]
    if args == ["control"] {
        return admin::serve(path.into()).await;
    }
    #[cfg(target_os = "linux")]
    if args == ["backup-due"] {
        anyhow::ensure!(
            Path::new(&path).join("server.sqlite").is_file(),
            "Serverdaten fehlen"
        );
        if !admin::game_running()? {
            let store = Store::open(Path::new(&path))?;
            if !admin::game_running()? && humanoids::storage::now_ms() >= store.next_auto()? {
                store.backup_as(humanoids::storage::backup::Kind::Auto)?;
                println!("Automatische Sicherung im Stillstand bestätigt");
            }
        }
        return Ok(());
    }
    let mut store = Store::open(Path::new(&path))?;
    if args == ["--supervised"] {
        if !store.requested()? || store.active_world()?.is_none() {
            println!("Spiel bleibt auf Wunsch oder ohne aktive Welt angehalten.");
            return Ok(());
        }
    } else if !args.is_empty() {
        return commands::execute(&mut store, &args);
    }
    let listener = tokio::net::TcpListener::bind(bind).await?;
    let local = listener.local_addr()?;
    let origin = env::var("GAME_ORIGIN").unwrap_or_else(|_| format!("http://{local}"));
    let mut drops = Default::default();
    let mut sky = None;
    let (world, accounts) = match env::var_os("HUMANOIDS_REFERENCE") {
        None => {
            let world = store
                .active_world()?
                .map(|mut db| {
                    drops = db.drops()?;
                    db.start_calendar()?;
                    sky = Some(humanoids::climate::Sky::new(
                        &db.info,
                        store.climate.subscribe(),
                    )?);
                    db.start()
                })
                .transpose()?;
            if world.is_none() {
                eprintln!("Keine aktive Spielwelt verfügbar.");
            }
            (world, Default::default())
        }
        #[cfg(feature = "reference")]
        Some(folder) if origin == "https://127.0.0.1:18444" => {
            let (world, accounts) = humanoids::reference::load(Path::new(&folder))?;
            (Some(world), accounts)
        }
        _ => {
            anyhow::bail!("Referenzwelt nur im lokalen Entwicklungsbetrieb verfügbar");
        }
    };
    let world_name = world.as_ref().map(|world| world.name.clone());
    let mut game = Game::new(world);
    game.drops = drops;
    game.sky(sky);
    let stats = Arc::new(Stats {
        world_name,
        world: game.world_id(),
        ..Stats::default()
    });
    let (pending, waiting) = mpsc::channel(32);
    let (shutdown, stop) = watch::channel(false);
    let uri: axum::http::Uri = origin.parse()?;
    anyhow::ensure!(
        uri.authority().is_some()
            && uri.path() == "/"
            && uri.query().is_none()
            && !origin.ends_with('/')
            && (uri.scheme_str() == Some("https")
                || (uri.scheme_str() == Some("http")
                    && matches!(uri.host(), Some("localhost" | "127.0.0.1" | "[::1]")))),
        "GAME_ORIGIN muss ein HTTPS-Ursprung sein"
    );
    let auto = store.next_auto()?;
    let file = humanoids::auth::offline::access_file(&store);
    let auth = humanoids::auth::Auth::new(store, file);
    #[cfg(target_os = "linux")]
    if let Some(path) = env::var_os("HUMANOIDS_CONTROL") {
        admin::listen(path.into(), &mut game, auth.clone(), stats.clone())?;
    }
    let backups = tokio::spawn(service::backups(auth.clone(), stats.clone(), auto));
    let cleanup = auth.clone();
    let expiry = tokio::spawn(async move {
        loop {
            let auth = cleanup.clone();
            let _ =
                tokio::task::spawn_blocking(move || humanoids::auth::expire(&auth.store()?.server))
                    .await;
            tokio::time::sleep(std::time::Duration::from_secs(60)).await;
        }
    });
    let (app, connections) =
        transport::routes(stats.clone(), origin, pending, stop, accounts, auth);
    let clock = stats.clone();
    let (done, ended) = tokio::sync::oneshot::channel();
    let tick = thread::Builder::new()
        .name("simulation".into())
        .spawn(move || {
            game.run(waiting, &clock);
            let _ = done.send(());
        })?;
    println!("Humanoids {VERSION} bereit http://{local}");
    let state = stats.clone();
    let result = axum::serve(listener, app)
        .with_graceful_shutdown(async move {
            tokio::select! {
                result=service::signals(&state) => if let Err(e)=result {eprintln!("Signalfehler: {e}");},
                _=ended=> eprintln!("Simulation vorzeitig beendet"),
            }
            state.stopping.store(true, Relaxed);
            shutdown.send_replace(true);
        })
        .await;
    stats.stopping.store(true, Relaxed);
    expiry.abort();
    backups.await?;
    connections.drain().await;
    tick.join()
        .map_err(|_| io::Error::other("Fehler in der Spielschleife"))?;
    println!(
        "Humanoids beendet nach {} Schritten",
        stats.tick.load(Relaxed)
    );
    result?;
    anyhow::ensure!(
        !stats.failed.load(Relaxed),
        "Speicherfehler im Betrieb. Sicherung und Datenablage prüfen."
    );
    Ok(())
}
