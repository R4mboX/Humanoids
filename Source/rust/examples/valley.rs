//! An offline art study on a copy of the natural valley. No database or live server.
use humanoids::{encode_blocks, generator::Generator};
use serde_json::{Value, json};
use std::io;

fn main() -> anyhow::Result<()> {
    let terrain = Generator::versioned(1, 13, 1.0, 28)?;
    let mut chunks = Vec::new();
    let orchard = [
        (55, -42),
        (58, -47),
        (60, -39),
        (63, -44),
        (65, -50),
        (34, -35),
    ];
    for z in -11..=4 {
        for x in -7..=12 {
            let at = [x, z];
            let mut chunk = terrain.chunk(at);
            let mut blocks = chunk.blocks.to_vec();
            // The cottage has a level foundation. The bend and cave are natural.
            for j in 0..256 {
                let (u, v) = (16 * x + j % 16, 16 * z + j / 16);
                let mut fill = |y: i32, id: u16| {
                    blocks[(j + y * 256) as usize] = id;
                };
                if (43..=52).contains(&u) && (-46..=-40).contains(&v) {
                    fill(30, 2);
                    fill(31, 1);
                    fill(32, 0);
                } else if (-40..=-27).contains(&v)
                    && (u - (47 - (v + 40) / 2)).abs() <= i32::from(v % 3 == 0 || u % 2 == 0)
                {
                    fill(terrain.column(u, v).top.into(), 6);
                }
            }
            chunk.objects.retain(|t| {
                let u = t["p"][0].as_f64().unwrap();
                let v = t["p"][2].as_f64().unwrap();
                !(32.0..55.).contains(&u) || !(-49.0..=-21.).contains(&v)
            });
            for (i, (u, v)) in orchard.into_iter().enumerate() {
                if [u >> 4, v >> 4] != at {
                    continue;
                }
                let y = terrain.column(u, v).top + 1;
                chunk.objects.retain(|t| {
                    let p = &t["p"];
                    (p[0].as_f64().unwrap() - u as f64).hypot(p[2].as_f64().unwrap() - v as f64)
                        > 3.8
                });
                chunk.objects.push(json!({"id":format!("obst{i}"),"kind":0,"p":[u as f64+0.5,y,v as f64+0.5],
                    "state":{"form":i,"angle":0.74*i as f64,"size":if i==5{1.18}else{0.78},"fruit":true}}));
            }
            chunks.push(json!({"at":at,"current":chunk.current,"data":encode_blocks(&blocks),"objects":chunk.objects}));
        }
    }
    let views: Value = json!([
        ["Wiese", [34., 36.4, -17.5], [39.5, 35., -43.]],
        ["Fenster", [47.4, 34.1, -35.5], [46., 34., -42.]],
        ["Ufer", [23., 30.4, -36.], [39., 32., -47.]],
        ["Wald", [88.7, 37.1, -56.], [91., 37., -63.]],
        ["Höhle", [16.5, 36.8, -63.5], [18.4, 36.1, -66.8]]
    ]);
    serde_json::to_writer(io::stdout().lock(), &json!({"views":views,"chunks":chunks}))?;
    Ok(())
}
