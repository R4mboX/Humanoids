import { touches, inReach } from './shapes.js'
import { solid, wet } from './items.js'
import { H, type Pos, type Read } from './world.js'
export type Body = Pos & {
  yaw: number
  pitch: number
  vy: number
  starving?: boolean
  ground: boolean
  shore?: number
  landed?: boolean
}
export type Input = {
  x: number
  z: number
  yaw: number
  pitch: number
  jump: boolean
  run: boolean
  slow: boolean
}
export const still: Input = { x: 0, z: 0, pitch: 0, yaw: 0, jump: false, run: false, slow: false }
export function body(p: Pos): Body {
  return { ...p, yaw: 0, pitch: 0, vy: 0, ground: false }
}
export const eye = (p: Body) => ({ x: p.x, y: p.y + 1.6, z: p.z })
export const look = (p: Body) => ({
  x: -Math.sin(p.yaw) * Math.cos(p.pitch),
  y: Math.sin(p.pitch),
  z: -Math.cos(p.yaw) * Math.cos(p.pitch),
})
export const tick = 0.05
function footing(p: Pos, get: Read, feet: number, head: number) {
  let top = get.collision?.(p, feet, head) ?? -Infinity
  const r = 0.295
  for (let x = Math.floor(p.x - r); x <= Math.floor(p.x + r); x++) {
    for (let z = Math.floor(p.z - r); z <= Math.floor(p.z + r); z++) {
      for (let y = Math.floor(feet + 0.0001); y < head - 0.0001; y++) {
        const h = solid(get(x, y, z)) ? 1 : 0
        if (h && y + h > feet + 0.0001) top = Math.max(top, y + h)
      }
    }
  }
  return top
}
export function free(p: Pos, get: Read) {
  return footing(p, get, p.y, p.y + 1.8) === -Infinity
}
// A partial render step and a whole physics step must stop at the same
// surface, including round trunks. Avoid a full search once in contact.
function contact(p: Body, get: Read, axis: 'x' | 'z', from: number) {
  const delta = p[axis] - from
  if (!delta) return
  const unit = Math.sign(delta) * 0.00001
  let safe = 0,
    blocked = Math.ceil(delta / unit)
  // Search in fixed increments so the result does not depend on frame time.
  while (blocked - safe > 1) {
    const probe = safe ? Math.floor((safe + blocked) / 2) : 1
    p[axis] = from + probe * unit
    if (free(p, get)) safe = probe
    else blocked = probe
  }
  p[axis] = from + safe * unit
}
// Only lift against an actual bank at the surface. Keep the waterline during
// the last part of the climb, when even the feet have left the water.
function bank(p: Body, get: Read, axis: 'x' | 'z', old: number, line: number) {
  const top = footing(p, get, p.y, line + 1)
  if (top < line || top > line + 1 || footing(p, get, top, top + 1.8) !== -Infinity) return
  const approach = { ...p, [axis]: old }
  if (footing(approach, get, p.y, top + 1.8) !== -Infinity) return
  // There must be a landing beyond the edge, with room for the whole body.
  const landing = { ...approach, [axis]: old + Math.sign(p[axis] - old) * 0.62, y: top }
  if (!free(landing, get) || footing(landing, get, top - 0.12, top + 0.001) !== top) return
  return top
}
export function move(p: Body, i: Input, get: Read, dt = tick) {
  p.yaw = i.yaw
  p.pitch = i.pitch
  // After a teleport, the solid streaming boundary may temporarily surround
  // the player. Wait for the floor instead of resolving upwards through it.
  if (get.loaded && !get.loaded(p.x, p.z)) return 0
  const px = Math.floor(p.x),
    py = Math.floor(p.y),
    pz = Math.floor(p.z)
  const dive = wet(get(px, py + 1, pz))
  if (!i.jump || dive) delete p.landed
  const line = i.jump ? (p.shore ?? (!dive && wet(get(px, py, pz)) ? py + 1 : undefined)) : undefined
  delete p.shore
  if (i.jump && !p.landed && (p.ground || dive)) p.vy = dive || line !== undefined ? 4.7 : 8.2
  p.vy = Math.max(dive ? -2.4 : -29, p.vy - dt * (dive ? 6 : 23))
  const c = Math.cos(i.yaw),
    s = Math.sin(i.yaw),
    x = i.x,
    z = i.z,
    speed =
      ((p.starving ? 0.5 : 1) * ((dive ? 3.5 : i.slow ? 1.8 : i.run ? 6.6 : 4.65) * dt)) /
      Math.max(1, Math.hypot(x, z))
  for (const a of ['x', 'z'] as const) {
    const old = p[a]
    p[a] += speed * (a === 'x' ? x * c - z * s : -z * c - x * s)
    const step = footing(p, get, p.y, p.y + 1.8)
    if (step !== -Infinity) {
      const top =
        line !== undefined && p[a] !== old && p.y >= line - 1 && p.y < line + 1
          ? bank(p, get, a, old, line)
          : undefined
      if (top !== undefined) {
        if (top - p.y <= dt * 5.8 + 0.001) {
          p.y = top
          p.vy = 0
          p.landed = true
          delete p.shore
        } else {
          p[a] = old
          p.shore = line
          p.vy = 5.8
        }
      } else if ((p.ground || dive) && step <= p.y + 0.6 && footing(p, get, step, step + 1.8) === -Infinity)
        p.y = step
      else contact(p, get, a, old)
    } else if (i.slow && p.ground && !dive && footing(p, get, p.y - 0.65, p.y + 0.1) === -Infinity) p[a] = old
  }
  const old = p.y
  p.ground = false
  const landing = p.vy
  const steps = Math.ceil(Math.abs(p.vy * dt) / 0.35) || 1
  for (let k = 0; k < steps; k++) {
    const y = p.y + (p.vy * dt) / steps
    const top = footing(p, get, y, y + 1.8)
    if (top !== -Infinity) {
      if (p.vy < 0) {
        p.y = top
        p.ground = true
      }
      p.vy = 0
      break
    }
    p.y = y
  }
  if (!Number.isFinite(p.y) || p.y > H + 5) p.y = old
  return p.ground && !dive ? -landing : 0
}
export type Hit = Pos & { part?: number; n: number; prev: Pos; d: number }
export const reach = 5.8
export function ray(p: Body, get: Read, limit = reach): Hit | null {
  return trace(eye(p), look(p), get, limit)
}
export function trace(o: Pos, v: Pos, get: Read, limit: number): Hit | null {
  let prev = { x: Math.floor(o.x), y: Math.floor(o.y), z: Math.floor(o.z) }
  // Exact voxel boundary crossings keep placement stable at edges.
  let t = 0
  for (let j = 0; j < 3 * limit + 3 && t < limit; j++) {
    const x = Math.floor(o.x + t * v.x),
      y = Math.floor(o.y + t * v.y),
      z = Math.floor(o.z + t * v.z)
    const n = get(x, y, z)
    if (n && !wet(n)) {
      return { x, y, z, n, d: t, prev }
    }
    prev = { x, y, z }
    const dt = (a: number, b: number, q: number) => (b === 0 ? Infinity : (q + Number(b > 0) - a) / b)
    t = Math.min(dt(o.x, v.x, x), dt(o.y, v.y, y), dt(o.z, v.z, z)) + 0.00001
  }
  return null
}
// Drops bob slightly while rotating. Aim at their resting position with a small tolerance.
export function visibleDrop(p: Body, get: Read, drop: Pos) {
  const o = eye(p)
  const x = drop.x - o.x,
    y = drop.y - o.y,
    z = drop.z - o.z
  const d = Math.hypot(x, y, z)
  return d <= reach && (!d || !trace(o, { x: x / d, y: y / d, z: z / d }, get, d))
}
export function aimedDrop(
  p: Body,
  get: Read,
  drops: Iterable<Pos & { uid: string; readyAt?: number }>,
  hit: Hit | null,
  now: number,
) {
  const o = eye(p),
    v = look(p)
  let best = hit?.d ?? reach,
    target: string | undefined
  for (const drop of drops) {
    if (drop.readyAt === undefined || drop.readyAt > now) continue
    const x = drop.x - o.x,
      y = drop.y - o.y,
      z = drop.z - o.z
    const d = x * v.x + y * v.y + z * v.z
    if (d <= 0 || d >= best || x * x + y * y + z * z - d * d > 0.22 ** 2) continue
    if (!visibleDrop(p, get, drop)) continue
    best = d
    target = drop.uid
  }
  return target
}
export function validInput(i: any): i is Input {
  return (
    !!i &&
    [i.x, i.z, i.yaw, i.pitch].every(Number.isFinite) &&
    Math.abs(i.x) <= 1 &&
    Math.abs(i.z) <= 1 &&
    Math.abs(i.pitch) <= 1.58 &&
    Math.abs(i.yaw) < 1e6 &&
    [i.run, i.slow, i.jump].every((x) => typeof x === 'boolean')
  )
}
export const PROTOCOL = 6

export function placement(hit: Hit, item: number) {
  return [{ ...hit.prev, n: item }]
}
export function buildError(p: Body, get: Read, blocks: ReturnType<typeof placement>, others: Pos[]) {
  for (const q of blocks) {
    if (q.y <= 0 || q.y >= H - 1 || !inReach(eye(p), q, reach)) return 'Außer Reichweite.'
    const b = get(q.x, q.y, q.z)
    if (b && !wet(b)) return 'Der Platz ist belegt.'
    if (touches(p, q) || others.some((o) => touches(o, q))) return 'Hier steht jemand.'
  }
  return ''
}
