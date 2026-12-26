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
    starter,
    state::{Home, Server, State},
    tr,
};
use std::{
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
    closing: bool,
    auto: bool,
    probing: bool,
    online: bool,
    network: String,
    message: String,
    transfer: Option<Transfer>,
    sender: mpsc::Sender<Event>,
}
impl Launcher {
    fn new(sender: mpsc::Sender<Event>) -> Result<Self> {
        let (home, mut state) = Home::open()?;
        let restored = std::env::args_os()
            .nth(1)
            .is_some_and(|s| s == starter::RESTORE);
        home.register()?;
        let message = home.recover(&mut state)?;
        Ok(Self {
            home: Arc::new(home),
            state,
            offer: None,
            version: VERSION.parse()?,
            network: String::new(),
            message: if restored {
                tr("launcher.update.failed").into()
            } else {
                message
            },
            closing: false,
            auto: !restored,
            checking: false,
            probing: false,
            online: false,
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
                        let update = offer.info.launcher()? > self.version;
                        self.offer = Some(offer);
                        if update && self.auto {
                            self.auto = false;
                            self.run(Action::Install)?;
                        }
                        self.network.clear();
                    }
                    Err(e) => {
                        self.offer = None;
                        self.network = e.to_string();
                    }
                }
            }
            Event::Server(result) => {
                self.probing = false;
                self.online = result.is_ok();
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
                        starter::handoff(&folder, self.offer.as_ref().unwrap().info.launcher()?)?;
                        self.closing = true;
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
            active: active.map_or_else(
                || crate::tr("launcher.none").to_owned(),
                |g| g.version.to_string(),
            ),
            latest: offer.map_or_else(
                || {
                    if self.checking {
                        crate::tr("launcher.searching")
                    } else {
                        crate::tr("launcher.unknown")
                    }
                    .to_owned()
                },
                |m| m.version.to_string(),
            ),
            server: if self.probing {
                None
            } else {
                Some(self.online)
            },
            status: self.message.clone(),
            detail: if self.checking {
                crate::tr("launcher.fetching").to_owned()
            } else {
                self.network.clone()
            },
            ..Default::default()
        };
        let upgrade = offer.is_some_and(|m| m.launcher().is_ok_and(|ver| ver > self.version));
        if let Some(t) = &self.transfer {
            let pct = t.percent.load(Ordering::Relaxed);
            v.status = if t.cancel.load(Ordering::Relaxed) {
                crate::tr("launcher.cancelling").to_owned()
            } else if pct == 100 {
                crate::tr("launcher.checking").to_owned()
            } else if upgrade {
                tr("launcher.update.progress").replace("{percent}", &pct.to_string())
            } else {
                tr("launcher.progress").replace("{percent}", &pct.to_string())
            };
            v.detail = crate::tr("launcher.stored").into();
            v.percent = Some(pct);
            v.buttons
                .push((Action::Cancel, crate::tr("launcher.cancel")));
            return v;
        }
        let playable = active.is_some_and(|g| self.state.compatible(g));
        if let Some(m) = offer {
            if upgrade {
                v.buttons
                    .push((Action::Install, tr("launcher.update.title")));
                v.detail = tr("launcher.update.restart").into();
            } else if Some(m.version) == self.state.failed {
                v.detail = crate::tr("launcher.failed_start").into();
            } else if self
                .state
                .pending
                .as_ref()
                .is_some_and(|p| m.version <= p.version)
            {
                v.detail = crate::tr("launcher.close_game").into();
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
                        crate::tr("launcher.install")
                    } else {
                        crate::tr("launcher.upgrade")
                    },
                ));
            }
        }
        if playable {
            v.buttons.push((Action::Play, crate::tr("launcher.play")));
        }
        if !self.checking && !self.probing {
            v.buttons.push((Action::Retry, crate::tr("launcher.retry")));
        }
        v.buttons
            .push((Action::Shortcut, crate::tr("launcher.shortcut")));
        let install = v.buttons[0].0 == Action::Install;
        if v.status.is_empty() {
            v.status = if self.checking && !playable {
                crate::tr("launcher.checking_updates").into()
            } else if self.state.pending.is_some() {
                crate::tr("launcher.pending").into()
            } else if active.is_some() && !playable {
                crate::tr("launcher.required").into()
            } else if install && active.is_some() {
                crate::tr("launcher.available").into()
            } else if install {
                crate::tr("launcher.ready_install").into()
            } else if playable {
                crate::tr("launcher.ready_play").into()
            } else {
                crate::tr("launcher.unavailable").into()
            };
        }
        if v.detail.is_empty() {
            v.detail = if install {
                let size = offer
                    .and_then(|m| m.asset("game").ok())
                    .map_or(0, |a| a.size);
                let mut amount = format!("{:.1}", size as f64 / 1048576.);
                if humanoids_launcher::language().starts_with("de") {
                    amount = amount.replace('.', ",");
                }
                tr("launcher.size_hint").replace("{size}", &amount)
            } else if playable {
                crate::tr("launcher.installed_hint").into()
            } else {
                crate::tr("launcher.network").into()
            };
        }
        v
    }
    fn run(&mut self, action: Action) -> Result<bool> {
        self.message.clear();
        match action {
            Action::Retry => {
                self.offer = None;
                self.check();
            }
            Action::Shortcut => {
                self.home.shortcut()?;
                self.message = crate::tr("launcher.shortcut_done").into();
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
                let offer = self.offer.clone().context(crate::tr("launcher.missing"))?;
                let starter = offer.info.launcher()? > self.version;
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
    if starter::applying() {
        return starter::apply();
    }
    let mut display = Display::new()?;
    let (tx, rx) = mpsc::channel();
    let mut app = match Launcher::new(tx) {
        Ok(a) => a,
        Err(e) => loop {
            let v = View {
                status: e.to_string(),
                buttons: vec![(Action::Exit, crate::tr("launcher.close"))],
                ..Default::default()
            };
            if display.tick(v)?.is_some() {
                return Ok(());
            }
        },
    };
    if std::env::args_os()
        .nth(1)
        .is_some_and(|s| s == starter::UPDATED)
    {
        display.tick(app.view())?;
        std::fs::File::create_new(app.home.root.join("state/starter/started"))?;
    }
    app.check();
    loop {
        for event in rx.try_iter() {
            if let Err(e) = app.receive(event) {
                app.message = e.to_string();
            }
        }
        if app.closing {
            return Ok(());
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
