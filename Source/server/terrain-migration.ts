import { randomUUID } from 'node:crypto'
import { deflateRawSync, inflateRawSync } from 'node:zlib'
import type { DatabaseSync } from 'node:sqlite'
import { B, id, items, type Stack } from '../shared/items.js'
import { H } from '../shared/world.js'

// Schema 4 runs once in the same transaction as the version change, including on restore.
export function keepTerrain(db: DatabaseSync) {
  function block(raw: number) {
    const n = id(raw)
    if (n === 59) return B.Rock
    return items[n] ? n : B.Air
  }
  function keep(s: Stack | null) {
    return s && items[s.id]?.place ? { id: s.id, n: s.n } : null
  }
  const edit = db.prepare('UPDATE edits SET n=? WHERE chunk=? AND idx=?')
  for (const row of db.prepare('SELECT chunk,idx,n FROM edits').iterate()) {
    const n = block(Number(row.n))
    if (n !== row.n) edit.run(n, row.chunk, row.idx)
  }
  const pack = db.prepare('UPDATE packed SET payload=? WHERE chunk=?')
  for (const row of db.prepare('SELECT chunk,payload FROM packed').iterate()) {
    const data = inflateRawSync(row.payload as Uint8Array, { maxOutputLength: H * 512 })
    if (data.length !== H * 512) throw Error('Beschädigter Abschnitt.')
    for (let i = 0; i < data.length; i += 2) {
      const n = data.readUInt16LE(i)
      if (n !== 65535) data.writeUInt16LE(block(n), i)
    }
    pack.run(deflateRawSync(data), row.chunk)
  }
  const save = db.prepare('UPDATE players SET state=? WHERE id=?')
  for (const row of db.prepare('SELECT id,state FROM players').all()) {
    const state = JSON.parse(String(row.state))
    state.inv = state.inv.map(keep)
    delete state.food
    delete state.full
    save.run(JSON.stringify(state), row.id)
  }
  for (const row of db.prepare('SELECT uid,data FROM drops').all()) {
    if (!keep(JSON.parse(String(row.data)).s)) db.prepare('DELETE FROM drops WHERE uid=?').run(row.uid)
  }
  const add = db.prepare('INSERT INTO drops VALUES(?,?)')
  for (const row of db.prepare('SELECT loc,data FROM chests').all()) {
    const [x, y, z] = String(row.loc).split(',').map(Number)
    const { inv } = JSON.parse(String(row.data))
    for (const stack of inv) {
      const s = keep(stack)
      if (!s) continue
      const uid = randomUUID()
      add.run(uid, JSON.stringify({ uid, x: x + 0.5, y: y + 0.5, z: z + 0.5, s, until: Date.now() + 600000 }))
    }
  }
  db.exec('DROP TABLE chests; DROP TABLE harvest')
}
