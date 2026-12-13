import { axe, pick, logId, woodId, type Forest } from './forest.js'
import { bag, benchId, shovel, sword, solid, give, type Bag } from './items.js'
import { buildError, eye, reach, type Body, type Hit } from './move.js'
import { inReach } from './shapes.js'
import type { Pos, Read } from './world.js'
export type Recipe = {
  code: number
  out: number
  n: number
  cost: [number, number][]
  hand: number
  level: number
  bench: number | null
}
const recipe = (out: number, wood: number, hand = 10, bench: number | null = 5, level = 0): Recipe => ({
  level,
  code: out,
  out,
  n: 1,
  cost: [[woodId, wood]],
  hand,
  bench,
})
export const recipes: Recipe[] = [
  { code: woodId, out: woodId, n: 4, cost: [[logId, 1]], hand: 0, bench: 5, level: 0 },
  recipe(benchId, 4, 20, 0),
  recipe(axe, 2),
  recipe(shovel, 2),
  recipe(pick, 3),
  recipe(sword, 2),
  // Only the station is defined for armor. Duration follows when level 10 is playable.
  ...[2, 4, 3, 2].map((cost, i) => recipe(88 + i, cost, 0, null, 10)),
]
export const research: { id: number; name: string }[] = []
export type Job = {
  uid: string
  owner: string
  out: number
  n?: number
  cost: Recipe['cost']
  ms: number
  end: number
}
export type Queue = { jobs: Job[]; output: Bag }
export type Bench = Pos & Queue & { turn: number; uid: string }
export const queue = (station = false): Queue => ({ jobs: [], output: bag(station ? 9 : 0) })
export function enough(inv: Bag, r: Recipe) {
  return r.cost.every(([id, n]) => inv.reduce((sum, s) => sum + (s?.id === id ? s.n : 0), 0) >= n)
}
export function enqueue(
  q: Queue,
  inv: Bag,
  code: number,
  owner: string,
  uid: string,
  now: number,
  level = 0,
) {
  const r = recipes.find((r) => r.code === code)
  if (!r || level < r.level || q.jobs.length >= 5 || !enough(inv, r)) return false
  const ms = (q.output.length ? (r.bench ?? 0) : r.hand) * 1000
  if (!ms) return false
  for (const [id, cost] of r.cost) {
    let left = cost
    for (const [i, s] of inv.entries())
      if (s?.id === id && left) {
        const n = Math.min(left, s.n)
        s.n -= n
        left -= n
        if (!s.n) inv[i] = null
      }
  }
  q.jobs.push({ uid, owner, out: r.out, n: r.n, cost: r.cost, ms, end: q.jobs.length ? 0 : now + ms })
  return true
}
export function cancelJob(
  q: Queue,
  inv: Bag,
  owner: string,
  uid: string,
  now: number,
  spill: (id: number, n: number) => void,
) {
  const i = q.jobs.findIndex((j) => j.uid === uid && j.owner === owner)
  if (i < 0 || (i === 0 && q.jobs[0].end <= now)) return false
  const [job] = q.jobs.splice(i, 1)
  for (const [id, n] of job.cost) {
    let left = n
    while (left && give(inv, id)) left--
    if (left) spill(id, left)
  }
  if (!i && q.jobs.length) q.jobs[0].end = now + q.jobs[0].ms
  return true
}
export function complete(q: Queue, inv: Bag, now: number) {
  let changed = false
  while (q.jobs.length && q.jobs[0].end <= now) {
    const job = q.jobs[0]
    if (!give(inv, job.out, job.n ?? 1)) break
    q.jobs.shift()
    if (q.jobs.length) q.jobs[0].end = job.end + q.jobs[0].ms
    changed = true
  }
  return changed
}

export function footprint({ x, y, z, turn }: Pos & { turn: number }) {
  const dx = [1, 0, -1, 0][turn],
    dz = [0, -1, 0, 1][turn]
  return [
    { x, y, z, n: benchId },
    { x: x + dx, y, z: z + dz, n: benchId },
  ]
}
export function planBench(p: Body, h: Hit, turn: number, get: Read, forest: Forest, others: Pos[]) {
  const base = { x: h.x, y: h.y + 1, z: h.z, turn }
  const cells = footprint(base)
  const valid =
    h.d < reach &&
    h.part === undefined &&
    h.prev.y === base.y &&
    !buildError(p, get, cells, others) &&
    cells.every((q) => {
      const ground = get(q.x, q.y - 1, q.z)
      const center = { x: q.x + 0.5, y: q.y, z: q.z + 0.5 }
      let clear = true
      forest.around(center, (t) => {
        if (
          t.kind &&
          Math.abs(center.x - t.x) < 1.4 &&
          Math.abs(center.z - t.z) < 1.4 &&
          Math.abs(center.y - t.y) < 1
        )
          clear = false
      })
      return (
        clear &&
        solid(ground) &&
        ground !== benchId &&
        !get(q.x, q.y, q.z) &&
        !get(q.x, q.y + 1, q.z) &&
        inReach(eye(p), q, reach) &&
        forest.top(center, q.y, q.y + 1.35, 0.61) === -Infinity
      )
    })
  return { base, valid }
}
export class Stations {
  all = new Map<string, Bench>()
  private cells = new Map<string, Bench>()
  at(x: number, y: number, z: number) {
    if (!this.cells.size) return
    const b = this.cells.get(x + ',' + z)
    return b?.y === y ? b : undefined
  }
  update(b: Bench, remove = false) {
    if (remove) this.all.delete(b.uid)
    else this.all.set(b.uid, b)
    for (const q of footprint(b)) {
      const key = q.x + ',' + q.z
      if (remove) this.cells.delete(key)
      else this.cells.set(key, b)
    }
  }
}
