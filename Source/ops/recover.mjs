// Verify both independent SQLite snapshots and materialize an isolated recovery copy.
import { DatabaseSync } from 'node:sqlite'
import { createHash } from 'node:crypto'
import { createReadStream, copyFileSync, mkdirSync, readFileSync, mkdtempSync } from 'node:fs'
import { resolve, dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
process.umask(0o077)
const [server, world] = process.argv.slice(2)
if (!server || !world) throw Error('Je ein Manifest für Server und Welt angeben.')
mkdirSync(join(root, 'Temp'), { recursive: true })
const folder = mkdtempSync(join(root, 'Temp/recovery-'))
async function copy(manifest, kind) {
  const b = JSON.parse(readFileSync(manifest, 'utf8'))
  if (b.format !== 1 || b.kind !== kind || !/^\d+-(server|world)-[a-f\d-]{36}$/.test(b.name))
    throw Error('Ungültiges Manifest für ' + kind)
  if (kind === 'world' && !/^[a-f\d-]{36}$/.test(b.worldId)) throw Error('Welt-ID fehlt.')
  const path = kind === 'world' ? join(folder, 'worlds', b.worldId) : folder
  mkdirSync(path, { recursive: true })
  const out = join(path, kind + '.sqlite')
  copyFileSync(join(dirname(manifest), b.name + '.sqlite'), out)
  const h = createHash('sha256')
  for await (const blob of createReadStream(out)) h.update(blob)
  if (h.digest('hex') !== b.sha) throw Error('Prüfsumme falsch für ' + kind)
  const db = new DatabaseSync(out)
  try {
    if (db.prepare('PRAGMA quick_check').get().quick_check !== 'ok') throw Error('Beschädigte Kopie')
    const v = db.prepare('PRAGMA user_version').get().user_version
    if (!(kind === 'world' ? [1, 2, 3, 4, 5, 6, 7] : [1, 2, 3]).includes(v))
      throw Error('Unbekannte Datenbankversion')
    if (kind === 'world') {
      const w = JSON.parse(db.prepare('SELECT data FROM info').get().data)
      if (w.id !== b.worldId || ![2, 3, 4].includes(w.gen))
        throw Error('Welt oder Generator passt nicht zur Sicherung.')
    } else {
      if (db.prepare("SELECT v FROM meta WHERE k='world'").get()?.v !== worldId)
        throw Error('Welt-ID in der Serversicherung weicht ab.')
      db.exec(
        "BEGIN IMMEDIATE; DELETE FROM sessions; DELETE FROM permits; DELETE FROM resets; UPDATE meta SET v='stop' WHERE k='requested'; COMMIT",
      )
    }
  } finally {
    db.close()
  }
  return b.worldId
}
const worldId = await copy(world, 'world')
await copy(server, 'server')
console.log(folder)
