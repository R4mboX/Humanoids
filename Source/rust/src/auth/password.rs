use anyhow::{Result, anyhow, ensure};
use argon2::{
    Algorithm, Argon2, Params, PasswordHash, PasswordHasher, PasswordVerifier, Version,
    password_hash::SaltString,
};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::Write,
    path::Path,
};

pub fn digest(text: &str) -> String {
    format!("{:x}", Sha256::digest(text.as_bytes()))
}

fn random<const N: usize>() -> Result<[u8; N]> {
    let mut bytes = [0; N];
    getrandom::fill(&mut bytes).map_err(|_| anyhow!("Zufallsquelle nicht verfügbar"))?;
    Ok(bytes)
}

pub fn opaque<const N: usize>() -> Result<String> {
    Ok(random::<N>()?.iter().map(|b| format!("{b:02x}")).collect())
}

pub fn valid_len(password: &str, min: usize) -> bool {
    (min..=256).contains(&password.encode_utf16().count())
}

pub fn hash(password: &str) -> Result<String> {
    let salt = SaltString::encode_b64(&random::<16>()?).map_err(|_| anyhow!("Salz ungültig"))?;
    let params =
        Params::new(65536, 3, 1, None).map_err(|_| anyhow!("Argon2-Parameter ungültig"))?;
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password(password.as_bytes(), &salt)
        .map(|p| p.to_string())
        .map_err(|_| anyhow!("Prüfwert konnte nicht erzeugt werden"))
}

pub fn verify(hash: &str, password: &str) -> bool {
    PasswordHash::new(hash).is_ok_and(|parsed| {
        parsed.algorithm.as_str() == "argon2id"
            && Argon2::default()
                .verify_password(password.as_bytes(), &parsed)
                .is_ok()
    })
}

pub fn set_access(path: &Path, password: &str) -> Result<()> {
    ensure!(valid_len(password, 8), "8–256 Zeichen erwartet");
    let value = hash(password)?;
    let mut options = File::options();
    options.create_new(true).write(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let tmp = path.with_extension(format!("{}.new", uuid::Uuid::new_v4()));
    let mut file = options.open(&tmp)?;
    writeln!(file, "{value}")?;
    file.sync_all()?;
    fs::rename(tmp, path)?;
    Ok(())
}
