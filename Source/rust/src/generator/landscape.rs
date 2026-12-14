//! Generators 2 and 3. First choose the scale and relief of a region, then its ground
//! cover. A patch of exposed stone must not turn a plain into a mountain.
use super::{Column, Generator, noise::smooth};

pub(super) struct Land {
    pub elevation: f64,
    pub mountains: f64,
    pub hills: f64,
}

impl Generator {
    // Doubling a biome's area takes sqrt(2) along each axis. Only scale
    // regional fields and drainage spacing. Local detail stays in blocks.
    pub(super) fn region_scale(self) -> f64 {
        if self.version >= 3 {
            std::f64::consts::SQRT_2
        } else {
            1.
        }
    }

    // All distances here are in unscaled blocks. Distort the coordinates of
    // the whole landscape, rather than picking a new origin for each chunk.
    pub(super) fn landscape_point(self, x: i32, z: i32) -> (f64, f64) {
        let (x, z) = (x as f64 / self.scale, z as f64 / self.scale);
        let region = self.region_scale();
        let warp = |a, b, s| {
            39. * region * self.field(a, b, 264. * region, s)
                + 11. * self.field(a, b, 76., s + 1)
                + 2.5 * self.field(a, b, 21., s + 2)
        };
        (x + warp(x, z, 101), z + warp(x, z, 104))
    }

    pub(super) fn land(self, x: f64, z: f64) -> Land {
        let n = |size, salt| self.field(x, z, size, salt);
        let regional = |size: f64, salt| n(size * self.region_scale(), salt);
        // Shifting the shoreline across the shelf changes the land area
        // without submerging all the lowland at the highest sea setting.
        let continent = 0.23
            + regional(870., 107)
            + 0.47 * regional(385., 108)
            + 0.19 * regional(140., 109)
            + 0.064 * n(51., 110)
            + 0.024 * n(18., 111)
            + (28. - f64::from(self.sea)) * 0.036;
        if continent < 0. {
            return Land {
                elevation: (continent * 28.).max(4. - f64::from(self.sea)),
                mountains: 0.,
                hills: 0.,
            };
        }
        let inland = smooth(0., 0.22, continent);
        let mountains = smooth(
            0.23,
            0.83,
            regional(445., 112) + 0.36 * regional(184., 113) + 0.14 * regional(75., 114),
        ) * smooth(0.01, 0.32, continent);
        let hills =
            smooth(0.02, 0.79, regional(292., 115) + 0.23 * regional(98., 116)) * (1. - mountains);
        let plain = 3.6 + 1.15 * n(175., 117) + 0.66 * n(72., 118) + 0.22 * n(27., 119);
        let rolling = hills * (10. + 3.6 * n(92., 120) + 1.4 * n(41., 121));
        let ridge = (n(102., 122) + 0.34 * n(44., 123)).abs().min(1.);
        let peaks = mountains * (17. + 25. * (1. - ridge) + 4.2 * n(32., 124) + 1.2 * n(12., 125));
        let elevation = inland * (plain + rolling) + 1.65 * continent + peaks;
        Land {
            elevation,
            mountains,
            hills,
        }
    }

    fn landscape_height(self, land: &Land) -> u8 {
        (f64::from(self.sea) + land.elevation)
            .round()
            .clamp(5., 87.) as u8
    }

    pub(super) fn terrain_height(self, x: i32, z: i32) -> u8 {
        let (u, v) = self.landscape_point(x, z);
        self.landscape_height(&self.surface(u, v).0)
    }

    pub(super) fn landscape_column(self, x: i32, z: i32) -> Column {
        let (u, v) = self.landscape_point(x, z);
        let (land, water) = self.surface(u, v);
        let top = self.landscape_height(&land);
        let slope = [(1, 0), (-1, 0), (0, 1), (0, -1)]
            .into_iter()
            .map(|(i, j)| self.terrain_height(x + i, z + j).abs_diff(top))
            .max()
            .unwrap();
        let climate = |size: f64, salt| self.field(u, v, size * self.region_scale(), salt);
        let moisture = (0.45
            + water.wetness * 0.12
            + 0.32 * climate(158., 126)
            + 0.13 * climate(65., 127)
            + 0.07 * climate(24., 128)
            + 0.10 * (1. - smooth(0., 3., land.elevation)))
        .clamp(0., 1.);
        let temperature = 19. + 4.5 * climate(215., 129) - 0.47 * land.elevation - 2. * moisture;
        let forest = smooth(0.42, 0.69, moisture + 0.11 * climate(86., 130))
            * smooth(1., 8., temperature)
            * (1. - smooth(0.22, 0.64, land.mountains));
        let (biome, material) = if top < self.sea {
            (
                water.biome,
                if land.elevation < -9. {
                    6
                } else if water.biome != 9 && moisture > 0.71 {
                    7
                } else {
                    4
                },
            )
        } else if top == self.sea {
            (6, if slope >= 3 { 1 } else { 4 })
        } else if land.mountains > 0.32 {
            if temperature < 1. && slope < 3 {
                (5, 17)
            } else {
                (
                    12,
                    if slope >= 2 || land.mountains > 0.68 {
                        1
                    } else {
                        3
                    },
                )
            }
        } else if forest > 0.55 {
            (10, 3)
        } else if water.wetness > 0.7 {
            (3, 3)
        } else if land.mountains > 0.10 || land.hills > 0.23 {
            (1, 3)
        } else {
            (11, 3)
        };
        let mut col = Column {
            top,
            slope,
            biome,
            material,
            moisture,
            temperature,
            object: None,
        };
        col.object = self.vegetation(x, z, col, forest);
        col
    }
}

impl Generator {
    /// At overview scale a river may be narrower than the pixel spacing.
    /// Inspect the footprint before representing it as uninterrupted land.
    /// This is a display sample only. Spawn validation always uses real cells.
    pub fn preview_pixel(self, x: i32, z: i32, step: u8) -> [u16; 3] {
        let col = self.column(x, z);
        let mut pixel = [u16::from(col.top), u16::from(col.biome), col.material];
        if self.version < 2 || step < 8 || col.top < self.sea {
            return pixel;
        }
        let width = i32::from(step);
        let spacing = if step == 32 { 8 } else { 4 };
        let offsets = || ((spacing - width) / 2..width / 2).step_by(spacing as usize);
        for dx in offsets() {
            for dz in offsets() {
                let (u, v) = self.landscape_point(x + dx, z + dz);
                let (land, water) = self.surface(u, v);
                if water.biome == 8 {
                    return [self.landscape_height(&land).into(), 8, 4];
                }
                if water.biome == 7 {
                    pixel = [self.landscape_height(&land).into(), 7, 4];
                }
            }
        }
        pixel
    }
}
