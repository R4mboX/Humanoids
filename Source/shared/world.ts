import { B, solid } from './items.js'
export const W = 16,
  H = 96,
  SEA = 29,
  DAY = 86400000,
  GEN = 4
export const clamp = (n: number, a = 0, b = 1) => Math.max(a, Math.min(n, b))
export const key = (x: number, z: number) => Math.floor(x / W) + ',' + Math.floor(z / W)
export const index = (x: number, y: number, z: number) => (x & 15) + 16 * (z & 15) + 256 * y
export type Pos = { x: number; y: number; z: number }
export type Config = { gen?: number; seed: number; scale: number; sea: number }
export type World = Config & {
  id: string
  name: string
  created?: number
  anchor: number
  seasonShift?: number
  spawn: Pos
  gen: number
}
export const dist = (a: Pos, b: Pos) => Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z)
export type Read = ((x: number, y: number, z: number) => number) & {
  loaded?: (x: number, z: number) => boolean
  collision?: (p: Pos, feet: number, head: number) => number
}
export function hash(x: number, z: number, s: number) {
  let h = Math.imul(x, 0x354619ab) ^ Math.imul(z, 0x6a3bdabb) ^ Math.imul(s, 0x2d3f7219)
  h = Math.imul(h ^ (h >>> 16), 0x7feb352d)
  h = Math.imul(h ^ (h >>> 15), 0x846ca68b)
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296
}
const fade = (x: number) => x * x * (3 - 2 * x)
export const mix = (a: number, b: number, x: number) => a + (b - a) * x
export function noise(x: number, z: number, size: number, s: number) {
  x /= size
  z /= size
  const a = Math.floor(x),
    b = Math.floor(z),
    u = fade(x - a),
    v = fade(z - b)
  return (
    mix(mix(hash(a, b, s), hash(a + 1, b, s), u), mix(hash(a, b + 1, s), hash(a + 1, b + 1, s), u), v) * 2 - 1
  )
}
function volume(x: number, y: number, z: number, size: number, s: number) {
  const n = y / size,
    l = Math.floor(n)
  return mix(noise(x, z, size, s + 37 * l), noise(x, z, size, s + 37 * (l + 1)), fade(n - l))
}
export const biomes = [
  'Grasland',
  'Hügelland',
  'Bergwiesen',
  'Auen',
  'Hochland',
  'Schneefeld',
  'Küste',
  'See',
  'Fluss',
  'Ozean',
  'Laubwald',
]
export const terrainColors = [
  '#a3bc5c',
  '#689550',
  '#347364',
  '#7baf7b',
  '#928978',
  '#eaf3ed',
  '#eaca89',
  '#388bab',
  '#47b9c9',
  '#255782',
  '#34633f',
]
const wrap = (v: number, period: number) => v - Math.floor(v / period + 0.5) * period
const smooth = (from: number, to: number, v: number) => fade(clamp((v - from) / (to - from)))

