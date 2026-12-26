//! Only a public key is part of the build. Plain development builds without
//! one can still be compiled, but will not accept any update.
use std::{env, fs, path::PathBuf};
fn main() {
    // Embed just the launcher entries. A new install has no game or network yet.
    println!("cargo:rerun-if-changed=../locales");
    let mut catalogs = String::from("&[");
    let mut sources: Vec<_> = fs::read_dir("../locales")
        .unwrap()
        .map(|file| file.unwrap().path())
        .filter(|file| file.extension().is_some_and(|ext| ext == "po"))
        .collect();
    sources.sort();
    for file in sources {
        let locale = file.file_stem().unwrap().to_str().unwrap();
        let data = fs::read_to_string(&file).unwrap().replace("\r\n", "\n");
        for block in data.split("\n\n") {
            if let Some((id, value)) = block
                .strip_prefix("msgid ")
                .and_then(|b| b.split_once("\nmsgstr "))
                && id.starts_with("\"launcher.")
                && value.trim() != "\"\""
            {
                catalogs.push_str(&format!("({locale:?},{id:?},{value:?}),"));
            }
        }
    }
    catalogs.push(']');
    fs::write(
        PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("catalog.rs"),
        catalogs,
    )
    .unwrap();

    if env::var("TARGET").as_deref() == Ok("x86_64-pc-windows-gnu") {
        println!("cargo:rerun-if-changed=launcher.rc");
        println!("cargo:rerun-if-changed=launcher.ico");
        let object = PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("launcher-icon.o");
        let status = std::process::Command::new("x86_64-w64-mingw32-windres")
            .arg("--preprocessor")
            .arg(
                env::var("CC_x86_64_pc_windows_gnu")
                    .unwrap_or_else(|_| "x86_64-w64-mingw32-gcc".into()),
            )
            .arg("--preprocessor-arg=-E")
            .arg("--preprocessor-arg=-xc")
            .args(["-J", "rc", "-O", "coff", "-i", "launcher.rc", "-o"])
            .arg(&object)
            .status()
            .expect("MinGW windres für das Launcher-Symbol");
        assert!(status.success(), "Launcher-Symbol fehlt");
        println!("cargo:rustc-link-arg-bins={}", object.display());
    }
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
