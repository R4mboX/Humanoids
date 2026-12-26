//! Compiled only in an explicitly selected development build.
use crate::{
    CATALOG, chunk_len,
    simulation::Identity,
    world::{Chunk, World},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{collections::BTreeMap, fs, io, path::Path, sync::Arc};

#[derive(Deserialize)]
struct Route {
    chunks: BTreeMap<String, Source>,
}
#[derive(Deserialize)]
struct Source {
    data: Vec<u16>,
    trees: Vec<Value>,
}

pub fn load(folder: &Path) -> io::Result<(World, BTreeMap<String, Identity>)> {
    let route: Route = serde_json::from_slice(&fs::read(folder.join("route.json"))?)?;
    let accounts: BTreeMap<String, Identity> =
        serde_json::from_slice(&fs::read(folder.join("roster.json"))?)?;
    if accounts.len() != 3 || accounts.keys().any(|key| key.len() != 64) {
        return Err(io::Error::other("Drei lokale Spielerkonten erforderlich"));
    }
    let mut chunks = BTreeMap::new();
    for x in 0_i32..=4 {
        for z in 0_i32..=4 {
            if (x - 2).pow(2) + (z - 2).pow(2) > 7 {
                continue;
            }
            let key = format!("{x},{z}");
            let src = route
                .chunks
                .get(&key)
                .ok_or_else(|| io::Error::other("Referenzchunk fehlt"))?;
            let mut blocks = Vec::with_capacity(chunk_len());
            for pair in src.data.as_chunks::<2>().0 {
                let (block, n) = (pair[0], pair[1] as usize);
                if n == 0
                    || n > chunk_len() - blocks.len()
                    || !CATALOG
                        .items
                        .iter()
                        .any(|item| item.block && item.id == block)
                {
                    return Err(io::Error::other("Ungültige Referenzdaten"));
                }
                blocks.resize(blocks.len() + n, block);
            }
            if blocks.len() != chunk_len() || !src.data.len().is_multiple_of(2) {
                return Err(io::Error::other("Unvollständige Referenzdaten"));
            }
            let objects=src.trees.iter().enumerate().map(|(i,t)|json!({
                "id":format!("{key}-{i}"),"kind":t["kind"],"p":[t["x"],t["y"],t["z"]],"state":t
            })).collect();
            chunks.insert([x, z], Chunk::new(Arc::from(blocks), objects, 1));
        }
    }
    Ok((
        World {
            ships: Default::default(),
            rivers: None,
            sea: 42,
            name: "Referenz".into(),
            id: "referenz".into(),
            chunks,
            workshops: Default::default(),
            flow: Default::default(),
            stream: None,
            spawn: [35.5, 46., 46.5],
        },
        accounts,
    ))
}