// Gen 2. Warp a continuous drainage coordinate system, not the finished voxel
// heights. Evaluate both sides of a watershed with the same upland profile.
type Column = {
  y: number
  water: number
  top: number
  biome: number
  temp: number
  moist: number
  flow: number
  deep: number
  clearance: number
}
const basins = new Map<string, number>()
export function column(c: Config, X: number, Z: number, ponds = true): Column {
  const { seed: s, sea } = c
  const modern = (c.gen ?? GEN) >= 4
  const angle = modern ? hash(s, 17, 593) * Math.PI : 0
  const x = (X * Math.cos(angle) + Z * Math.sin(angle)) / c.scale,
    z = (Z * Math.cos(angle) - X * Math.sin(angle)) / c.scale
  const u = x + noise(x, z, 107, s + 71) * 22 + noise(x, z, 39, s + 72) * 5
  const v = z + noise(x, z, 113, s + 73) * 24 + noise(x, z, 34, s + 74) * 4
  const n = (size: number, k: number) => noise(u, v, size, s + k)
  const fine = noise(x, z, 6, s + 1)
  const hills = n(59, 2) * 0.67 + n(27, 11) * 0.24 + n(13, 13) * 0.09
  const drainage =
    (modern ? noise(x, z, 560, s + 545) * 115 : 0) +
    z +
    110 +
    noise(x, z, 235, s + 24) * 52 +
    noise(x, z, 97, s + 25) * 12
  const signed = wrap(drainage, 1280)
  const d = Math.abs(signed)
  const coast = 436 - d + 79 * n(196, 4) + 19 * n(46, 5) + 5 * n(18, 6)
  const deep = clamp(-coast / 70)
  const island = smooth(0.39, 0.86, n(62, 14)) * smooth(-8, -68, coast)
  const ocean = sea + clamp(coast * 0.21, -17, 9) + 2 * hills + fine * 0.56 + island * (24 + 5 * n(21, 15))

  // The axis bends on several scales. Each tributary terminates before
  // a catchment boundary. Its channel and influence vanish at the spring.
  const axis =
    (modern ? noise(u, v, 410, s + 102) * 126 + noise(u, v, 154, s + 176) * 33 : 0) +
    u +
    noise(0, z, 104, s + 7) * 34 +
    noise(0, z, 26, s + 44) * 6
  const basin = Math.floor((axis + 164) / 328)
  const lateral = wrap(axis, 328)
  const basinSeed = s + Math.floor((drainage + 640) / 1280) * 977
  const sign = Math.sign(signed) || 1
  const branchSeed = basinSeed + sign * 267
  const region = lateral - (modern ? (hash(basin, 8, branchSeed) - 0.5) * 104 : 0)
  const source = modern ? 12 + hash(basin, 77, branchSeed) ** 2 * 238 : 0
  const lakeCenter = modern
    ? source + 44 + hash(basin, 7, branchSeed) * 125
    : 129 + Math.floor(hash(basin, 7, branchSeed) * 3) * 51
  const lake =
    (modern && hash(basin, 19, branchSeed) < 0.64 ? 0 : 1) * smooth(23, 8, Math.abs(d - lakeCenter))
  const width =
    (modern ? 1.9 + hash(basin, 17, branchSeed) * 4 : 3.8) +
    6.6 * smooth(0, 395, d) +
    1.2 * n(28, 85) +
    lake * (19 + 5 * n(27, 16))
  const trunk = Math.hypot(region, Math.max(0, source - d)) - width
  let distRiver = trunk
  const arms = modern ? Math.floor(hash(basin, 4, branchSeed) * 6) : 3
  for (let i = 0; i < arms; i++) {
    const join = modern
      ? mix(source + 45, 397, (i + 0.2 + hash(basin, i, branchSeed + 18) * 0.65) / arms)
      : 99 + 128 * i + hash(basin, i, branchSeed + 18) * 23
    if (d < join - 98 || d > join + 48) continue
    const a = region * (hash(basin, i, branchSeed + 9) < 0.5 ? -1 : 1)
    const span = modern
      ? Math.min((164 - Math.abs(region - lateral)) * 0.72, 22 + hash(basin, i, branchSeed + 92) * 94)
      : 69 + hash(basin, i, branchSeed + 92) * 31
    const reach = clamp(a, 0, span)
    const cross =
      d -
      join +
      reach * (modern ? 0.29 + 0.42 * hash(basin, i, branchSeed + 47) : 0.49) +
      Math.sin(reach * 0.099) * 5 +
      3 * n(18, 58)
    const side = Math.hypot(a - reach, cross) - mix(2.8, 1.55, reach / span)
    // Smooth minimum at the confluence avoids a sharp triangular bank.
    distRiver = Math.min(distRiver, side) - 1.5 * clamp(1 - Math.abs(distRiver - side) / 6) ** 2
  }
  if (modern) distRiver = mix(Math.min(68, distRiver), 68, smooth(119, 163, Math.abs(lateral)))
  const valley = smooth(0, 44, distRiver)
  const ridge = 1 - Math.abs(n(81, 8) + n(31, 9) * 0.3 + n(14, 32) * 0.09)
  const pass = 0.48 + 0.52 * smooth(0.0, 0.32, Math.abs(n(118, 29)))
  // Keep the exact v2 noise and arithmetic for existing worlds.
  const legacy = c.gen === 2
  const regionHeight = legacy ? 0 : n(238, 10) * 0.8 + n(128, 49) * 0.2
  const relief = legacy ? 1 : smooth(-0.04, 0.45, regionHeight)
  const ranges = legacy ? smooth(-0.21, 0.56, n(179, 10)) : smooth(0.24, 0.62, regionHeight)
  const mountain = ranges * smooth(0.21, 0.98, ridge) * pass
  const gullies = (1 - smooth(0.015, 0.29, Math.abs(n(43, 33) + 0.21 * n(16, 35)))) * 5
  const spine = mountain * (29 + 9 * n(37, 12) - gullies)
  // Land is never based on a rounded river level, even on a flat plain.
  const inland = legacy
    ? sea + 10 + 5.4 * n(154, 18) + 7.1 * hills + fine * 0.45 + spine
    : sea +
      11 +
      mix(1.65, 5.4, relief) * n(154, 18) +
      mix(0.95, 6.2, relief) * hills +
      fine * mix(0.095, 0.42, relief) +
      spine
  const lowland = mix(ocean, inland, smooth(0, 93, coast))

  // Continuous slope with a flat section around the lake. Only water is
  // quantised here. The surrounding bank tapers back to the original land.
  const course = d - (modern ? 1 - smooth(285, 350, d) : 1) * clamp(d - lakeCenter + 24, 0, 48)
  const head = sea + 10.42 * (1 - smooth(0, 284, course))
  const waterline = Math.floor(head)
  const rim = sea + smooth(0, 30, coast) * (head - sea)
  const dry = legacy
    ? Math.max(lowland, rim + 0.63 + 1.6 * smooth(0, 62, distRiver) + 0.51 * hills)
    : Math.max(lowland, rim + 0.66 + 0.53 * smooth(0, 62, distRiver) + 0.16 * hills)
  const bank = rim + 0.42 + Math.min(3.6, Math.max(0, distRiver) * 0.37) + fine * 0.31
  const margin = mix(bank, dry, smooth(0, 32, distRiver))
  const plain = mix(lowland, margin, smooth(-5, 19, coast))
  const river = distRiver <= 0 && coast > -14
  const depth = 1.02 + Math.min(6.7, Math.max(0, -distRiver) * 0.54) + lake * 1.35 + 0.48 * n(22, 52)
  const bed = Math.min(waterline - 1, head - depth)
  let y = Math.floor(clamp(river ? Math.min(plain, bed) : plain, 4, H - 12))
  let water = river ? waterline : sea
  let pool = false
  // Closed basins use a world-aligned lattice. Validate the entire apron once per basin.
  if (modern && ponds) {
    const size = Math.round(156 * c.scale),
      i = Math.floor(X / size),
      j = Math.floor(Z / size)
    if (hash(i, j, s + 916) < 0.66) {
      const cx = Math.round((i + 0.31 + 0.38 * hash(i, j, s + 911)) * size),
        cz = Math.round((j + 0.31 + 0.38 * hash(i, j, s + 912)) * size)
      const rx = (9 + 19 * hash(i, j, s + 914)) * c.scale,
        rz = (9 + 17 * hash(i, j, s + 915)) * c.scale
      const r = Math.hypot((X - cx) / rx, (Z - cz) / rz)
      if (r < 1.6) {
        const label = [s, c.scale, sea, i, j].join(',')
        let level = basins.get(label)
        if (level === undefined) {
          level = column(c, cx, cz, false).y - 1
          outer: for (let a = -1.65; a <= 1.66; a += 0.19)
            for (let b = -1.65; b <= 1.66; b += 0.19) {
              if (a * a + b * b > 2.9) continue
              const q = column(c, cx + a * rx, cz + b * rz, false)
              if (q.y <= sea + 2 || q.clearance < 10 || Math.abs(q.y - level) > 5) {
                level = 0
                break outer
              }
            }
          if (basins.size > 2048) basins.clear()
          basins.set(label, level)
        }
        if (level) {
          const rim = r + 0.17 * n(11, 917) + 0.07 * n(5, 918)
          pool = rim < 1
          if (pool) {
            water = level
            y = level - 1 - Math.floor((1 - rim) * (2 + 5 * hash(i, j, s + 919)))
          } else y = Math.round(mix(level + 1, y, smooth(1.13, 1.58, r)))
        }
      }
    }
  }
  const moist = n(96, 16) + 0.27 * n(37, 17) + 0.45 * (1 - valley)
  const temp = n(180, 18) * 0.55 - (y - sea - 13) / 30
  const alpine = y > sea + 29 && temp < -0.55
  const steep = mountain > 0.57 || y > sea + 25
  const biome = pool
    ? 7
    : y < water
      ? river
        ? lake > 0.4
          ? 7
          : 8
        : 9
      : y <= sea + 1 && coast < 32
        ? 6
        : alpine
          ? 5
          : steep
            ? 4
            : distRiver < 3 && moist > 0.28
              ? 3
              : n(93, 961) + n(26, 964) * 0.23 + moist * 0.18 > 0.43
                ? 10
                : temp < -0.2
                  ? 2
                  : moist > 0.21
                    ? 1
                    : 0
  const top =
    biome === 5
      ? B.Snow
      : biome === 4
        ? B.Rock
        : biome === 6 || biome === 9
          ? B.Sand
          : (biome >= 7 && biome < 10) || biome === 3
            ? fine > 0.03
              ? B.Clay
              : B.Gravel
            : B.Grass
  return { y, water, top, biome, temp, moist, flow: sign, deep, clearance: distRiver }
}
function cavity(x: number, y: number, z: number, seed: number) {
  const q = volume(x, y, z, 13, seed + 240)
  return (
    q > 0.64 ||
    (Math.abs(q) < 0.19 && Math.abs(volume(x, y, z, 9, seed + 300)) < 0.24) ||
    volume(x, y * 0.52, z, 5, seed + 420) > 0.84
  )
}

