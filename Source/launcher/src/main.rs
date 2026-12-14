#![cfg_attr(
    all(windows, not(feature = "rehearsal")),
    windows_subsystem = "windows"
)]
mod window;
use anyhow::{Context, Result};
use humanoids_launcher::{
    VERSION,
    channel::{self, Offer},
    install::{self, Finished},
    manifest::{Seen, Version},
    state::{Home, Server, State},
};
use std::{
    process::Command,
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicUsize, Ordering},
        mpsc,
    },
    thread,
};
use window::{Action, Display, View};

enum Event {
    Online(Result<(Offer, Seen)>),
    Server(Result<Server>),
    Installed(Result<Finished>),
}
#[derive(Default, Clone)]
struct Transfer {
    cancel: Arc<AtomicBool>,
    percent: Arc<AtomicUsize>,
}

struct Launcher {
    home: Arc<Home>,
    state: State,
    offer: Option<Offer>,
    version: Version,
    checking: bool,
    probing: bool,
    network: String,
    message: String,
    transfer: Option<Transfer>,
    sender: mpsc::Sender<Event>,
}
impl Launcher {
    fn new(sender: mpsc::Sender<Event>) -> Result<Self> {
        let (home, mut state) = Home::open()?;
        home.register()?;
        let mut message = home.recover(&mut state)?;
        let offer = match Offer::bundled() {
            Ok(o) => o.filter(|o| {
                state
                    .active
                    .as_ref()
                    .is_none_or(|a| o.info.version > a.version)
            }),
            Err(_) => {
                message = "Startpaket ungültig. Bitte erneut herunterladen.".to_owned();
                None
            }
        };
        Ok(Self {
            home: Arc::new(home),
            state,
            offer,
            version: VERSION.parse()?,
            network: String::new(),
            message,
            checking: false,
            probing: false,
            sender,
            transfer: None,
        })
    }
    fn check(&mut self) {
        self.checking = true;
        self.probing = true;
        let tx = self.sender.clone();
        let state = self.state.clone();
        thread::spawn(move || {
            let _ = tx.send(Event::Online(Offer::latest(&state)));
        });
        let tx = self.sender.clone();
        thread::spawn(move || {
            let _ = tx.send(Event::Server(channel::server()));
        });
    }
    fn receive(&mut self, event: Event) -> Result<()> {
        match event {
            Event::Online(result) => {
                self.checking = false;
                match result {
                    Ok((offer, seen)) => {
                        self.state.seen = Some(seen);
                        self.home.save(&self.state)?;
                        if self
                            .offer
                            .as_ref()
                            .is_none_or(|o| o.info.version < offer.info.version || !o.is_local())
                        {
                            self.offer = Some(offer);
                        }
                        self.network = "Veröffentlichung geprüft.".to_owned();
                    }
                    Err(e) => self.network = e.to_string(),
                }
            }
            Event::Server(result) => {
                self.probing = false;
                if let Ok(server) = result {
                    self.state.server = Some(server);
                    self.home.save(&self.state)?;
                }
            }
            Event::Installed(result) => {
                self.transfer = None;
                let _ = std::fs::remove_dir_all(self.home.root.join("versions/.install"));
                match result? {
                    Finished::Game(game) => {
                        self.message = self.home.stage(&mut self.state, game)?;
                    }
                    Finished::Starter(folder) => {
                        self.message =
                            "Geprüftes Startpaket entpacken und den neuen Launcher öffnen."
                                .to_owned();
                        Command::new(if cfg!(windows) {
                            "explorer.exe"
                        } else {
                            "xdg-open"
                        })
                        .arg(folder)
                        .spawn()
                        .context("Startpaket im Ordner Startpakete öffnen")?;
                    }
                }
            }
        }
        Ok(())
    }
    fn view(&self) -> View {
        let active = self.state.active.as_ref();
        let offer = self.offer.as_ref().map(|o| &o.info);
        let mut v = View {
            active: active.map_or_else(|| "Noch kein Spiel".to_owned(), |g| g.version.to_string()),
            latest: offer.map_or_else(
                || {
                    if self.checking {
                        "Suche …"
                    } else {
                        "Unbekannt"
                    }
                    .to_owned()
                },
                |m| m.version.to_string(),
            ),
            notes: offer.map_or_else(
                || {
                    "Neue Versionen findest du in den Humanoids-Veröffentlichungen auf GitHub."
                        .to_owned()
                },
                |m| m.notes.clone(),
            ),
            status: self.message.clone(),
            detail: if self.checking {
                "Suche nach Aktualisierungen …".to_owned()
            } else {
                self.network.clone()
            },
            ..Default::default()
        };
        if let Some(t) = &self.transfer {
            let pct = t.percent.load(Ordering::Relaxed);
            v.status = if t.cancel.load(Ordering::Relaxed) {
                "Wird abgebrochen …".to_owned()
            } else if pct == 100 {
                "Prüfe und entpacke das Paket …".to_owned()
            } else {
                format!("Lade Paket … {pct} %")
            };
            v.percent = Some(pct);
            v.buttons.push((Action::Cancel, "Abbrechen"));
            return v;
        }
        let playable = active.is_some_and(|g| self.state.compatible(g));
        if let Some(m) = offer {
            if m.min_launcher > self.version {
                v.buttons.push((Action::Install, "Neuer Launcher"));
                v.detail =
                    "Neues Startpaket laden, entpacken und den enthaltenen Launcher starten."
                        .into();
            } else if Some(m.version) == self.state.failed {
                v.detail =
                    "Diese Version hatte einen Fehlstart. Bitte auf ein neueres Paket warten."
                        .into();
            } else if self
                .state
                .pending
                .as_ref()
                .is_some_and(|p| m.version <= p.version)
            {
                v.detail =
                    "Spiel beenden und den Launcher erneut öffnen, um das Update zu aktivieren."
                        .into();
            } else if active.is_none_or(|g| m.version > g.version)
                && self
                    .state
                    .server
                    .as_ref()
                    .is_none_or(|s| s.supports(m.version, &m.protocols))
            {
                v.buttons.push((
                    Action::Install,
                    if active.is_none() {
                        "Installieren"
                    } else {
                        "Aktualisieren"
                    },
                ));
            }
        }
        if playable {
            v.buttons.push((Action::Play, "Spielen"));
        }
        if !self.checking && !self.probing {
            v.buttons.push((Action::Retry, "Erneut prüfen"));
        }
        v.buttons.push((
            Action::Shortcut,
            if cfg!(windows) {
                "Verknüpfung anlegen"
            } else {
                "Menüeintrag anlegen"
            },
        ));
        if v.status.is_empty() {
            v.status = if active.is_some() && !playable {
                format!(
                    "Update erforderlich. Der Server benötigt Protokoll {} ab {}.",
                    self.state.server.as_ref().unwrap().protocol,
                    self.state.server.as_ref().unwrap().minimum
                )
            } else if playable {
                "Dein Spiel ist startbereit.".into()
            } else if offer.is_some() {
                "Das Spiel wird in deinem Benutzerordner installiert.".into()
            } else {
                "Bitte das vollständige Startpaket öffnen.".into()
            };
        }
        v
    }
    fn run(&mut self, action: Action) -> Result<bool> {
        self.message.clear();
        match action {
            Action::Retry => self.check(),
            Action::Shortcut => {
                self.home.shortcut()?;
                self.message = "Humanoids ist jetzt im Anwendungsmenü verfügbar.".into();
            }
            Action::Exit | Action::Cancel => {
                if let Some(t) = &self.transfer {
                    t.cancel.store(true, Ordering::Relaxed);
                }
                return Ok(action == Action::Exit);
            }
            Action::Play => {
                self.home.play(&mut self.state)?;
                return Ok(true);
            }
            Action::Install => {
                let offer = self.offer.clone().context("Paket fehlt")?;
                let starter = offer.info.min_launcher > self.version;
                let tx = self.sender.clone();
                let home = self.home.clone();
                let t = Transfer::default();
                self.transfer = Some(t.clone());
                thread::spawn(move || {
                    let result =
                        install::install(&home, &offer, starter, &t.cancel, |bytes, total| {
                            t.percent
                                .store((bytes * 100 / total) as usize, Ordering::Relaxed)
                        });
                    let _ = tx.send(Event::Installed(result));
                });
            }
        }
        Ok(false)
    }
}
fn main() -> Result<()> {
    let mut display = Display::new()?;
    let (tx, rx) = mpsc::channel();
    let mut app = match Launcher::new(tx) {
        Ok(a) => a,
        Err(e) => loop {
            let v = View {
                status: e.to_string(),
                buttons: vec![(Action::Exit, "Schließen")],
                ..Default::default()
            };
            if display.tick(v)?.is_some() {
                return Ok(());
            }
        },
    };
    app.check();
    loop {
        for event in rx.try_iter() {
            if let Err(e) = app.receive(event) {
                app.message = e.to_string();
            }
        }
        if let Some(action) = display.tick(app.view())? {
            match app.run(action) {
                Ok(true) => return Ok(()),
                Err(e) => app.message = e.to_string(),
                _ => {}
            }
        }
    }
}
