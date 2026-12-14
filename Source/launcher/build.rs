//! Only a public key is part of the build. Plain development builds without
//! one can still be compiled, but will not accept any update.
use std::{env, fs, path::PathBuf};
fn main() {
    let test = env::var_os("CARGO_FEATURE_REHEARSAL").is_some();
    let name = if test {
        "HUMANOIDS_TEST_PUBLIC_KEY"
    } else {
        "HUMANOIDS_RELEASE_PUBLIC_KEY"
    };
    println!("cargo:rerun-if-env-changed={name}");
    let configured = env::var_os(name);
    let path = PathBuf::from(
        configured
            .clone()
            .unwrap_or_else(|| "update-key.pub".into()),
    );
    println!("cargo:rerun-if-changed={}", path.display());
    let bytes = if !test && configured.is_none() && !path.exists() {
        println!("cargo:warning=Entwicklungsbau ohne öffentlichen Updateschlüssel");
        Vec::new()
    } else {
        assert!(
            !test || configured.is_some(),
            "Getrennten Testschlüssel angeben"
        );
        let key = fs::read(path).expect("Öffentlicher Ed25519-Schlüssel fehlt");
        assert_eq!(
            key.len(),
            32,
            "Nur der rohe öffentliche Schlüssel ist zulässig"
        );
        key
    };
    fs::write(
        PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("public.bin"),
        bytes,
    )
    .unwrap();
}
