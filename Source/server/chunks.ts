import { Stations } from '../shared/crafting.js'
import { benchId } from '../shared/items.js'
import { deflateRawSync, inflateRawSync } from 'node:zlib'
import { Worker } from 'node:worker_threads'
import type { DatabaseSync } from 'node:sqlite'
import { encode, generate, type Read, H, index, key, type World, type Pos } from '../shared/world.js'
import { B, solid, wet } from '../shared/items.js'
import { transaction } from './data.js'
export type Delta = { k: string; ver: number; idx: number; n: number }
type Chunk = { a: Uint16Array; ver: number; used: number; encoded?: number[] }
export const loc = ({ x, y, z }: Pos) => [x, y, z].join(',')
export function pos(k: string) {
  const [x, y, z] = k.split(',').map(Number)
  return { x, y, z }
}
const offsets = [
  [1, 0, 0],
  [-1, 0, 0],
  [0, 0, 1],
  [0, 0, -1],
  [0, -1, 0],
]
export class Chunks {
  cache = new Map<string, Chunk>()
  jobs = new Set<string>()
  pool: Worker[] = []
  workers: Worker[] = []
  closed = false
  workerMs = 0
  syncMs = 0
  problem?: Error
  updates: Delta[] = []
  water = new Set<string>()
  constructor(
    public db: DatabaseSync,
    public w: World,
  ) {
    for (let i = 0; i < 2; i++) {
      const worker = new Worker(new URL('./generate.js', import.meta.url), { workerData: w })
      this.workers.push(worker)
      worker.on('error', (e) => {
        this.problem = e instanceof Error ? e : Error('Weltgenerator gestoppt.')
      })
      this.pool.push(worker)
    }
    for (const row of db.prepare('SELECT loc FROM flowqueue').all()) this.water.add(String(row.loc))
  }
  fill(k: string, a: Uint16Array) {
    const packed = this.db.prepare('SELECT payload FROM packed WHERE chunk=?').get(k)?.payload
    if (packed instanceof Uint8Array) {
      const data = inflateRawSync(packed, { maxOutputLength: H * 512 })
      if (data.length !== H * 512) throw Error('Beschädigter Abschnitt.')
      for (let i = 0; i < a.length; i++) {
        const n = data.readUInt16LE(i * 2)
        if (n !== 65535) a[i] = n
      }
    }
    const edits = this.db.prepare('SELECT idx,n FROM edits WHERE chunk=?').all(k)
    for (const e of edits) a[Number(e.idx)] = Number(e.n)
    const ver = Number(this.db.prepare('SELECT version FROM revisions WHERE chunk=?').get(k)?.version || 0)
    const ch = { a, ver, used: Date.now() }
    this.cache.set(k, ch)
    return ch
  }
  compact() {
    const row = this.db.prepare('SELECT chunk FROM edits GROUP BY chunk HAVING count(*)>=1024 LIMIT 1').get()
    if (!row) return
    const k = String(row.chunk)
    transaction(this.db, () => {
      const payload = this.db.prepare('SELECT payload FROM packed WHERE chunk=?').get(k)?.payload
      const buf =
        payload instanceof Uint8Array
          ? inflateRawSync(payload, { maxOutputLength: H * 512 })
          : Buffer.alloc(H * 512, 255)
      for (const e of this.db.prepare('SELECT idx,n FROM edits WHERE chunk=?').all(k))
        buf.writeUInt16LE(Number(e.n), Number(e.idx) * 2)
      this.db.prepare('INSERT OR REPLACE INTO packed VALUES(?,?)').run(k, deflateRawSync(buf))
      this.db.prepare('DELETE FROM edits WHERE chunk=?').run(k)
    })
  }
  queue(l: string) {
    if (this.water.size >= 2048 || this.water.has(l)) return
    this.water.add(l)
    this.db.prepare('INSERT OR IGNORE INTO flowqueue VALUES (?)').run(l)
  }
  request(k: string) {
    const ch = this.cache.get(k)
    if (ch) {
      ch.used = Date.now()
      return ch
    }
    if (!this.pool.length || this.jobs.has(k)) return
    const job = this.pool.pop()!
    this.jobs.add(k)
    const started = performance.now()
    job.once('message', (a) => {
      this.workerMs = Math.max(this.workerMs, performance.now() - started)
      if (this.closed) return
      this.jobs.delete(k)
      this.pool.push(job)
      try {
        if (!this.cache.has(k)) this.fill(k, a)
      } catch {
        this.problem = Error('Weltabschnitt nicht lesbar.')
      }
    })
    job.postMessage(k.split(',').map(Number))
  }
  stations = new Stations()
  get: Read = (x, y, z) => {
    if(this.stations.at(x,y,z)) return benchId
    if (y >= H) return 0
    if (y < 0) return 18
    const k = key(x, z)
    let c = this.cache.get(k)
    if (!c) {
      const start = performance.now()
      c = this.fill(k, generate(this.w, x >> 4, z >> 4))
      this.syncMs = Math.max(this.syncMs, performance.now() - start)
    }
    c.used = Date.now()
    return c.a[index(x, y, z)]
  }
  packet(k: string, c: Chunk) {
    return { t: 'chunk', k, ver: c.ver, data: (c.encoded ??= encode(c.a)) }
  }
  write(p: Pos, n: number, depth = 0) {
    const { x, y, z } = p
    if (y < 1 || y >= H) throw Error('Block außerhalb der Welt')
    const k = key(x, z),
      idx = index(x, y, z)
    const old = this.get(x, y, z)
    const c = this.cache.get(k)!
    this.db.prepare('INSERT OR REPLACE INTO edits VALUES (?,?,?)').run(k, idx, n)
    this.db.prepare('INSERT OR REPLACE INTO revisions VALUES (?,?)').run(k, ++c.ver)
    this.db.prepare('DELETE FROM flood WHERE loc=?').run(loc(p))
    if (depth > 0) this.db.prepare('INSERT INTO flood VALUES (?,?)').run(loc(p), depth)
    c.a[idx] = n
    c.encoded = undefined
    this.updates.push({ k, idx, n, ver: c.ver })
    if (depth) return
    if (wet(old) || !n || solid(n)) {
      for (const [a, b, d] of [[0, 0, 0], ...offsets, [0, 1, 0]]) {
        const l = loc({ x: x + a, y: y + b, z: z + d })
        this.queue(l)
      }
    }
  }
  flow() {
    let budget = 24
    if (!this.water.size) return
    transaction(this.db, () => {
      for (const l of this.water) {
        if (!--budget) break
        this.water.delete(l)
        this.db.prepare('DELETE FROM flowqueue WHERE loc=?').run(l)
        const p = pos(l)
        if (p.y < 1 || p.y >= H) continue
        const here = this.get(p.x, p.y, p.z)
        const level = Number(this.db.prepare('SELECT depth FROM flood WHERE loc=?').get(l)?.depth || 0)
        if (here && !wet(here)) continue
        let best = 5
        for (const [dx, dy, dz] of offsets) {
          const x = p.x + dx,
            y = p.y - dy,
            z = p.z + dz
          if (!wet(this.get(x, y, z))) continue
          const d = Number(
            this.db.prepare('SELECT depth FROM flood WHERE loc=?').get(loc({ x, y, z }))?.depth || 0,
          )
          best = Math.min(best, d + 1)
        }
        if (!level && wet(here)) {
          continue
        }
        if ((level > 0 && best === level) || (!here && best > 4)) continue
        this.write(p, best > 4 ? 0 : B.Water, best > 4 ? 0 : best)
        for (const [a, b, d] of offsets) {
          const x = p.x + a,
            y = p.y + b,
            z = p.z + d
          this.queue(loc({ x, y, z }))
        }
      }
    })
  }
  expire(keep: Set<string>) {
    for (const [k, c] of this.cache)
      if (!keep.has(k) && (Date.now() - c.used > 20000 || this.cache.size > 1200)) this.cache.delete(k)
  }
  close() {
    this.closed = true
    for (const worker of this.workers) {
      worker.removeAllListeners('message')
      void worker.terminate()
    }
  }
}
