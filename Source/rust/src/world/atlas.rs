//! Map jobs share the terrain writer. Earlier saves are visible here, later
//! changes are overlaid from the submitted snapshot of the current tick.
use super::Key;
use crate::{CATALOG, generator::Generator, storage::WorldDb};
use anyhow::{Result, ensure};
use base64::{Engine, engine::general_purpose::STANDARD};
use rusqlite::{Connection, OptionalExtension, params};
use serde_json::{Value, json};
use std::sync::mpsc;

pub type Tiles = Vec<(Key, Value)>;

pub struct Request {
    pub owner: String,
    pub cells: Vec<(Key, Vec<u8>)>,
    pub answer: mpsc::Sender<Result<Tiles>>,
}

fn mask(db: &Connection, owner: &str, [x, z]: Key) -> Result<Vec<u8>> {
    let n = CATALOG.world.tile.pow(2) / 8;
    let bits: Vec<u8> = db
        .prepare_cached("SELECT mask FROM exploration WHERE player=? AND x=? AND z=?")?
        .query_row(params![owner, x, z], |row| row.get(0))
        .optional()?
        .unwrap_or_else(|| vec![0; n]);
    ensure!(bits.len() == n, "Ungültige Erkundungsdaten");
    Ok(bits)
}

fn merge(saved: &mut [u8], new: &[u8]) -> bool {
    let mut changed = false;
    for (a, b) in saved.iter_mut().zip(new) {
        changed |= *a & b != *b;
        *a |= b;
    }
    changed
}

pub fn write(db: &Connection, owner: &str, at: Key, bits: &[u8]) -> Result<()> {
    let mut saved = mask(db, owner, at)?;
    if merge(&mut saved, bits) {
        db.prepare_cached("INSERT OR REPLACE INTO exploration VALUES (?,?,?,?)")?
            .execute(params![owner, at[0], at[1], saved])?;
    }
    Ok(())
}

impl Request {
    pub fn render(self, world: &WorldDb) {
        let _ = self.answer.send(self.tiles(world));
    }

    fn tiles(&self, world: &WorldDb) -> Result<Tiles> {
        let generator = Generator::from_map(&world.info)?;
        let w = CATALOG.world.tile;
        let mut tiles = Vec::new();
        for &(at, ref delta) in &self.cells {
            let mut bits = mask(&world.db, &self.owner, at)?;
            merge(&mut bits, delta);
            if bits.iter().all(|&b| b == 0) {
                continue;
            }
            // Only explored pixels get a record. Unknown terrain never leaves the server.
            let mut terrain = Vec::new();
            for index in 0..w * w {
                if bits[index / 8] & (1 << (index % 8)) == 0 {
                    continue;
                }
                let x = at[0] * w as i32 + (index % w) as i32;
                let z = at[1] * w as i32 + (index / w) as i32;
                let c = generator.column(x, z);
                let mut color: [u8; 3] = match c.biome {
                    6 => [238, 211, 149],
                    7 => [79, 151, 192],
                    8 => [68, 132, 180],
                    9 => [47, 114, 157],
                    11 => [182, 214, 133],
                    12 => [161, 153, 135],
                    5 => [230, 235, 239],
                    4 => [156, 146, 132],
                    3 => [128, 176, 112],
                    10 => [70, 126, 90],
                    2 => [170, 187, 115],
                    1 => [151, 181, 99],
                    _ => [167, 201, 119],
                };
                if c.object == Some(0) {
                    color = [51, 106, 82]
                }
                let shade = if c.top < world.info.sea {
                    -i32::from((world.info.sea - c.top).min(9)) * 4
                } else {
                    i32::from(c.top / 3) * 4
                        - i32::from(world.info.sea / 3) * 4
                        - i32::from(c.slope) * 6
                };
                let [r, g, b] = color.map(|n| (i32::from(n) + shade).clamp(0, 255) as u8);
                terrain.extend([r, g, b, c.top, c.biome]);
            }
            tiles.push((
                at,
                json!({"at":at,"mask":STANDARD.encode(bits),"terrain":STANDARD.encode(terrain)}),
            ));
        }
        Ok(tiles)
    }
}
