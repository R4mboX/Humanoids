import { keepTerrain, protectCaves } from './terrain-migration.js'
import { DatabaseSync, backup } from 'node:sqlite'
import {
  mkdirSync,
  existsSync,
  readFileSync,
  statfsSync,
  statSync,
  readdirSync,
  writeFileSync,
  rmSync,
  renameSync,
  unlinkSync,
  createReadStream,
} from 'node:fs'
import { randomUUID, createHash } from 'node:crypto'
import { join, resolve } from 'node:path'
import { spawn, H, GEN, type World, type Config } from '../shared/world.js'
export const dir = resolve(process.env.DATA_DIR || '../Data')
export const codePath = resolve(process.env.PASS_FILE || '../Safe/humanoids-legacy-access.argon2')
export const socket = join(dir, 'control.sock')
const backupDir = join(dir, 'backups')
const worlds = join(dir, 'worlds')
process.umask(0o077)
for (const path of [dir, worlds, backupDir]) mkdirSync(path, { recursive: true })
export const accountFile = join(dir, 'server.sqlite')
const accountSchema = [
  'CREATE TABLE meta(k TEXT PRIMARY KEY,v TEXT NOT NULL)',
  'CREATE TABLE users(id TEXT PRIMARY KEY,name TEXT UNIQUE COLLATE NOCASE,hash TEXT NOT NULL,created INTEGER NOT NULL)',
  'CREATE TABLE sessions(token TEXT PRIMARY KEY,player TEXT NOT NULL,expires INTEGER NOT NULL)',
  'CREATE TABLE permits(token TEXT PRIMARY KEY,ip TEXT NOT NULL,ver TEXT NOT NULL,expires INTEGER NOT NULL)',
  'CREATE TABLE attempts(ip TEXT PRIMARY KEY,fails INTEGER NOT NULL,until INTEGER NOT NULL,updated INTEGER NOT NULL)',
  'CREATE TABLE bans(player TEXT PRIMARY KEY,until INTEGER NOT NULL,reason TEXT)',
  'CREATE TABLE resets(token TEXT PRIMARY KEY,player TEXT UNIQUE,expires INTEGER)',
  'CREATE TABLE audit(ts INTEGER,src TEXT,action TEXT,target TEXT,result TEXT)',
]
const worldSchema = [
  'CREATE TABLE info(data TEXT NOT NULL)',
  'CREATE TABLE players(id TEXT PRIMARY KEY,state TEXT NOT NULL)',
  'CREATE TABLE edits(chunk TEXT,idx INTEGER,n INTEGER,PRIMARY KEY(chunk,idx)) WITHOUT ROWID',
  'CREATE TABLE revisions(chunk TEXT PRIMARY KEY,version INTEGER)',
  'CREATE TABLE chests(loc TEXT PRIMARY KEY,uid TEXT UNIQUE,data TEXT NOT NULL)',
  'CREATE TABLE drops(uid TEXT PRIMARY KEY,data TEXT NOT NULL)',
  'CREATE TABLE harvest(loc TEXT PRIMARY KEY,block INTEGER,ready INTEGER)',
  'CREATE TABLE flood(loc TEXT PRIMARY KEY,depth INTEGER)',
  'CREATE TABLE commands(player TEXT,uid TEXT,created INTEGER,PRIMARY KEY(player,uid)) WITHOUT ROWID',
]
export function transaction<T>(db: DatabaseSync, fn: () => T) {
  db.exec('BEGIN IMMEDIATE')
  try {
    const x = fn()
    db.exec('COMMIT')
    return x
  } catch (e) {
    if (db.isTransaction) db.exec('ROLLBACK')
    throw e
  }
}
const worldUpgrades = [
  worldSchema,
  [
    'CREATE TABLE flowqueue(loc TEXT PRIMARY KEY)',
    'CREATE TABLE packed(chunk TEXT PRIMARY KEY, payload BLOB NOT NULL)',
  ],
  [
    'ALTER TABLE harvest ADD COLUMN harvested INTEGER',
    'CREATE INDEX ripening ON harvest(ready) WHERE ready IS NOT NULL',
  ],
  keepTerrain,
  [
    'CREATE TABLE exploration(player TEXT, x INTEGER, z INTEGER, mask BLOB NOT NULL, PRIMARY KEY(player,x,z)) WITHOUT ROWID',
  ],
  ['CREATE TABLE IF NOT EXISTS forest(chunk TEXT PRIMARY KEY,data TEXT NOT NULL)'],
  protectCaves,
]
function connect(file: string, schema: string[], fresh = false) {
  const exists = existsSync(file)
  if (!exists && !fresh) throw Error('Spielstand fehlt.')
  const db = new DatabaseSync(file, { timeout: 3500 })
  try {
    const version = Number(db.prepare('PRAGMA user_version').get()!.user_version)
    const upgrades =
      schema === accountSchema
        ? [
            accountSchema,
            ['CREATE TABLE profiles(player TEXT PRIMARY KEY, data TEXT NOT NULL)'],
            [`UPDATE profiles SET data=json_set(data,'$.flashes',json('true'))`],
          ]
        : worldUpgrades
    const v = upgrades.length
    if (exists && (version < 1 || version > v)) {
      throw Error('Unbekannte Datenbankversion. Vor Migration sichern.')
    }
    db.exec(
      'PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA foreign_keys=ON; PRAGMA trusted_schema=OFF',
    )
    if (exists && version !== v) {
      if (freeSpace() < size(file) * 2 + 268435456) throw Error('Zu wenig Speicher vor Migration.')
      const snap = join(backupDir, 'pre-v' + v + '-' + Date.now() + '-' + randomUUID() + '.sqlite')
      db.prepare('VACUUM INTO ?').run(snap)
      const copy = new DatabaseSync(snap, { readOnly: true })
      try {
        check(copy)
      } finally {
        copy.close()
      }
    }
    if (version !== v)
      transaction(db, () => {
        const current = Number(db.prepare('PRAGMA user_version').get()!.user_version)
        if (current !== version && current !== v)
          throw Error('Datenbankversion wurde zwischenzeitlich geändert.')
        for (const upgrade of upgrades.slice(current)) {
          if (typeof upgrade === 'function') upgrade(db)
          else db.exec(upgrade.join(';'))
        }
        db.exec('PRAGMA user_version=' + v)
      })

    return db
  } catch (error) {
    db.close()
    throw error
  }
}
export const accounts = connect(accountFile, accountSchema, true)
export function setting(k: string, fallback = '') {
  return String(accounts.prepare('SELECT v FROM meta WHERE k=?').get(k)?.v ?? fallback)
}
export function set(k: string, v: string) {
  accounts.prepare('INSERT OR REPLACE INTO meta VALUES (?,?)').run(k, v)
}
export function worldFile(id: string) {
  if (!/^[a-f0-9-]{36}$/.test(id)) throw Error('Keine aktive Welt.')
  return join(worlds, id, 'world.sqlite')
}
export function readWorld(db: DatabaseSync): World {
  const w = JSON.parse(String(db.prepare('SELECT data FROM info').get()?.data))
  if ((w.gen !== 2 && w.gen !== 3 && w.gen !== GEN) || !w.spawn || !Number.isInteger(w.seed))
    throw Error('Unbekannte Generatorversion.')
  config(w)
  const { x, y, z } = w.spawn
  if (
    ![x, y, z].every(Number.isFinite) ||
    y <= 0 ||
    y >= H - 1 ||
    Math.abs(x) > 100001 ||
    Math.abs(z) > 100001 ||
    !Number.isSafeInteger(w.anchor) ||
    w.anchor < 0
  )
    throw Error('Ungültiger Einstieg oder Zeitanker.')
  return w
}
export function load(id = setting('world')) {
  const db = connect(worldFile(id), worldSchema)
  try {
    const w = readWorld(db)
    if (w.id !== id) throw Error('Welt-ID stimmt nicht überein.')
    return { db, w }
  } catch (error) {
    db.close()
    throw error
  }
}
export function config(v: any): Config {
  const { seed, scale = 1, sea = 29 } = v
  if (
    !Number.isInteger(seed) ||
    Math.abs(seed) > 2147483647 ||
    !Number.isFinite(scale) ||
    scale < 0.7 ||
    scale > 2 ||
    !Number.isInteger(sea) ||
    sea < 21 ||
    sea > 36
  )
    throw Error('Ungültige Weltparameter.')
  return { seed, scale, sea }
}
export function newWorld(v: any, activate = true) {
  const c = config(v),
    name = String(v.name || '').trim()
  if (!name || name.length > 48) throw Error('Weltname fehlt oder ist zu lang.')
  if (
    v.exact &&
    (!Number.isInteger(v.x) || !Number.isInteger(v.z) || Math.abs(v.x) > 100000 || Math.abs(v.z) > 100000)
  )
    throw Error('Ungültiger Startort.')
  const point = v.exact ? spawn(c, v.x, v.z, true) : spawn(c)
  const w: World = { ...c, id: randomUUID(), name, created: Date.now(), spawn: point, anchor: 0, gen: GEN }
  const folder = join(worlds, w.id)
  mkdirSync(folder)
  const db = connect(worldFile(w.id), worldSchema, true)
  try {
    db.prepare('INSERT INTO info VALUES (?)').run(JSON.stringify(w))
    check(db)
    readWorld(db)
  } finally {
    db.close()
  }
  if (activate) set('world', w.id)
  return w
}
function check(db: DatabaseSync) {
  if (db.prepare('PRAGMA quick_check').get()?.quick_check !== 'ok') throw Error('Datenbank beschädigt.')
}
export function freeSpace() {
  const st = statfsSync(dir)
  return st.bavail * st.bsize
}
export function size(file: string) {
  return [file, file + '-wal'].reduce((sum, f) => sum + (existsSync(f) ? statSync(f).size : 0), 0)
}
export function deleteWorld(id: string) {
  if (id !== setting('world')) throw Error('Die aktive Welt hat sich geändert.')
  worldFile(id) // Validate the active ID before any filesystem changes.
  const retired = join(worlds, 'deleted-' + id)
  renameSync(join(worlds, id), retired)
  try {
    set('world', '')
  } catch (e) {
    renameSync(retired, join(worlds, id))
    throw e
  }
  rmSync(retired, { recursive: true })
}
async function checksum(path: string) {
  const hash = createHash('sha256')
  for await (const c of createReadStream(path)) hash.update(c)
  return hash.digest('hex')
}
export function backups() {
  return readdirSync(backupDir)
    .filter((f) => f.endsWith('.json'))
    .sort()
    .reverse()
    .map((f) => JSON.parse(readFileSync(join(backupDir, f), 'utf8')))
}
export async function saveBackup(kind: 'world' | 'server', auto = false) {
  const id = setting('world'),
    file = kind === 'world' ? worldFile(id) : accountFile
  if (freeSpace() < size(file) * 2 + 268435456) throw Error('Zu wenig Speicher für Sicherung.')
  const name = Date.now() + '-' + kind + '-' + randomUUID(),
    path = join(backupDir, name + '.sqlite')
  const db = new DatabaseSync(file, { readOnly: true, timeout: 3000 })
  try {
    const w = kind === 'world' ? readWorld(db) : undefined
    await backup(db, path)
    const copy = new DatabaseSync(path)
    try {
      // A standalone snapshot must not depend on a WAL or shared memory file.
      copy.exec('PRAGMA journal_mode=DELETE')
      check(copy)
    } finally {
      copy.close()
    }
    const info = {
      name,
      kind,
      auto,
      world: w?.name,
      worldId: w?.id,
      format: 1,
      size: size(path),
      ts: Date.now(),
      sha: await checksum(path),
    }
    writeFileSync(path + '.tmp', JSON.stringify(info))
    renameSync(path + '.tmp', join(backupDir, name + '.json'))
    if (auto)
      for (const old of backups()
        .filter((x) => x.kind === kind && x.auto)
        .slice(14)) {
        unlinkSync(join(backupDir, old.name + '.json'))
        unlinkSync(join(backupDir, old.name + '.sqlite'))
        for (const suffix of ['-wal', '-shm'])
          rmSync(join(backupDir, old.name + '.sqlite' + suffix), { force: true })
      }
    return info
  } finally {
    db.close()
  }
}
export async function restore(name: string) {
  const b = backups().find((b) => b.name === name && b.kind === 'world')
  if (!b) throw Error('Sicherung fehlt.')
  const path = join(backupDir, b.name + '.sqlite')
  if (b.format !== 1 || (await checksum(path)) !== b.sha || freeSpace() < b.size * 2 + 268435456)
    throw Error('Prüfsumme, Format oder freier Speicher ungültig.')
  const id = randomUUID()
  mkdirSync(join(worlds, id))
  const src = new DatabaseSync(path, { readOnly: true })
  try {
    await backup(src, worldFile(id))
  } finally {
    src.close()
  }
  const db = connect(worldFile(id), worldSchema)
  try {
    check(db)
    const w = readWorld(db)
    config(w)
    w.id = id
    db.prepare('UPDATE info SET data=?').run(JSON.stringify(w))
    readWorld(db)
  } finally {
    db.close()
  }
  set('world', id)
}
