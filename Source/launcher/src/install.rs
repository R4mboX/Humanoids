use crate::{
    channel::Offer,
    state::{GAME, Game, Home},
};
use anyhow::{Context, Result, bail, ensure};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};

pub enum Finished {
    Game(Game),
    Starter(PathBuf),
}
const LIMIT: u64 = 384 * 1024 * 1024;

fn unpack(dir: &Path, archive: &Path, starter: bool) -> Result<()> {
    let mut remaining = LIMIT;
    let mut entry = |name: &str, len: u64, file: &mut dyn Read| -> Result<()> {
        ensure!(
            if starter {
                matches!(
                    name,
                    crate::starter::EXE | "Start.txt" | "Launcher-Lizenzen.txt"
                )
            } else {
                matches!(
                    name,
                    GAME | "build.json" | "Lizenzen.txt" | "Start.txt" | "Humanoids.pck"
                ) || cfg!(windows) && name == "HumanoidsVault.exe"
            },
            crate::tr("launcher.unexpected")
        );
        ensure!(len > 0 && len <= remaining, crate::tr("launcher.size"));
        let mut output = File::create_new(dir.join(name))?;
        ensure!(
            io::copy(&mut file.take(len + 1), &mut output)? == len,
            crate::tr("launcher.mismatch")
        );
        remaining -= len;
        #[cfg(unix)]
        if name == GAME || name == crate::starter::EXE {
            use std::os::unix::fs::PermissionsExt;
            output.set_permissions(fs::Permissions::from_mode(0o755))?;
        }
        output.sync_all()?;
        Ok(())
    };
    #[cfg(windows)]
    {
        let mut zip = zip::ZipArchive::new(File::open(archive)?)?;
        ensure!(
            zip.len() == if starter { 3 } else { 6 },
            crate::tr("launcher.incomplete")
        );
        for i in 0..zip.len() {
            let mut item = zip.by_index(i)?;
            ensure!(
                item.is_file() && !item.is_symlink(),
                crate::tr("launcher.file")
            );
            let name = item.name().to_owned();
            entry(&name, item.size(), &mut item)?;
        }
    }
    #[cfg(unix)]
    {
        let mut tar = tar::Archive::new(flate2::read::GzDecoder::new(File::open(archive)?));
        for file in tar.entries()? {
            let mut file = file?;
            ensure!(
                file.header().entry_type().is_file(),
                crate::tr("launcher.file")
            );
            let name = String::from_utf8(file.path_bytes().into_owned())?;
            entry(&name, file.size(), &mut file)?;
        }
    }
    Ok(())
}

fn download(
    offer: &Offer,
    asset: &crate::manifest::Asset,
    part: &Path,
    cancel: &AtomicBool,
    progress: impl Fn(u64, u64),
) -> Result<()> {
    let mut source = offer.reader(asset)?;
    let mut output = File::create_new(part)?;
    let mut sum = Sha256::new();
    let mut buf = vec![0; 128 * 1024];
    let mut size = 0;
    loop {
        if cancel.load(Ordering::Relaxed) {
            bail!(crate::tr("launcher.cancelled"))
        }
        let n = source
            .read(&mut buf)
            .context(crate::tr("launcher.download"))?;
        if n == 0 {
            break;
        }
        size += n as u64;
        ensure!(size <= asset.size, crate::tr("launcher.oversized"));
        sum.update(&buf[..n]);
        output.write_all(&buf[..n])?;
        progress(size, asset.size);
    }
    ensure!(
        size == asset.size && format!("{:x}", sum.finalize()) == asset.sha256,
        crate::tr("launcher.checksum")
    );
    output.sync_all()?;
    drop(output);
    ensure!(
        !cancel.load(Ordering::Relaxed),
        crate::tr("launcher.cancelled")
    );
    Ok(())
}

pub fn install(
    home: &Home,
    offer: &Offer,
    starter: bool,
    cancel: &AtomicBool,
    progress: impl Fn(u64, u64),
) -> Result<Finished> {
    let info = &offer.info;
    let asset = info.asset(if starter { "starter" } else { "game" })?;
    let archive = home.releases.join(asset.file());
    let mut cached = false;
    if archive.try_exists()? {
        let meta = archive.symlink_metadata()?;
        ensure!(meta.is_file(), crate::tr("launcher.release_entry"));
        if meta.len() == asset.size {
            let mut sum = Sha256::new();
            io::copy(&mut File::open(&archive)?, &mut sum)?;
            cached = format!("{:x}", sum.finalize()) == asset.sha256;
        }
    }
    let staging = home.root.join("versions/.install");
    if staging.try_exists()? {
        fs::remove_dir_all(&staging)?;
    }
    fs::create_dir(&staging)?;
    let needed =
        if cached { 0 } else { asset.size } + if starter { 64 * 1024 * 1024 } else { LIMIT };
    ensure!(
        fs2::available_space(&staging)? > needed + 8 * 1024 * 1024,
        crate::tr("launcher.space")
    );
    if !cached {
        // Only a complete, verified file becomes a reusable release.
        let part = staging.join("package.part");
        download(offer, asset, &part, cancel, &progress)?;
        fs::rename(part, &archive)?;
    }
    progress(asset.size, asset.size);
    ensure!(
        !cancel.load(Ordering::Relaxed),
        crate::tr("launcher.cancelled")
    );
    if starter {
        let dir = home.root.join("state/starter");
        if dir.try_exists()? {
            fs::remove_dir_all(&dir)?;
        }
        fs::create_dir(&dir)?;
        unpack(&dir, &archive, true).context(crate::tr("launcher.update.invalid"))?;
        ensure!(
            crate::starter::FILES.iter().all(|f| dir.join(f).is_file()),
            crate::tr("launcher.update.invalid")
        );
        ensure!(
            !cancel.load(Ordering::Relaxed),
            crate::tr("launcher.cancelled")
        );
        return Ok(Finished::Starter(dir));
    }
    let dir = staging.join("new");
    fs::create_dir(&dir)?;
    unpack(&dir, &archive, false).context(crate::tr("launcher.extract"))?;
    let game = Game::read(&dir)?;
    ensure!(
        game.version == info.version
            && game.protocols == info.protocols
            && game.commit == info.commit,
        crate::tr("launcher.version")
    );
    if cancel.load(Ordering::Relaxed) {
        bail!(crate::tr("launcher.cancelled"))
    }
    let target = home.folder(game.version);
    ensure!(!target.try_exists()?, crate::tr("launcher.occupied"));
    File::create_new(dir.join(".managed"))?.sync_all()?;
    #[cfg(unix)]
    File::open(&dir)?.sync_all()?;
    fs::rename(&dir, &target)?;
    #[cfg(unix)]
    File::open(target.parent().unwrap())?.sync_all()?;
    Ok(Finished::Game(game))
}
