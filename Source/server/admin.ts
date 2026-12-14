import { randomInt } from 'node:crypto'
import { createServer, request } from 'node:http'
import { execFile } from 'node:child_process'
import { promisify } from 'node:util'
import { setTimeout as delay } from 'node:timers/promises'
import { type AddressInfo, BlockList, isIPv4 } from 'node:net'
import { availableParallelism, loadavg } from 'node:os'
import { read, serve, json } from './http.js'
import {
  accounts as db,
  backups,
  config,
  deleteWorld,
  freeSpace,
  load,
  newWorld,
  restore,
  saveBackup,
  set,
  setting,
  size,
  socket,
  worldFile,
} from './data.js'
import { spawn } from '../shared/world.js'
import { Worker } from 'node:worker_threads'
const host = process.env.ADMIN_HOST || '127.0.0.1'
const bound = process.env.LISTEN_PID === String(process.pid) && process.env.LISTEN_FDS === '1'
if (!isIPv4(host) || !/^(10\.|127\.0\.0\.1$|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(host))
  throw Error('Keine private Bindung.')
if (host !== '127.0.0.1' && !bound) throw Error('Private Schnittstelle über systemd-Socket einrichten.')
const permitted = new BlockList()
for (const item of (process.env.ADMIN_PEERS || '127.0.0.1/32').split(',')) {
  const [addr, len] = item.split('/')
  if (!isIPv4(addr) || !Number(len)) throw Error('Quellnetz fehlt.')
  permitted.addSubnet(addr, Number(len))
}
const run = promisify(execFile)
const unit = 'humanoids-legacy.service'
let pending = '',
  lastProblem = ''
function rpc(cmd: string, v: object = {}): Promise<any> {
  return new Promise((ok, fail) => {
    const r = request(
      {
        socketPath: socket,
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'X-R4': '1' },
        timeout: 3000,
      },
      (res) => {
        let text = ''
        res.on('data', (c) => (text += c))
        res.on('end', () => {
          if (res.statusCode === 200) ok(JSON.parse(text))
          else fail(Error('Spielserver meldet einen Fehler.'))
        })
      },
    )
    r.on('timeout', () => r.destroy(Error('Keine Antwort.')))
    r.on('error', () => fail(Error('Spielserver nicht erreichbar.')))
    r.end(JSON.stringify({ ...v, cmd }))
  })
}
async function system(action: 'start' | 'stop' | 'show') {
  const params = action === 'show' ? ['show', '-p', 'ActiveState', '--value', unit] : [action, unit]
  const { stdout } = await run('/usr/bin/systemctl', ['--no-ask-password', ...params], {
    timeout: 35000,
  }).catch(() => {
    throw Error('Dienstaktion fehlgeschlagen. Dienstprotokoll prüfen.')
  })
  return stdout.trim()
}
async function stop() {
  const state = await system('show')
  if (state === 'active') {
    try {
      const status = await rpc('prepare')
      if (status.players) await delay(10000)
      await rpc('save')
      await system('stop')
    } catch (e) {
      await rpc('abort').catch(() => {})
      throw e
    }
  } else if (!['inactive', 'failed'].includes(state)) throw Error('Server wechselt gerade seinen Zustand.')
  const final = await system('show')
  if (!['inactive', 'failed'].includes(final)) throw Error('Server ist noch aktiv.')
  set('requested', 'stop')
}
async function start() {
  if (!setting('world')) throw Error('Zuerst eine Welt erstellen.')
  set('requested', 'start')
  await system('start')
  for (let i = 0; i < 30; i++) {
    const result = await rpc('status').catch(() => null)
    if (result && !result.maintenance && !result.stopping) return
    await delay(350)
  }
  throw Error('Welt nicht bereit. Dienstprotokoll prüfen.')
}
function active() {
  if (!setting('world')) return null
  const { db, w } = load()
  db.close()
  return { ...w, bytes: size(worldFile(w.id)) }
}
async function overview() {
  let world = null,
    problem = lastProblem
  try {
    world = active()
  } catch (e) {
    problem = e instanceof Error ? e.message : 'Spielstand nicht lesbar.'
  }
  const stats = await rpc('status').catch(() => null)
  const state =
    (!world && setting('world')) || stats?.maintenance
      ? 'Fehler'
      : stats?.stopping
        ? 'Stoppt'
        : stats
          ? 'Online'
          : !world
            ? 'Keine Welt'
            : await system('show')
                .then((v) => (v === 'failed' || v === 'active' ? 'Fehler' : 'Gestoppt'))
                .catch(() => 'Offline')
  return {
    world,
    stats,
    pending,
    problem: stats?.maintenance ? 'Speicherfehler. Spielstand vor dem Neustart prüfen.' : problem,
    state,
    motd: setting('motd'),
    free: freeSpace(),
    load: loadavg()[0] / availableParallelism(),
    backups: backups(),
    audit: db.prepare('SELECT * FROM audit ORDER BY rowid DESC LIMIT 20').all(),
    bans: db
      .prepare(
        'SELECT u.name,u.id,b.until,b.reason FROM bans b JOIN users u ON u.id=b.player WHERE b.until>?',
      )
      .all(Date.now()),
  }
}
function audit(src: string, action: string, target: string, result: string) {
  db.prepare('INSERT INTO audit VALUES(?,?,?,?,?)').run(Date.now(), src, action, target, result)
  db.exec('DELETE FROM audit WHERE rowid NOT IN (SELECT rowid FROM audit ORDER BY rowid DESC LIMIT 500)')
}
async function manage(v: any) {
  const cmd = v.cmd
  const text = String(v.text ?? '')
    .trim()
    .slice(0, 320)
  if (cmd === 'offset' || cmd === 'climate')
    await rpc(cmd, { offset: v.offset, mode: v.mode, speed: v.speed })
  else if (cmd === 'start') await start()
  else if (cmd === 'stop') await stop()
  else if (cmd === 'restart') {
    await stop()
    await start()
  } else if (cmd === 'motd') set('motd', text)
  else if (cmd === 'announce') {
    if (!text) throw Error('Nachricht fehlt.')
    await rpc('announce', { text, id: v.id || '' })
  } else if (['kick', 'rescue', 'ban', 'unban'].includes(cmd)) {
    if (!db.prepare('SELECT 1 FROM users WHERE id=?').get(v.id)) throw Error('Unbekannter Spieler.')
    if (cmd === 'unban') db.prepare('DELETE FROM bans WHERE player=?').run(v.id)
    else if (cmd === 'ban') {
      if (![1, 24, 168].includes(v.hours)) throw Error('Ungültige Sperrdauer.')
      db.prepare('INSERT OR REPLACE INTO bans VALUES (?,?,?)').run(v.id, Date.now() + v.hours * 3600000, text)
      await rpc('kick', { id: v.id, text: 'Konto gesperrt' }).catch(() => {})
    } else await rpc(cmd, { id: v.id, text })
  } else if (cmd === 'backup' || cmd === 'auto') {
    await saveBackup('server', cmd === 'auto')
    if (setting('world')) await saveBackup('world', cmd === 'auto')
    if (cmd === 'auto') set('lastAuto', String(Date.now()))
  } else if (['create', 'random', 'again', 'restore', 'delete'].includes(cmd)) {
    const w = active()
    if ((w?.id || '') !== v.previous || v.confirm !== (w?.name || 'NEU'))
      throw Error('Weltname oder Zustand hat sich geändert.')
    if (!w && (cmd === 'delete' || cmd === 'random' || cmd === 'again')) throw Error('Keine aktive Welt.')
    if (cmd === 'create') {
      const c = config(v)
      if (v.exact) spawn(c, v.x, v.z, true)
      else spawn(c)
    }
    const wasOnline = (await system('show')) === 'active'
    await stop()
    try {
      if (w) await saveBackup('world')
      if (cmd === 'delete') {
        deleteWorld(w!.id)
        return
      }
      if (cmd === 'restore') await restore(v.backup)
      else if (cmd === 'random') {
        let seed: number
        do seed = randomInt(0, 2147483648)
        while (seed === w!.seed)
        newWorld({ name: w!.name, seed, scale: w!.scale, sea: w!.sea })
      } else if (cmd === 'again') {
        let exact = true
        try {
          spawn(config(w), Math.floor(w!.spawn.x), Math.floor(w!.spawn.z), true)
        } catch {
          exact = false
        }
        newWorld({ ...w!, x: Math.floor(w!.spawn.x), z: Math.floor(w!.spawn.z), exact })
      } else newWorld(v)
      await start()
    } catch (e) {
      if (setting('world') !== (w?.id || '')) {
        await system('stop')
        set('world', w?.id || '')
      }
      if (wasOnline && w) await start()
      throw e
    }
  } else throw Error('Aktion nicht verfügbar.')
}
async function operation(v: any, src: string) {
  if (pending) throw Error('Bitte warten. Eine andere Aktion läuft.')
  const action = String(v.cmd).slice(0, 24),
    target = String(v.id || setting('world')).slice(0, 64)
  pending = action
  try {
    await manage(v)
    lastProblem = ''
    audit(src, action, target, 'OK')
  } catch (e) {
    lastProblem = e instanceof Error ? e.message : 'Fehler'
    audit(src, action, target, 'Fehler')
    throw e
  } finally {
    pending = ''
  }
}
let previewJobs = 0
async function preview(v: any) {
  const cfg = config(v),
    exact = v.cmd === 'point'
  const x = exact ? v.x : 0,
    z = exact ? v.z : 0
  if (!Number.isInteger(x) || !Number.isInteger(z) || Math.abs(x) > 100000 || Math.abs(z) > 100000)
    throw Error('Ungültige Koordinaten.')
  if (previewJobs >= 2) throw Error('Zwei Vorschauen werden bereits berechnet.')
  const worker = new Worker(new URL('./preview.js', import.meta.url), {
    workerData: { cfg, exact, x, z },
    resourceLimits: { maxOldGenerationSizeMb: 96 },
  })
  previewJobs++
  const deadline = AbortSignal.timeout(10000)
  try {
    return await new Promise((ok, fail) => {
      deadline.onabort = () => fail(Error('Die Vorschau benötigt zu lange. Bitte den Seed wechseln.'))
      worker.once('message', (result) => (result.error ? fail(Error(result.error)) : ok(result)))
      worker.once('error', () => fail(Error('Berechnung der Vorschau fehlgeschlagen.')))
      worker.once('exit', () => fail(Error('Berechnung abgebrochen.')))
    })
  } finally {
    deadline.onabort = null
    await worker.terminate()
    previewJobs--
  }
}
const admin = createServer({ requestTimeout: 12000 }, async (req, res) => {
  const peer = req.socket.remoteAddress || '',
    hostport = host + ':4070'
  if (req.socket.localAddress !== host || !permitted.check(peer) || req.headers.host !== hostport) {
    json(res, {}, 403)
    return
  }
  try {
    if (req.url !== '/manage') {
      await serve(req, res, 'admin')
      return
    }
    if (req.headers.origin !== 'http://' + hostport) {
      json(res, {}, 403)
      return
    }
    const v = await read(req)
    if (v.cmd === 'overview') json(res, await overview())
    else if (v.cmd === 'chart') json(res, await rpc('chart', { x: v.x, z: v.z }))
    else if (v.cmd === 'preview' || v.cmd === 'point') json(res, await preview(v))
    else {
      await operation(v, peer)
      json(res, { ok: true })
    }
  } catch (e) {
    json(res, { error: e instanceof Error ? e.message : 'Interner Fehler' }, 400)
  }
})
admin.listen(bound ? { fd: 3 } : { port: 4070, host }, () => {
  const addr = admin.address() as AddressInfo
  if (addr.address !== host || addr.port !== 4070) throw Error('Unerwarteter Socket.')
  console.log('Interne Verwaltung bereit')
})
if (bound) {
  setInterval(() => {
    if (!pending && setting('world') && Date.now() - Number(setting('lastAuto', '0')) > 21600000)
      void operation({ cmd: 'auto' }, 'System').catch(() => {})
  }, 60000)
}
