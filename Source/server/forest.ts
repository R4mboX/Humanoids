import { rubble } from '../shared/items.js'
import { crop, regrowMs, seedChance } from '../shared/berries.js'
import { give, type Bag } from '../shared/items.js'
import type { DatabaseSync } from 'node:sqlite'
import { column, hash, key, type World, type Read, type Pos } from '../shared/world.js'
import { Forest, stage, logId, seedId, woodId, logPoint, type Plant } from '../shared/forest.js'
import { solid, type Stack } from '../shared/items.js'
import type { Hit } from '../shared/move.js'
export class Grove extends Forest {
  private last = new Map<string, number>()
  private dirty = new Set<string>()
  constructor(
    private db: DatabaseSync,
    private world: World,
    private read: Read,
    private publish: (k: string, list: Plant[]) => void,
    private beforeStore?: () => void,
  ) {
    super()
    this.attach(read)
  }
  load(k: string) {
    const current = this.get(k)
    if (current) return current
    const row = this.db.prepare('SELECT data FROM forest WHERE chunk=?').get(k)
    const trees: Plant[] = row ? JSON.parse(String(row.data)) : this.natural(k)
    this.set(k, trees)
    return trees
  }
  private natural(k: string) {
    const [cx, cz] = k.split(',').map(Number),
      w = this.world,
      trees: Plant[] = []
    for (let i = 0; i < 9; i++) {
      const a = cx * 3 + (i % 3),
        b = cz * 3 + Math.floor(i / 3),
        r = (salt: number) => hash(a, b, w.seed + salt)
      const x = Math.floor(((a + 0.25 + 0.5 * r(930)) * 16) / 3),
        z = Math.floor(((b + 0.25 + 0.5 * r(931)) * 16) / 3)
      const { y, water, biome } = column(w, x, z)
      const range = Math.hypot(w.spawn.x - x - 0.5, w.spawn.z - z - 0.5)
      if (range < 5 || water > y || (biome > 5 && biome !== 10)) continue
      const chance = biome === 10 ? 0.41 : biome === 0 ? 0.002 : 0.026
      const tree = r(933) < chance
      if (!tree && r(934) > (biome === 0 ? 0.0015 : range < 38 ? 0.053 : biome === 10 ? 0.017 : 0.01))
        continue
      if (!solid(this.read(x, y, z)) || this.read(x, y + 1, z) || this.read(x, y + 2, z)) continue
      if (tree) {
        let clear = true
        for (let dy = 3; dy <= 13; dy++)
          if (this.read(x, y + dy, z)) {
            clear = false
            break
          }
        if (!clear) continue
      }
      const v = r(935)
      trees.push({
        x: x + 0.5,
        y: y + 1,
        z: z + 0.5,
        kind: tree ? 0 : v < 0.55 ? 1 : v < 0.7 ? 2 : 3,
        form: Math.floor(r(936) * 6),
        size: tree ? 0.8 + 0.33 * r(937) : 1,
        angle: r(938) * 6.283,
      })
    }
    // A saved area owns its complete plant list. Leave previously edited columns untouched.
    if (!this.db.prepare('SELECT 1 FROM packed WHERE chunk=?').get(k)) {
      const edited = new Set(
        this.db
          .prepare('SELECT idx FROM edits WHERE chunk=?')
          .all(k)
          .map((e) => Number(e.idx) & 255),
      )
      for (let i = 0; i < 5; i++) {
        const x = 16 * cx + 1 + Math.floor(hash(cx, cz, w.seed + 1670 + i) * 14)
        const z = 16 * cz + 1 + Math.floor(hash(cx, cz, w.seed + 1680 + i) * 14)
        const { y, water, biome } = column(w, x, z)
        if (
          biome !== 10 ||
          water > y ||
          edited.has((x & 15) + 16 * (z & 15)) ||
          this.read(x, y, z) !== 3 ||
          this.read(x, y + 1, z) ||
          this.read(x, y + 2, z)
        )
          continue
        if (trees.some((t) => Math.hypot(x + 0.5 - t.x, z + 0.5 - t.z) < 2)) continue
        const edge = [
          [5, 0],
          [-5, 0],
          [0, 5],
          [0, -5],
        ].some(([dx, dz]) => column(w, x + dx, z + dz).biome !== 10)
        if (hash(x, z, w.seed + 1689) > (edge ? 0.47 : 0.22)) continue
        trees.push({
          x: x + 0.5,
          y: y + 1,
          z: z + 0.5,
          kind: edge ? 4 : 5,
          form: 0,
          size: 1,
          angle: hash(x, z, w.seed + 1690) * 6.283,
        })
      }
      if (hash(cx, cz, w.seed + 1790) < 0.42) {
        const x = 16 * cx + 2 + Math.floor(hash(cx, cz, w.seed + 1791) * 12)
        const z = 16 * cz + 2 + Math.floor(hash(cx, cz, w.seed + 1792) * 12)
        const { y, water, top } = column(w, x, z)
        const clear = !trees.some((t) => Math.hypot(x + 0.5 - t.x, z + 0.5 - t.z) < 2)
        let untouched = true
        for (let i = -1; i <= 1; i++)
          for (let j = -1; j <= 1; j++) {
            if (edited.has(((x + i) & 15) + 16 * ((z + j) & 15))) untouched = false
          }
        if (
          clear &&
          untouched &&
          water <= y &&
          solid(top) &&
          this.read(x, y, z) === top &&
          !this.read(x, y + 1, z) &&
          !this.read(x, y + 2, z)
        )
          trees.push({
            x: x + 0.5,
            y: y + 1,
            z: z + 0.5,
            kind: 6,
            form: Math.floor(hash(x, z, w.seed + 1793) * 3),
            size: 1,
            angle: hash(x, z, w.seed + 1794) * 6.283,
          })
      }
    }
    return trees
  }
  snapshot() {
    return Array.from(this.dirty, (k): [string, string] => [k, JSON.stringify(this.get(k))])
  }
  committed(rows: [string, string][]) {
    for (const [k, data] of rows)
      if (this.dirty.has(k) && JSON.stringify(this.get(k)) === data) this.dirty.delete(k)
  }
  save() {
    for (const k of this.dirty) this.store(k)
  }
  private store(k: string) {
    this.beforeStore?.()
    this.db.prepare('INSERT OR REPLACE INTO forest VALUES (?,?)').run(k, JSON.stringify(this.get(k)))
    this.dirty.delete(k)
  }
  tick(now: number, loaded: Set<string>) {
    for (const [k, list] of this) {
      if (!loaded.has(k)) {
        this.last.delete(k)
        if (this.dirty.has(k)) this.store(k)
        this.delete(k)
        continue
      }
      const dt = Math.max(0, now - (this.last.get(k) ?? now))
      this.last.set(k, now)
      for (const t of list)
        if (t.age !== undefined && stage(t) < 2) {
          const was = stage(t)
          t.age = Math.min(3600000, t.age + dt)
          this.dirty.add(k)
          if (stage(t) !== was) this.publish(k, list)
        }
    }
  }
  private changed(t: Plant, remove = false) {
    const k = key(t.x, t.z),
      list = this.get(k)!
    if (remove) list.splice(list.indexOf(t), 1)
    this.store(k)
    this.publish(k, list)
    return true
  }
  collect(h: Hit, inv: Bag) {
    const t = this.findPlant(h)
    if (!t || t.kind !== 6 || h.part !== -5 || !give(inv, rubble)) return false
    return this.changed(t, true)
  }
  harvest(h: Hit, inv: Bag, now: number) {
    const t = this.findPlant(h)
    if (!t || h.part !== -4 || (t.ripeAt ?? 0) > now) return false
    const c = crop(t.kind)
    if (!c || !give(inv, c.fruit, c.yield)) return false
    t.ripeAt = now + regrowMs
    delete t.planted
    return this.changed(t)
  }
  plant(h: Hit, kind = 0) {
    if (h.n !== 3 || h.prev.y !== h.y + 1) return false
    const p = { x: h.x + 0.5, y: h.y + 1, z: h.z + 0.5 }
    const list = this.get(key(p.x, p.z))
    if (!list || (!kind && Math.hypot(p.x - this.world.spawn.x, p.z - this.world.spawn.z) < 3)) return false
    for (let i = 0; i < (kind ? 1 : 15); i++) if (this.read(h.x, p.y + i, h.z)) return false
    let ok = true
    this.around(p, (t) => {
      if (Math.hypot(p.x - t.x, p.z - t.z) < (kind ? 1 : 3)) ok = false
    })
    if (!ok || this.top(p, p.y, p.y + 2, 1) > -Infinity) return false
    if (kind) {
      const planted = Date.now()
      const t = {
        ...p,
        kind,
        form: 0,
        angle: Math.random() * 6.283,
        size: 1,
        planted,
        ripeAt: planted + regrowMs,
      }
      list.push(t)
      return this.changed(t)
    }
    const t = {
      ...p,
      kind: 0,
      form: Math.floor(Math.random() * 6),
      size: 0.8 + Math.random() * 0.33,
      angle: Math.random() * 6.283,
      age: 0,
    }
    list.push(t)
    return this.changed(t)
  }
  cut(h: Hit, p: Pos, drop: (at: Pos, s: Stack) => void, award: () => void) {
    const t = this.findPlant(h)
    if (!t || t.kind === 6) return false
    const c = crop(t.kind)
    if (c) {
      if (Math.random() < seedChance.shrub) drop({ x: t.x, y: t.y + 0.4, z: t.z }, { id: c.seed, n: 1 })
      return this.changed(t, true)
    }
    if (t.kind) {
      const n = [0, 1, 3, 2][t.kind] + Math.floor(Math.random() * (t.kind === 2 ? 3 : 2))
      drop({ x: t.x, y: t.y + 0.4, z: t.z }, { id: woodId, n })
      return this.changed(t, true)
    }
    if (!t.fallen) {
      if (stage(t) !== 2 || h.part !== -1) return false
      const dir = Math.atan2(t.z - p.z, t.x - p.x)
      let best = Infinity
      for (const offset of [0, 0.5, -0.5, 1, -1, 1.57, -1.57, 2.4, -2.4, Math.PI]) {
        let slope = -0.55,
          blocked = false
        const dx = Math.cos(dir + offset),
          dz = Math.sin(dir + offset)
        for (let r = 0.85; r <= 10.85 * t.size; r += 0.4) {
          const x = t.x + dx * r,
            z = t.z + dz * r
          let y = t.y + 5
          while (y > t.y - 8 && !solid(this.read(Math.floor(x), y - 1, Math.floor(z)))) y--
          slope = Math.max(slope, (y - t.y) / r)
          if (r > 1.3 && this.top({ x, y, z }, y, y + 4, 0.48) > -Infinity) blocked = true
        }
        const cost = Math.abs(offset) + Math.abs(slope) * 4 + (blocked ? 100 : 0)
        if (cost < best && Math.abs(slope) <= 0.8 && !blocked) {
          best = cost
          t.angle = dir + offset
          t.slope = slope
        }
      }
      if (best >= 100 || Math.abs(t.slope!) > 0.8) return false
      t.fallen = Date.now()
      t.stump = true
      if (Math.random() < seedChance.tree) drop({ x: t.x, y: t.y + 1, z: t.z }, { id: seedId, n: 1 })
    } else {
      if (Date.now() - t.fallen < 1550) return false
      if (h.part === -3 && t.stump) t.stump = false
      else if (h.part !== undefined && h.part >= 0 && h.part < 5 && !((t.cuts || 0) & (1 << h.part))) {
        t.cuts = (t.cuts || 0) | (1 << h.part)
        drop(logPoint(t, h.part), { id: logId, n: 1 })
        award()
      } else return false
    }
    return this.changed(t, !t.stump && t.cuts === 31)
  }
}
