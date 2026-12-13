import type { DatabaseSync } from 'node:sqlite'
import { EXPLORE, TILE, WINDOW, type Tile, type Marker } from '../shared/atlas.js'
import type { Pos } from '../shared/world.js'

type Area = { x: number; z: number; w: number; h: number }
type Discovery = { x: number; z: number; mask: Buffer; dirty: boolean; changed: boolean }
export class Atlas {
  private tiles = new Map<string, Discovery>()
  private last = ''
  private view?: Area
  private pending = false
  private previous = ''
  private visible = new Set<string>()
  private read
  private write
  constructor(
    db: DatabaseSync,
    private player: string,
  ) {
    this.read = db.prepare('SELECT mask FROM exploration WHERE player=? AND x=? AND z=?')
    this.write = db.prepare('INSERT OR REPLACE INTO exploration VALUES (?,?,?,?)')
  }
  private tile(x: number, z: number, create = false) {
    const k = x + ',' + z
    let t = this.tiles.get(k)
    if (!t) {
      const row = this.read.get(this.player, x, z)
      if (!row && !create) return
      const mask = row ? Buffer.from(row.mask as Uint8Array) : Buffer.alloc((TILE * TILE) / 8)
      t = { x, z, mask, dirty: false, changed: false }
      this.tiles.set(k, t)
    }
    return t
  }
  // No interpolation across teleports, and no dependence on client view distance.
  visit(p: Pos) {
    const x = Math.floor(p.x),
      z = Math.floor(p.z),
      k = x + ',' + z
    if (k === this.last) return
    this.last = k
    for (let dz = -EXPLORE; dz <= EXPLORE; dz++) {
      const span = Math.floor(Math.sqrt(EXPLORE ** 2 - dz ** 2))
      const tz = Math.floor((z + dz) / TILE)
      for (let tx = Math.floor((x - span) / TILE); tx * TILE <= x + span; tx++) {
        const t = this.tile(tx, tz, true)!
        const start = (z + dz - tz * TILE) * TILE
        const end = start + Math.min(TILE - 1, x + span - tx * TILE)
        for (let i = start + Math.max(0, x - span - tx * TILE); i <= end; i++) {
          const bit = 1 << (i & 7)
          if (t.mask[i >> 3] & bit) continue
          t.mask[i >> 3] |= bit
          t.dirty = t.changed = true
        }
      }
    }
  }
  snapshot(rows: [string, number, number, Uint8Array][]) {
    const written = new Map<string, Buffer>()
    for (const [k, t] of this.tiles) {
      if (!t.dirty) continue
      const copy = Buffer.from(t.mask)
      rows.push([this.player, t.x, t.z, copy])
      written.set(k, copy)
    }
    return () => {
      for (const [k, t] of this.tiles) {
        const copy = written.get(k)
        if (copy && t.mask.equals(copy)) t.dirty = false
        if (!t.dirty && !this.visible.has(k)) this.tiles.delete(k)
      }
    }
  }
  save() {
    for (const [k, t] of this.tiles) {
      if (t.dirty) this.write.run(this.player, t.x, t.z, t.mask)
      t.dirty = false
      if (!this.visible.has(k)) this.tiles.delete(k)
    }
  }
  request(v: Area | null) {
    if (!v) {
      this.view = undefined
      this.previous = ''
      this.visible.clear()
      return
    }
    const { x, z, w, h } = v
    if (
      ![x, z, w, h].every(Number.isSafeInteger) ||
      Math.abs(x) > 1e8 ||
      Math.abs(z) > 1e8 ||
      w < 1 ||
      h < 1 ||
      w > WINDOW ||
      h > WINDOW
    )
      return
    this.view = { x, z, w, h }
    this.pending = true
  }
  get open() {
    return !!this.view
  }
  update(markers: Marker[]) {
    const v = this.view
    if (!v) return
    const tiles: Tile[] = []
    if (this.pending) {
      const visible = new Set<string>()
      for (let x = v.x; x < v.x + v.w; x++)
        for (let z = v.z; z < v.z + v.h; z++) {
          const k = x + ',' + z
          visible.add(k)
          if (!this.visible.has(k)) {
            const t = this.tile(x, z)
            if (t) t.changed = true
          }
        }
      this.visible = visible
      this.pending = false
    }
    for (const [k, t] of this.tiles) {
      if (!this.visible.has(k)) {
        if (!t.dirty) this.tiles.delete(k)
      } else if (t.changed) {
        tiles.push([t.x, t.z, t.mask.toString('base64')])
        t.changed = false
      }
    }
    const key = JSON.stringify(markers),
      changed = key !== this.previous
    this.previous = key
    if (tiles.length || changed) return { t: 'atlas', tiles, markers: changed ? markers : undefined }
  }
}