// A short horizontal passage from a dry ledge into an existing chamber.
// Determine the same entrances on both sides of a chunk boundary.
function cliffEntrances(c: Config, ox: number, oz: number, a: Uint16Array) {
  const cache = new Map<number, ReturnType<typeof column>>()
  function at(x: number, z: number) {
    const k = x - ox + (z - oz) * 64
    let t = cache.get(k)
    if (!t) cache.set(k, (t = column(c, x, z)))
    return t
  }
  // One candidate per four-block square. Include the border so a passage
  // is carved identically regardless of the order in which chunks load.
  for (let i = ox - 8; i < ox + W + 8; i += 4)
    for (let k = oz - 8; k < oz + W + 8; k += 4) {
      const x = i + Math.floor(hash(i, k, c.seed + 511) * 4)
      const z = k + Math.floor(hash(i, k, c.seed + 512) * 4)
      const foot = at(x, z),
        floor = foot.y
      if (floor <= foot.water || (foot.biome !== 4 && foot.biome !== 5)) continue
      for (const [dx, dz] of [
        [1, 0],
        [-1, 0],
        [0, 1],
        [0, -1],
      ]) {
        const slope = (d: number) => at(x + d * dx, z + d * dz)
        if (slope(1).y <= floor || slope(2).y - floor < 3) continue
        for (let j = 1; j <= 8; j++) {
          const wall = slope(j)
          if ((wall.biome !== 4 && wall.biome !== 5) || wall.y - floor < (j === 1 ? 1 : 3)) break
          if (wall.y < floor + 7) continue
          const px = x + j * dx,
            pz = z + j * dz
          if (!cavity(px, floor + 1, pz, c.seed) || !cavity(px, floor + 2, pz, c.seed)) break
          // Keep a solid landing and two free head blocks up to the cave.
          for (let d = 1; d <= j; d++) {
            const tx = x + dx * d,
              tz = z + dz * d
            if (tx < ox || tx >= ox + W || tz < oz || tz >= oz + W) continue
            a[index(tx, floor, tz)] = B.Rock
            a[index(tx, floor + 1, tz)] = a[index(tx, floor + 2, tz)] = B.Air
          }
          break
        }
      }
    }
}
export function generate(c: Config, cx: number, cz: number, legacyCaves = false) {
  const a = new Uint16Array(256 * H),
    s = c.seed,
    ox = cx * W,
    oz = cz * W
  let mountain = false
  function set(x: number, y: number, z: number, n: number) {
    if (x >= ox && x < ox + W && z >= oz && z < oz + W && y >= 0 && y < H) a[index(x, y, z)] = n
  }
  for (let z = oz; z < oz + W; z++)
    for (let x = ox; x < ox + W; x++) {
      const t = column(c, x, z),
        h = t.y
      if (t.biome === 4 || t.biome === 5) mountain = true
      const rock = t.top === 3 && noise(x, z, 7, s + 116) > 0.59
      const exposed =
        rock &&
        ([
          [2, 0],
          [-2, 0],
          [0, 2],
          [0, -2],
        ].some(([dx, dz]) => Math.abs(column(c, x + dx, z + dz).y - h) > 1) ||
          noise(x, z, 7, s + 116) > 0.957)
      for (let y = 0; y <= h; y++) {
        let b =
          y === 0
            ? 18
            : y === h
              ? exposed
                ? 1
                : t.top
              : y > h - 3 && t.top !== 1
                ? t.top === 3 || t.top === 17
                  ? 2
                  : t.top
                : 1
        const nearSurface = legacyCaves && (t.top === 1 || rock) && !(y > h - 4 && h < t.water)
        if (y > 3 && (y < h - 4 || nearSurface) && cavity(x, y, z, s))
          b = y < c.sea - 16 && volume(x, y, z, 13, s + 240) > 0.54 ? B.Water : B.Air
        set(x, y, z, b)
      }
      for (let y = h + 1; y <= t.water; y++) set(x, y, z, B.Water)
    }
  if (!legacyCaves && mountain) cliffEntrances(c, ox, oz, a)
  return a
}
export function spawn(c: Config, startX = 0, startZ = 0, exact = false) {
  const reject = (why: string) => {
    if (exact) throw Error(why)
  }
  const cache = new Map<string, Uint16Array>()
  const get: Read = (x, y, z) => {
    const k = key(x, z)
    if (!cache.has(k)) cache.set(k, generate(c, Math.floor(x / 16), Math.floor(z / 16)))
    return cache.get(k)![index(x, y, z)]
  }
  for (let r = 0; r <= (exact ? 0 : 170); r += 2)
    for (let k = 0; k < Math.max(1, r * 2); k++) {
      const x = Math.round(startX + r * Math.cos(k * 2.4)),
        z = Math.round(startZ + r * Math.sin(k * 2.4))
      const t = column(c, x, z),
        y = t.y + 1
      if (t.y < t.water) {
        reject('Der gewählte Punkt liegt im Wasser.')
        continue
      }
      if (t.top !== 3 || (t.biome > 2 && t.biome !== 10)) {
        reject('Bitte einen trockenen Grass-Block im Flachland wählen.')
        continue
      }
      // Prefer a broad level site before testing individual spawn blocks.
      // Widen the tolerance on difficult islands. Manual choices stay exact.
      if (!exact && c.gen !== 2 && r < 100) {
        const radius = r < 58 ? 16 : 8
        let min = t.y,
          max = t.y
        for (let i = -radius; i <= radius && max - min <= 1; i += radius / 2)
          for (let j = -radius; j <= radius; j += radius / 2) {
            const sample = column(c, x + i, z + j)
            if (sample.y < sample.water) {
              max = Infinity
              break
            }
            min = Math.min(min, sample.y)
            max = Math.max(max, sample.y)
          }
        if (max - min > 1) continue
      }
      let ok = true
      for (let dx = -2; dx <= 2 && ok; dx++)
        for (let dz = -2; dz <= 2; dz++) {
          if (Math.abs(column(c, x + dx, z + dz).y - y + 1) > 1 || solid(get(x + dx, y + 1, z + dz))) {
            ok = false
            break
          }
        }
      if (!ok) {
        reject('Hier ist es zu steil oder es fehlt eine freie Baufläche von 5 × 5 Blöcken.')
        continue
      }
      if (get(x, y - 1, z) !== 3 || get(x, y, z) || solid(get(x, y + 2, z))) {
        reject('Der Boden ist ungeeignet oder der Einstieg ist versperrt.')
        continue
      }
      if (!exact && r < 60) {
        let clear = true
        for (let j = 1; j <= 7; j++)
          for (let i = -3; i <= 3; i++) if (solid(get(x + i, y + 1, z - j))) clear = false
        if (!clear) continue
      }
      return { x: x + 0.5, y, z: z + 0.5 }
    }
  throw new Error('Dort fehlt ein freier, trockener Grass-Block. Anderen Punkt wählen.')
}
export function encode(a: Uint16Array) {
  const result: number[] = []
  for (let i = 0; i < a.length;) {
    let j = i + 1
    while (j < a.length && a[j] === a[i]) j++
    result.push(a[i], j - i)
    i = j
  }
  return result
}
export function decode(rle: number[]) {
  const a = new Uint16Array(H * 256)
  for (let i = 0, k = 0; i < rle.length; i += 2) {
    a.fill(rle[i], k, k + rle[i + 1])
    k += rle[i + 1]
  }
  return a
}
export const seasons = ['Frühling', 'Sommer', 'Herbst', 'Winter']
export const timeZone = 'Europe/Berlin'
const clock = new Intl.DateTimeFormat('de-DE', {
  timeZone,
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hourCycle: 'h23',
})
// Berlin midnight precedes UTC midnight by one or two hours. Check the
// offset at each boundary independently, including days with a DST change.
const boundaries = new Map<number, number>()
function midnight(date: number) {
  let at = boundaries.get(date)
  if (at === undefined) {
    at = date * DAY - 7200000
    if (!clock.format(at).startsWith('00:')) at += 3600000
    if (boundaries.size > 64) boundaries.clear()
    boundaries.set(date, at)
  }
  return at
}
export function localDate(t: number) {
  const utc = Math.floor(t / DAY)
  return utc + Number(t >= midnight(utc + 1))
}

export function calendar(anchor: number, now: number, offset = 0, shift = 0) {
  const date = localDate(now)
  const days = Math.max(0, date - localDate(anchor))
  const season = (days + shift) % 4
  const server = clock.format(now)
  const [serverH, serverM, s] = server.split(':').map(Number)
  const minutes = (serverH * 60 + serverM + offset + 1440) % 1440
  const h = Math.floor(minutes / 60),
    m = minutes % 60
  const time = offset ? [h, m, s].map((v) => String(v).padStart(2, '0')).join(':') : server
  const hour = h + m / 60 + s / 3600
  const phase = now - midnight(date)
  const blend = fade(clamp(phase / 1200000))
  const prev = (season + 3) % 4
  const lengths = [12, 15, 12, 9]
  const length = mix(lengths[prev], lengths[season], days === 0 ? 1 : blend)
  const sun = Math.sin((Math.PI * (hour - 12 + length / 2)) / length)
  return {
    time,
    serverDay:days+1,
    season,
    blend: days === 0 ? 1 : blend,
    prev,
    hour,
    sun,
    day: clamp(0.17 + sun * 1.6),
    next: midnight(date + 1) - now,
  }
}
