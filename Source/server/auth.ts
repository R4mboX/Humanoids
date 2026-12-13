import { type IncomingMessage, type ServerResponse } from 'node:http'
import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { hash, verify } from '@node-rs/argon2'
import { isIP } from 'node:net'
import { minAccountPasswordLength } from '../shared/account.js'
import { accounts as db, codePath, setting, transaction } from './data.js'
export const origin = new URL(process.env.GAME_ORIGIN || 'http://127.0.0.1:4071')
if (origin.protocol !== 'https:' && !['127.0.0.1', 'localhost'].includes(origin.hostname))
  throw Error('HTTPS erforderlich')
const opaque = () => randomBytes(32).toString('base64url')
export const digest = (s: string) => createHash('sha256').update(s).digest('hex')
export const makeHash = (s: string) => hash(s, { memoryCost: 65536, timeCost: 3, parallelism: 1 })
const prefix = origin.protocol === 'https:' ? '__Host-' : ''
function cookie(res: ServerResponse, name: string, value: string = '', seconds = 0) {
  res.appendHeader(
    'Set-Cookie',
    prefix +
      name +
      '=' +
      value +
      '; Path=/; Max-Age=' +
      seconds +
      '; HttpOnly; SameSite=Strict' +
      (prefix ? '; Secure' : ''),
  )
}
function cookieValue(req: IncomingMessage, name: string) {
  const key = prefix + name + '='
  return (
    (req.headers.cookie || '')
      .split(';')
      .map((s) => s.trim())
      .find((s) => s.startsWith(key))
      ?.slice(key.length) ?? ''
  )
}
export function trusted(req: IncomingMessage) {
  return req.headers.host === origin.host && req.headers.origin === origin.origin
}
export function address(req: IncomingMessage) {
  let ip = req.socket.remoteAddress || ''
  if (ip === '127.0.0.1' && process.env.TRUST_LOCAL_PROXY === '1') {
    ip = String(req.headers['x-real-ip'] || '')
  }
  if (!isIP(ip)) throw new Error('Unbekannte Adresse')
  return ip.startsWith('::ffff:') ? ip.slice(7) : ip
}
export class ClientError extends Error {
  constructor(
    message: string,
    public status = 400,
    public wait = 0,
  ) {
    super(message)
  }
}
function secret() {
  try {
    const h = readFileSync(codePath, 'utf8').trim()
    if (h.startsWith('$argon2id$')) return h
  } catch {}
  throw new ClientError('Zugang momentan nicht eingerichtet.', 503)
}
const hour = 3600000
function blocked(ip: string, now: number) {
  const row = db.prepare('SELECT * FROM attempts WHERE ip=?').get(ip)
  if (row && Number(row.until) > now)
    throw new ClientError('Zugang vorübergehend gesperrt.', 429, Number(row.until) - now)
  if (row?.until) db.prepare('DELETE FROM attempts WHERE ip=?').run(ip)
  return Number(row?.until ? 0 : row?.fails || 0)
}
export async function gate(ip: string, password: string, now = Date.now) {
  const h = secret()
  blocked(ip, now())
  const ok = await verify(h, password)
  const time = now(),
    fails = blocked(ip, time) + 1
  if (!ok) {
    db.prepare('INSERT OR REPLACE INTO attempts VALUES(?,?,?,?)').run(
      ip,
      fails,
      fails >= 3 ? time + hour : 0,
      time,
    )
    blocked(ip, time)
    throw new ClientError(
      'Falsches Zugangspasswort. Noch ' + (3 - fails) + (fails === 2 ? ' Versuch.' : ' Versuche.'),
      403,
    )
  }
  const permit = opaque()
  transaction(db, () => {
    db.prepare('DELETE FROM attempts WHERE ip=?').run(ip)
    db.prepare('INSERT INTO permits VALUES(?,?,?,?)').run(digest(permit), ip, digest(h), time + 600000)
  })
  return permit
}
// Only legacy sessions have a deadline. Zero means valid until revoked.
const persistent = 0
const browserMaxAge = 400 * 24 * 3600
export type User = { id: string; name: string }
export function user(session: string): User | undefined {
  return db
    .prepare(
      'SELECT u.id,u.name FROM users u JOIN sessions s ON u.id=s.player WHERE s.token=? AND (s.expires=? OR s.expires>?) AND NOT EXISTS (SELECT 1 FROM bans b WHERE b.player=u.id AND b.until>?)',
    )
    .get(session, persistent, Date.now(), Date.now()) as User | undefined
}
export const session = (req: IncomingMessage) => digest(cookieValue(req, 'sid'))
const counts = new Map<string, { n: number; until: number }>()
export function limit(key: string, max: number, period: number) {
  const now = Date.now()
  let cur = counts.get(key)
  if (!cur || cur.until <= now) {
    cur = { n: 0, until: now + period }
    counts.set(key, cur)
  }
  if (++cur.n > max) throw new ClientError('Zu viele Anfragen. Kurz warten.', 429, cur.until - now)
}
export function expire() {
  const now = Date.now()
  for (const [k, v] of counts) if (v.until <= now) counts.delete(k)
  db.prepare('DELETE FROM sessions WHERE expires!=? AND expires<=?').run(persistent, now)
  for (const table of ['permits', 'resets']) db.prepare('DELETE FROM ' + table + ' WHERE expires<=?').run(now)
}
let busy = 0
export async function auth(
  req: IncomingMessage,
  res: ServerResponse,
  path: string,
  data: any,
  disconnect: (id: string) => void,
) {
  const ip = address(req),
    browserSession = cookieValue(req, 'sid'),
    sid = digest(browserSession),
    u = user(sid)
  const permit = digest(cookieValue(req, 'entry'))
  const allowed = () =>
    !!db
      .prepare('SELECT 1 FROM permits WHERE token=? AND ip=? AND ver=? AND expires>?')
      .get(permit, ip, digest(secret()), Date.now())
  const info = (player?: User) => ({
    name: player?.name,
    motd: player ? setting('motd') : undefined,
    access: !!player || allowed(),
  })
  if (path === 'status') {
    if (u) {
      // Refresh the browser cookie only after validating the existing session.
      db.prepare('UPDATE sessions SET expires=? WHERE token=? AND expires>?').run(persistent, sid, Date.now())
      cookie(res, 'sid', browserSession, browserMaxAge)
    } else blocked(ip, Date.now())
    return info(u)
  }
  if (path === 'logout') {
    db.prepare('DELETE FROM sessions WHERE token=?').run(sid)
    db.prepare('DELETE FROM permits WHERE token=?').run(permit)
    cookie(res, 'sid')
    cookie(res, 'entry')
    if (u) disconnect(u.id)
    return {}
  }
  const pw = data.password
  if (typeof pw !== 'string' || pw.length > 256) throw new ClientError('Ungültige Eingabe.')
  if (busy >= 6) throw new ClientError('Server ausgelastet. Bitte erneut versuchen.', 503)
  busy++
  try {
    if (path === 'entry') {
      const t = await gate(ip, pw)
      cookie(res, 'entry', t, 600)
      return { access: true }
    }
    limit('account:' + ip, 18, 60000)
    if (['password', 'register', 'reset'].includes(path) && pw.length < minAccountPasswordLength)
      throw new ClientError(`Mindestens ${minAccountPasswordLength} Zeichen für das Passwort wählen.`)
    if (path === 'password' && u) {
      if (typeof data.old !== 'string' || data.old.length > 256) throw new ClientError('Ungültige Eingabe.')
      const old = String(db.prepare('SELECT hash FROM users WHERE id=?').get(u.id)?.hash)
      if (!(await verify(old, data.old))) throw new ClientError('Bisheriges Passwort stimmt nicht.')
      const next = await makeHash(pw)
      transaction(db, () => {
        if (!db.prepare('UPDATE users SET hash=? WHERE id=? AND hash=?').run(next, u.id, old).changes)
          throw new ClientError('Bitte neu anmelden.')
        db.prepare('DELETE FROM sessions WHERE player=? AND token!=?').run(u.id, sid)
        db.prepare('DELETE FROM resets WHERE player=?').run(u.id)
      })
      return info(u)
    }
    blocked(ip, Date.now())
    if (!allowed()) throw new ClientError('Zugangspasswort erneut eingeben.', 401)
    const name = String(data.name || '')
      .trim()
      .normalize('NFKC')
    if (!/^[a-zA-Z0-9_-]{3,24}$/.test(name))
      throw new ClientError('3–24 Zeichen aus A–Z, 0–9, _ oder - verwenden.')
    if (!['register', 'login', 'reset'].includes(path)) throw new ClientError('Unbekannte Aktion.')
    const lookup = () =>
      db.prepare('SELECT id,name,hash FROM users WHERE name=?').get(name) as
        (User & { hash: string }) | undefined
    const existing = lookup()
    if (path === 'login') {
      const ok = await verify(existing?.hash ?? secret(), pw)
      if (!ok || !existing) throw new ClientError('Anmeldedaten stimmen nicht.', 403)
    }
    const fresh = path !== 'login' ? await makeHash(pw) : ''
    const t = opaque()
    const profile = transaction(db, () => {
      blocked(ip, Date.now())
      if (!allowed()) throw new ClientError('Zugang abgelaufen.', 401)
      if (path === 'register') {
        if (lookup()) throw new ClientError('Dieser Name ist bereits vergeben.')
        db.prepare('INSERT INTO users VALUES (?,?,?,?)').run(randomUUID(), name, fresh, Date.now())
      }
      const player = lookup()
      if (!player || (path === 'login' && player.hash !== existing?.hash))
        throw new ClientError('Anmeldedaten stimmen nicht.', 403)
      if (path === 'reset') {
        const ok = db
          .prepare('DELETE FROM resets WHERE player=? AND token=? AND expires>?')
          .run(player.id, digest(String(data.code)), Date.now())
        if (!ok.changes) throw new ClientError('Rücksetzcode ungültig.')
        db.prepare('UPDATE users SET hash=? WHERE id=?').run(fresh, player.id)
      }
      if (db.prepare('SELECT 1 FROM bans WHERE player=? AND until>?').get(player.id, Date.now()))
        throw new ClientError('Dein Konto ist momentan gesperrt.', 403)
      db.prepare('DELETE FROM permits WHERE token=?').run(permit)
      db.prepare('DELETE FROM sessions WHERE player=?').run(player.id)
      db.prepare('INSERT INTO sessions VALUES (?,?,?)').run(digest(t), player.id, persistent)
      return { id: player.id, name: player.name }
    })
    disconnect(profile.id)
    cookie(res, 'entry')
    cookie(res, 'sid', t, browserMaxAge)
    return info(profile)
  } finally {
    busy--
  }
}
