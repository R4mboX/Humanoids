import { B, id, items, solid } from '../shared/items.js'
import { hash, H, index } from '../shared/world.js'
const dirs = [
  [1, 0, 0],
  [-1, 0, 0],
  [0, 1, 0],
  [0, -1, 0],
  [0, 0, 1],
  [0, 0, -1],
]
const faces = [
  [1, 3, 7, 5],
  [4, 6, 2, 0],
  [2, 6, 7, 3],
  [4, 0, 1, 5],
  [5, 7, 6, 4],
  [0, 2, 3, 1],
]
const full = new Set(Object.values(B).filter(solid) as number[])
const colors = Object.fromEntries(Object.entries(items).map(([k, v]) => [k, parseInt(v.color.slice(1), 16)]))
function buffers() {
  const verts: number[] = [],
    colors: number[] = [],
    extra: number[] = [],
    ix: number[] = [],
    cave = Array.from({ length: H }, () => [] as number[]),
    ranges = new Uint32Array(H + 1)
  return {
    verts,
    colors,
    extra,
    ix,
    cave,
    ranges,
    pack: () => {
      // Prefix lengths let the renderer include just the reachable depths.
      ranges[H] = ix.length
      for (let y = H - 1; y >= 0; y--) {
        for (const i of cave[y]) ix.push(i)
        ranges[y] = ix.length
      }
      return {
        pos: new Float32Array(verts),
        tint: new Float32Array(colors),
        data: new Float32Array(extra),
        ix: new Uint32Array(ix),
      }
    },
  }
}
self.onmessage = ({ data: { k, blocks, sides, diagonals, seed, rev, far } }) => {
  const [cx, cz] = k.split(',').map(Number),
    ox = cx * 16,
    oz = cz * 16
  const tufts: number[] = [],
    openings: number[] = []
  const opaque = buffers(),
    water = buffers(),
    currents: number[] = [],
    tops = new Uint8Array(18 * 18)
  const get = (x: number, y: number, z: number) => {
    if (y < 0) return 18
    if (y >= H) return 0
    if ((x < 0 || x > 15) && (z < 0 || z > 15)) return diagonals?.[+(x > 15) + 2 * +(z > 15)]?.[y] ?? 0
    const side = x > 15 ? 0 : x < 0 ? 1 : z > 15 ? 2 : z < 0 ? 3 : -1
    if (side >= 0) return sides[side]?.[16 * y + ((side < 2 ? z : x) & 15)] || 0
    return blocks[index(x, y, z)]
  }
  for (let z = -1; z <= 16; z++)
    for (let x = -1; x <= 16; x++)
      for (let y = H - 1; y >= 0; y--) {
        const n = get(x, y, z)
        if (!n || n === 5) continue
        const i = (z + 1) * 18 + x + 1
        tops[i] = y + 1
        break
      }
  // At each column keep the steepest angle to a nearby occluder in the
  // morning and evening directions. The shader interpolates it with the sun.
  const horizons = new Float32Array(512)
  if (!far)
    for (let z = 0; z < 16; z++)
      for (let x = 0; x < 16; x++) {
        const h = tops[(z + 1) * 18 + x + 1]
        for (let sign = 0; sign < 2; sign++)
          for (let i = 1; i <= 8; i++) {
            const xx = x + (sign ? i : -i),
              zz = z - Math.round(i * 0.55)
            if (xx < -1 || xx > 16 || zz < -1) break
            const j = 2 * (x + 16 * z) + sign
            horizons[j] = Math.max(horizons[j], Math.min(1, (tops[(zz + 1) * 18 + xx + 1] - h) / i))
          }
      }
  let X = 0,
    Y = 0,
    Z = 0,
    sky = 0,
    variation = 1
  // The four water channels describe the edges +X, -X, +Z, -Z.
  // Positive edges drain, negative edges receive a falling sheet.
  function waterEdge(dx: number, dz: number) {
    const x = X + dx,
      z = Z + dz
    if (get(x, Y + 1, z) === B.Water) return -1
    // A higher ledge can have rock underneath its water.
    if (solid(get(x, Y, z))) {
      for (let h = Y + 1; h < H && !get(X, h, Z); h++) {
        const n = get(x, h, z)
        if (n === B.Water) return -1
        if (!n) break
      }
      return 0
    }
    if (get(x, Y, z) === B.Water) return 0
    for (let y = Y; y > 0; y--) {
      const n = get(x, y, z)
      if (n) return n === B.Water ? 1 : 0
    }
    return 0
  }
  function box(b: number, tint: number, special = 0) {
    const liquid = b === B.Water
    const buf = liquid ? water : opaque
    const surface = liquid && get(X, Y + 1, Z) !== B.Water
    const edges = surface
      ? [waterEdge(1, 0), waterEdge(-1, 0), waterEdge(0, 1), waterEdge(0, -1)]
      : [0, 0, 0, 0]
    for (let f = 0; f < 6; f++) {
      const [u, v, q] = dirs[f]
      // A missing side at the streaming boundary faces away from the player.
      // Its neighbour will invalidate this mesh when the next column loads.
      if (
        !liquid &&
        (X + u < 0 || X + u > 15 || Z + q < 0 || Z + q > 15) &&
        sides[f > 1 ? f - 2 : f] === null
      )
        continue
      const adj = get(X + u, Y + v, Z + q)
      if (full.has(adj) || adj === b || (liquid && f === 3)) continue
      if (liquid && f !== 2) {
        // A single sheet from the lip to the pool also covers steps cut into rock.
        let landing = Y
        while (landing > 0 && !get(X + u, landing, Z + q)) landing--
        const falling = get(X + u, landing, Z + q) === B.Water
        if (falling && !surface) continue
        const top = surface ? 0.87 : 1
        const low = falling ? landing - Y - 0.13 : 0
        const profile = falling
          ? [
              [top, 0],
              [0.82, 0.095],
              [0.69, 0.15],
              [low, 0.15],
            ]
          : [
              [top, 0],
              [low, 0],
            ]
        for (let k = 1; k < profile.length; k++) {
          const start = water.verts.length / 3
          for (const i of faces[f]) {
            const [dy, out] = profile[i & 2 ? k - 1 : k]
            water.verts.push(ox + X + (i & 1 ? 1 : 0) + u * out, Y + dy, oz + Z + (i & 4 ? 1 : 0) + q * out)
            water.colors.push(0.12 * variation, 0.58 * variation, 0.68 * variation)
            water.extra.push(b, f, sky, special)
            currents.push(falling ? 1 : 0, falling ? dy - low : 2, surface ? top - dy : 2, 0)
          }
          water.ix.push(start, start + 1, start + 2, start, start + 2, start + 3)
        }
        continue
      }
      const j = buf.verts.length / 3
      const idx = 2 * (X + 16 * Z)
      const shadow =
        !far && f === 2 && sky > 0.9 && !special && b !== 5
          ? Math.round(horizons[idx] * 31) + 32 * Math.round(horizons[idx + 1] * 31)
          : 0
      const c = variation * (f === 2 ? 1 : f === 3 ? 0.58 : f < 2 ? 0.81 : 0.91)
      // Up to 25 stratified roots per exposed face. The jitter bounds
      // provide minimum spacing even across block boundaries.
      if (!far && b === B.Grass && f === 2 && !adj && Y + 1 === tops[(Z + 1) * 18 + X + 1]) {
        for (let k = 0; k < 25; k++) {
          const a = ox + X,
            d = oz + Z
          const rx = hash(a, d, seed + 3 * k),
            rz = hash(a, d, seed + 3 * k + 1)
          const shape = hash(a, d, seed + 3 * k + 2)
          if (shape < 0.08) continue
          tufts.push(
            a + ((k % 5) + 0.14 + 0.72 * rx) / 5,
            Y + 1,
            d + (Math.floor(k / 5) + 0.14 + 0.72 * rz) / 5,
            shape,
            c,
            shadow,
          )
        }
      }
      const occ = !far && f === 2 && b !== 5
      for (const i of faces[f]) {
        const px = ox + X + (i & 1 ? 1 : 0),
          py = Y + (i & 2 ? (surface ? 0.87 : 1) : 0),
          pz = oz + Z + (i & 4 ? 1 : 0)
        if (liquid) currents.push(...edges)
        buf.verts.push(px, py, pz)
        let ao = 1
        if (occ) {
          const a = i & 1 ? 1 : -1,
            d = i & 4 ? 1 : -1
          const neighbor = (dx: number, dz: number) => +full.has(id(get(X + dx, Y + 1, Z + dz)))
          ao -= 0.104 * (neighbor(a, 0) + neighbor(0, d) + neighbor(a, d))
        }
        const tone = c * ao
        buf.colors.push(
          ((tint >> 16) * tone) / 255,
          (((tint >> 8) & 255) * tone) / 255,
          ((tint & 255) * tone) / 255,
        )
        buf.extra.push(b, f, sky, shadow ? -shadow : special)
      }
      // A face belongs to the exterior if the adjacent space has open sky.
      const exterior = Y + v >= tops[(Z + 1 + q) * 18 + X + 1 + u]
      const indices = exterior ? buf.ix : buf.cave[Y]
      indices.push(j, j + 1, j + 2, j, j + 2, j + 3)
    }
  }
  for (let z = 0; z < 16; z++)
    for (let x = 0; x < 16; x++) {
      const top = tops[(z + 1) * 18 + x + 1]
      // Every sight line from open sky into a roofed void crosses
      // a horizontal edge from a lower column. Retain the opening per edge.
      for (const f of [0, 1, 4, 5]) {
        const [u, , v] = dirs[f],
          nx = x + u,
          nz = z + v
        if ((nx < 0 || nx > 15 || nz < 0 || nz > 15) && !sides[f > 1 ? f - 2 : f]) continue
        const lower = tops[(nz + 1) * 18 + nx + 1]
        for (let y = top - 2; y >= lower; y--) {
          if (!full.has(blocks[index(x, y, z)])) {
            openings.push(ox + x + 0.5 + u * 0.5, oz + z + 0.5 + v * 0.5, lower, y + 1, u, v)
            break
          }
        }
      }
      X = x
      Z = z
      // An opening can expose any depth under an overhang. Skip solid
      // interiors using direct neighbours, independent of eye height and LOD.
      for (let y = 0; y < H; y++) {
        const i = index(x, y, z),
          n = blocks[i]
        if (!n) continue
        const b = id(n)
        if (
          b !== B.Water &&
          y + 1 < H &&
          blocks[i + 256] &&
          blocks[i + 256] !== B.Water &&
          (!y || (blocks[i - 256] && blocks[i - 256] !== B.Water)) &&
          full.has(id(get(x + 1, y, z))) &&
          full.has(id(get(x - 1, y, z))) &&
          full.has(id(get(x, y, z + 1))) &&
          full.has(id(get(x, y, z - 1)))
        )
          continue
        Y = y
        const chance = hash(x + ox, z + oz, 498 + y)
        variation = 0.93 + chance * 0.12
        const side = Math.min(
          tops[z * 18 + x + 1],
          tops[(z + 2) * 18 + x + 1],
          tops[(z + 1) * 18 + x],
          tops[(z + 1) * 18 + x + 2],
        )
        sky = Math.max(0.08, Math.min(y >= top - 1 ? 1 : 0.8, 1 - (Math.min(top - 1, side) - y) * 0.2))
        if (b === 5) {
          variation = 1
          box(b, 0x33b5c3)
        } else box(b, colors[b])
      }
    }
  const grass = new Float32Array(tufts)
  const land = opaque.pack(),
    liquid = { ...water.pack(), currents: new Float32Array(currents) }
  ;(self as any).postMessage(
    { k, rev, land, liquid, tops, grass, openings, ranges: [opaque.ranges, water.ranges] },
    [grass, ...Object.values(land), ...Object.values(liquid)].map((a) => a.buffer),
  )
}
