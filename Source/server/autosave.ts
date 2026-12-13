import { DatabaseSync } from 'node:sqlite'
import { parentPort, workerData } from 'node:worker_threads'

export type Snapshot = {
  cancelled: Int32Array
  players: [string, string][]
  tiles: [string, number, number, Uint8Array][]
  forest: [string, string][]
  pruneBefore: number
}

// The game owns the WAL database. This connection only writes immutable
// periodic snapshots. User actions and shutdown still commit synchronously.
const db = new DatabaseSync(workerData, { timeout: 3500 })
db.exec('PRAGMA synchronous=FULL; PRAGMA trusted_schema=OFF')
const player = db.prepare('INSERT OR REPLACE INTO players VALUES (?,?)')
const tile = db.prepare('INSERT OR REPLACE INTO exploration VALUES (?,?,?,?)')
const tree = db.prepare('INSERT OR REPLACE INTO forest VALUES (?,?)')
const prune = db.prepare('DELETE FROM commands WHERE created<?')
parentPort!.on('message', (s: Snapshot) => {
  db.exec('BEGIN IMMEDIATE')
  // Check under the write lock. A foreground write either invalidated this
  // snapshot first, or will commit after us and take precedence.
  if (Atomics.load(s.cancelled, 0)) {
    db.exec('ROLLBACK')
    parentPort!.postMessage(false)
    return
  }
  try {
    for (const row of s.players) player.run(...row)
    for (const row of s.tiles) tile.run(...row)
    for (const row of s.forest) tree.run(...row)
    prune.run(s.pruneBefore)
    db.exec('COMMIT')
  } catch (e) {
    if (db.isTransaction) db.exec('ROLLBACK')
    throw e
  }
  parentPort!.postMessage(true)
})
