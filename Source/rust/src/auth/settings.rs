//! Saved preferences are shared with the three clients. Local window data and
//! the effective device limits are intentionally absent from this contract.
use serde_json::Value;
use std::{collections::HashSet, sync::LazyLock};

static SPEC: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../../../contracts/preferences.json")).unwrap()
});

pub fn valid(value: &Value) -> bool {
    let Some(all) = value.as_object() else {
        return false;
    };
    let ranges = SPEC["ranges"].as_object().unwrap();
    let flags = SPEC["flags"].as_array().unwrap();
    let actions = SPEC["keys"].as_object().unwrap();
    if all.len() != ranges.len() + flags.len() + 1
        || flags
            .iter()
            .any(|k| !value[k.as_str().unwrap()].is_boolean())
    {
        return false;
    }
    for (name, rule) in ranges {
        let Some(n) = value[name].as_f64() else {
            return false;
        };
        if name == "grass" && n == 0. {
            continue;
        }
        if n < rule[0].as_f64().unwrap()
            || n > rule[1].as_f64().unwrap()
            || (rule[3].as_f64() == Some(1.) && n.fract() != 0.)
        {
            return false;
        }
    }
    let Some(keys) = value["keys"].as_object() else {
        return false;
    };
    let mut used = HashSet::new();
    keys.len() == actions.len()
        && actions.keys().all(|name| {
            let entry = &value["keys"][name];
            let Some(code) = entry.as_str() else {
                return false;
            };
            (1..=32).contains(&code.len())
                && code.as_bytes()[0].is_ascii_alphabetic()
                && code.bytes().all(|b| b.is_ascii_alphanumeric())
                && !code.starts_with("Digit")
                && !SPEC["reserved"].as_array().unwrap().contains(entry)
                && used.insert(code)
        })
}
