import { newWorld, accounts, setting, saveBackup, codePath } from './data.js'
import { makeHash, digest } from './auth.js'
import { randomBytes } from 'node:crypto'
import { writeFileSync, renameSync } from 'node:fs'
const [, , cmd, arg] = process.argv
if (cmd === 'init') {
  if (setting('world')) throw Error('Es existiert bereits eine aktive Welt.')
  console.log(newWorld({ name: 'Lichttal', seed: Number(arg || 413) }))
} else if (cmd === 'reset') {
  const u = accounts.prepare('SELECT id FROM users WHERE name=?').get(arg)
  if (!u) throw Error('Unbekannter Spieler.')
  const code = randomBytes(18).toString('hex')
  accounts.prepare('INSERT OR REPLACE INTO resets VALUES(?,?,?)').run(digest(code), u.id, Date.now() + 600000)
  console.log('Einmalcode für zehn Minuten:', code)
} else if (cmd === 'backup') {
  console.log(await saveBackup('server'))
  if (setting('world')) console.log(await saveBackup('world'))
} else if (cmd === 'access') {
  let pw = ''
  for await (const b of process.stdin) pw += b
  pw = pw.replace(/\r?\n$/, '')
  if (pw.length < 8 || pw.length > 256) throw Error('8–256 Zeichen erwartet.')
  const out = await makeHash(pw)
  writeFileSync(codePath + '.new', out + '\n', { mode: 0o600, flag: 'wx' })
  renameSync(codePath + '.new', codePath)
  accounts.exec('DELETE FROM permits')
} else throw Error('init [Seed] | reset NAME | backup | access < stdin')
