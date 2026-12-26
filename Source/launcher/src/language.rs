//! Same local selection as Godot, including when there is no game installed.
use std::{collections::HashMap, env, fs, path::PathBuf, sync::LazyLock};

const RAW: &[(&str, &str, &str)] = include!(concat!(env!("OUT_DIR"), "/catalog.rs"));
type Messages = HashMap<String, String>;
static CATALOGS: LazyLock<HashMap<&str, Messages>> = LazyLock::new(|| {
    let mut languages = HashMap::new();
    for &(locale, id, value) in RAW {
        let messages: &mut Messages = languages.entry(locale).or_default();
        if let (Ok(key), Ok(text)) = (
            serde_json::from_str::<String>(id),
            serde_json::from_str::<String>(value.trim()),
        ) {
            messages.insert(key, text);
        }
    }
    languages
});

#[cfg(windows)]
fn system() -> String {
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetUserDefaultLocaleName(buffer: *mut u16, count: i32) -> i32;
    }
    let mut buffer = [0; 85];
    // The Windows API counts UTF-16 code units, including the final NUL.
    let len = unsafe { GetUserDefaultLocaleName(buffer.as_mut_ptr(), buffer.len() as i32) };
    String::from_utf16_lossy(&buffer[..len.saturating_sub(1).max(0) as usize])
}

#[cfg(unix)]
fn system() -> String {
    ["LC_ALL", "LC_MESSAGES", "LANG"]
        .iter()
        .find_map(|k| env::var(k).ok().filter(|v| !v.is_empty()))
        .unwrap_or_default()
}

fn preference() -> Option<String> {
    #[cfg(windows)]
    let dir = PathBuf::from(env::var_os("APPDATA")?);
    #[cfg(unix)]
    let dir = env::var_os("XDG_CONFIG_HOME")
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|p| PathBuf::from(p).join(".config")))?;
    fs::read_to_string(dir.join("Humanoids").join("language.txt"))
        .ok()
        .map(|s| s.trim().to_owned())
        .filter(|s| s != "auto" && !s.is_empty())
}

pub fn language() -> &'static str {
    static SELECTED: LazyLock<&str> = LazyLock::new(|| {
        let choice = preference().unwrap_or_else(system);
        let tag = choice
            .split(['.', '@'])
            .next()
            .unwrap_or_default()
            .replace('-', "_");
        let base = tag.split('_').next().unwrap_or_default();
        for candidate in [&tag, base] {
            if let Some(key) = CATALOGS.keys().find(|k| k.eq_ignore_ascii_case(candidate)) {
                return key;
            }
        }
        CATALOGS
            .keys()
            .copied()
            .filter(|tag| {
                tag.split('_')
                    .next()
                    .is_some_and(|s| s.eq_ignore_ascii_case(base))
            })
            .min()
            .unwrap_or("de")
    });
    *SELECTED
}

pub fn tr(key: &'static str) -> &'static str {
    CATALOGS
        .get(language())
        .and_then(|c| c.get(key))
        .or_else(|| CATALOGS.get("de")?.get(key))
        .map_or(key, String::as_str)
}
