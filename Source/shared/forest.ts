import { rubble } from './items.js'
import { crop } from './berries.js'
import { key, type Pos, type Read } from './world.js'
import { eye, look, type Body, type Hit } from './move.js'

// A tree and its cut parts always belong to the chunk containing its root.
export type Plant = Pos & {
  ripeAt?: number
  planted?: number
  kind: number
  form: number
  size: number
  age?: number
  fallen?: number
  angle: number
  slope?: number
  cuts?: number
  stump?: boolean
}
export const stage = (t: Plant) =>
  t.kind ? 3 : t.age === undefined || t.age >= 3600000 ? 2 : t.age >= 1800000 ? 1 : 0
export const woodId = 80,
  logId = 81,
  seedId = 82
export const axe = 83,
  pick = 84
export function logPoint(t: Plant, i: number) {
  const r = (0.85 + (i + 0.5) * 2) * t.size
  return {
    x: t.x + Math.cos(t.angle) * r,
    y: t.y + 0.52 * t.size + (t.slope || 0) * r,
    z: t.z + Math.sin(t.angle) * r,
  }
}
type Visit = (x: number, y: number, z: number, r: number, h: number, part: number) => void
function parts(t: Plant, f: Visit) {
  const s = t.size
  if (t.kind === 6) {
    f(t.x, t.y, t.z, 0.17, [0.184, 0.123, 0.213][t.form], -5)
    return
  }
  if (crop(t.kind)) {
    f(t.x, t.y, t.z, t.kind === 4 ? 0.5 : 0.38, t.kind === 4 ? 1.06 : 0.45, -4)
    return
  }
  if (t.kind) {
    f(t.x, t.y, t.z, 0.87, t.kind === 2 ? 0.66 : 0.43, -2)
    return
  }
  if (!t.fallen) {
    const a = stage(t)
    f(t.x, t.y, t.z, [0.12, 0.2, 0.51][a] * s, [0.76, 3.8, 10.6][a] * s, -1)
  } else {
    if (t.stump) f(t.x, t.y, t.z, 0.57 * s, 0.56 * s, -3)
    for (let i = 0; i < 5; i++)
      if (!((t.cuts || 0) & (1 << i))) {
        const p = logPoint(t, i)
        for (const j of [-0.56, 0, 0.56])
          f(
            p.x + j * s * Math.cos(t.angle),
            p.y - 0.43 * s,
            p.z + j * s * Math.sin(t.angle),
            0.54 * s,
            0.86 * s,
            i,
          )
      }
  }
}
export class Forest extends Map<string, Plant[]> {
  around(p: Pos, fn: (t: Plant) => void, range = 1) {
    const x = Math.floor(p.x / 16),
      z = Math.floor(p.z / 16)
    for (let i = x - range; i <= x + range; i++)
      for (let j = z - range; j <= z + range; j++) {
        const list = this.get(i + ',' + j)
        if (list) for (const t of list) fn(t)
      }
  }
  attach(read: Read) {
    read.collision = (p, feet, head) => this.top(p, feet, head, 0.295)
  }
  top(p: Pos, feet: number, head: number, r: number) {
    let top = -Infinity
    this.around(p, (t) => {
      if (t.kind || (!t.fallen && (Math.abs(p.x - t.x) > r + 0.65 || Math.abs(p.z - t.z) > r + 0.65))) return
      parts(t, (x, y, z, w, h) => {
        if (y < head - 0.0001 && y + h > feet + 0.0001 && (p.x - x) ** 2 + (p.z - z) ** 2 < (w + r) ** 2)
          top = Math.max(top, y + h)
      })
    })
    return top
  }
  target(p: Body, block: Hit | null) {
    const o = eye(p),
      v = look(p)
    let best = block?.d ?? 5.8
    this.around(
      p,
      (t) => {
        if (!t.fallen && (Math.abs(o.x - t.x) > 7 || Math.abs(o.z - t.z) > 7)) return
        parts(t, (x, y, z, r, h, part) => {
          const a = v.x * v.x + v.z * v.z + 1e-12,
            b = (x - o.x) * v.x + (z - o.z) * v.z,
            c = (x - o.x) ** 2 + (z - o.z) ** 2 - r * r
          if (b * b < a * c) return
          const q = Math.sqrt(b * b - a * c),
            lo = (y - o.y) / (v.y || 1e-12),
            hi = (y + h - o.y) / (v.y || 1e-12)
          const d = Math.max(0, (b - q) / a, Math.min(lo, hi))
          if (d >= best || d > Math.min((b + q) / a, Math.max(lo, hi))) return
          best = d
          block = {
            x: t.x,
            y: t.y,
            z: t.z,
            n: t.kind === 6 ? rubble : (crop(t.kind)?.fruit ?? (t.kind ? woodId : logId)),
            d,
            prev: { x, y, z },
            part,
          }
        })
      },
      2,
    )
    return block
  }
  findPlant(h: Hit) {
    return this.get(key(h.x, h.z))?.find((t) => t.x === h.x && t.z === h.z && t.y === h.y)
  }
}
