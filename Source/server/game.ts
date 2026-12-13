import { crops } from '../shared/berries.js'
import { armor, equip, equipAll } from '../shared/equipment.js'
import { queue, enqueue, complete, cancelJob, planBench, type Bench, type Queue } from '../shared/crafting.js'
import { Worker } from 'node:worker_threads'
import type { Snapshot } from './autosave.js'
import { region } from '../shared/climate.js'
import { Atmosphere } from './weather.js'
import { Grove } from './forest.js'
import { axe, pick, seedId, logId, woodId } from '../shared/forest.js'
import { MovementClock } from '../shared/motion.js'
import { randomUUID } from 'node:crypto'
import { WebSocket } from 'ws'
import { type Pos, key, index, clamp, H, dist, calendar, localDate, DAY, timeZone } from '../shared/world.js'
import {
  B,
  bag,
  benchId,
  eatMs,
  inventorySize,
  give,
  id,
  items,
  breakTime,
  solid,
  sword,
  wet,
  type Bag,
  type Stack,
} from '../shared/items.js'
import {
  body,
  aimedDrop,
  visibleDrop,
  free,
  look,
  placement,
  buildError,
  move,
  ray,
  still,
  validInput,
  PROTOCOL,
  type Input,
  type Body,
  type Hit,
} from '../shared/move.js'
import { Chunks, loc } from './chunks.js'
import { type User, user } from './auth.js'
import { Atlas } from './atlas.js'
import { preferences } from '../shared/preferences.js'
import { accounts, freeSpace, load, setting, transaction, worldFile } from './data.js'
const HEAL_INTERVAL = 10000
type State = {
  p: Body
  inv: Bag
  logging?: { xp: number; level: number }
  gear?: Bag
  crafting?: Queue
  selected?: number
  version: number
  food?: number
  foodMs?: number
  hp: number
  air: number
  death: string
}
type Drop = Pos & { uid: string; s: Stack; until: number; readyAt?: number; vy?: number }
type Action = { kind: 'break'; hit: Hit } | { kind: 'eat'; item: number; hit?: never }
type Timed = {
  uid: string
  slot: number
  at: number
  end: number
} & Action
type Peer = {
  u: User
  atlas: Atlas
  ws: WebSocket
  sid: string
  state: State
  joined: number
  ready: boolean
  active: boolean
  seq: number
  motion?: MovementClock
  chatTimes: number[]
  input: Input
  lastInput: number
  protect: number
  slot: number
  step: number
  loaded: Set<string>
  wanted: Set<string>
  radius: number
  weatherAt?: number
  swingAt?: number
  painUntil?: number
  foodTick?: number
  healSince?: number
  pickupAfter?: number
  task?: Timed
  latency: number
  pingBusy: number
  pingOverlap: number
  pingAt: number
  backlog: number
  pong: number
  lastMsg: number
  messages: number
  holdUntil: number
  actions: number
}
function send(a: Peer, m: any) {
  if (a.ws.readyState === 1) a.ws.send(JSON.stringify(m))
}
function msg(a: Peer, text: string) {
  send(a, { t: 'say', text })
}
const isSlot = (s: number, n: number) => Number.isInteger(s) && s >= 0 && s < n
const isCommandId = (uid: unknown): uid is string => typeof uid === 'string' && /^[\w-]{1,60}$/.test(uid)
const same = (a: Hit, b: Hit) => a.part === b.part && a.n === b.n && loc(a) === loc(b)
function changeSlot(src: Bag, i: number, dst: Bag, j: number, half: boolean, count?: number) {
  if (!isSlot(i, src.length) || !isSlot(j, dst.length) || (src === dst && i === j)) return false
  const a = src[i],
    b = dst[j]
  if (!a) return false
  const n = count ?? (half ? Math.ceil(a.n / 2) : a.n)
  if (!Number.isInteger(n) || n < 1 || n > a.n) return false
  if (!b) {
    dst[j] = { ...a, n }
    a.n -= n
  } else if (b.id === a.id && items[a.id].stack > 1) {
    const m = Math.min(n, items[a.id].stack - b.n)
    if (!m) return false
    b.n += m
    a.n -= m
  } else if (!half && n === a.n) {
    src[i] = b
    dst[j] = a
    return true
  } else return false
  if (!a.n) src[i] = null
  return true
}
export class Game {
  store = load()
  db = this.store.db
  world = this.store.w
  chunks = new Chunks(this.db, this.world)
  atmosphere = new Atmosphere()
  grove = new Grove(
    this.db,
    this.world,
    this.chunks.get,
    (k, trees) => {
      for (const a of this.peers.values()) if (a.loaded.has(k)) send(a, { t: 'forest', k, trees })
    },
    () => this.cancelSnapshot(),
  )
  peers = new Map<string, Peer>()
  drops = new Map<string, Drop>()
  step = 0
  maintenance = false
  stopping = false
  saved = Date.now()
  saveMs = 0
  maxTick = 0
  tickMs = 0
  private lastTick = 0
  private peaks = { gap: 0, tick: 0, simulation: 0, stream: 0 }
  epoch = randomUUID()
  private stationChanges = new Map<string, { b: Bench; remove: boolean }>()
  constructor() {
    this.db.exec('CREATE TABLE IF NOT EXISTS workbenches(uid TEXT PRIMARY KEY,data TEXT NOT NULL)')
    for (const row of this.db.prepare('SELECT data FROM workbenches').all())
      this.chunks.stations.update(JSON.parse(String(row.data)))
    if (!this.world.anchor || this.world.seasonShift === undefined) {
      const now = Date.now()
      this.world.anchor ||= now
      const oldDays = Math.max(0, Math.floor((now - this.world.anchor) / DAY))
      const days = Math.max(0, localDate(now) - localDate(this.world.anchor))
      this.world.seasonShift = (((oldDays - days) % 4) + 4) % 4
      this.db.prepare('UPDATE info SET data=?').run(JSON.stringify(this.world))
    }
    for (const d of this.db.prepare('SELECT * FROM drops').all()) {
      const item = JSON.parse(String(d.data))
      delete item.readyAt
      this.drops.set(String(d.uid), item)
    }
    this.chunks.get(
      Math.floor(this.world.spawn.x),
      Math.floor(this.world.spawn.y),
      Math.floor(this.world.spawn.z),
    )
  }
  private writer?: Worker
  private pendingSave?: Int32Array
  private retrySave = false
  private cancelSnapshot() {
    if (this.pendingSave) Atomics.store(this.pendingSave, 0, 1)
  }
  private autosave() {
    if (this.pendingSave || this.stopping) return
    this.retrySave = false
    if (!this.writer) {
      this.writer = new Worker(new URL('./autosave.js', import.meta.url), {
        workerData: worldFile(this.world.id),
      })
      this.writer.on('error', (e) => this.fail(e))
      this.writer.unref()
    }
    const start = performance.now()
    const cancelled = (this.pendingSave = new Int32Array(new SharedArrayBuffer(4)))
    const snapshot: Snapshot = {
      cancelled,
      players: [],
      tiles: [],
      forest: this.grove.snapshot(),
      pruneBefore: Date.now() - DAY,
    }
    const commits: (() => void)[] = []
    for (const a of this.peers.values()) {
      snapshot.players.push([a.u.id, JSON.stringify({ ...a.state, selected: a.slot })])
      commits.push(a.atlas.snapshot(snapshot.tiles))
    }
    this.writer.once('message', (saved: boolean) => {
      this.pendingSave = undefined
      if (!saved) {
        this.retrySave = true
        return
      }
      for (const commit of commits) commit()
      this.grove.committed(snapshot.forest)
      this.saveMs = performance.now() - start
      this.saved = Date.now()
    })
    this.writer.postMessage(snapshot)
  }
  persist(a: Peer) {
    this.cancelSnapshot()
    a.state.selected = a.slot
    this.db.prepare('INSERT OR REPLACE INTO players VALUES (?,?)').run(a.u.id, JSON.stringify(a.state))
  }
  save() {
    if (this.maintenance) throw Error('Speichern in Wartung gesperrt.')
    this.cancelSnapshot()
    const start = performance.now()
    transaction(this.db, () => {
      for (const a of this.peers.values()) {
        this.persist(a)
        a.atlas.save()
      }
      this.grove.save()
      this.db.prepare('DELETE FROM commands WHERE created<?').run(Date.now() - DAY)
    })
    this.saveMs = performance.now() - start
    this.saved = Date.now()
  }
  safe(self?: Peer) {
    const o = this.world.spawn,
      g = this.chunks.get
    for (let i = 0; i < 640; i++) {
      const x = Math.floor(o.x + Math.sqrt(i) * Math.cos(i * 2.4)),
        z = Math.floor(o.z + Math.sqrt(i) * Math.sin(i * 2.4))
      let y = H - 2
      while (y > 1 && !solid(g(x, y - 1, z)) && !wet(g(x, y - 1, z))) y--
      const p = { x: x + 0.5, y, z: z + 0.5 }
      if (
        y > 1 &&
        Math.abs(y - o.y) < (i < 320 ? 5 : 10) &&
        [1, 2, 3, 4, 6, 7, 17].includes(id(g(x, y - 1, z))) &&
        !g(x, y, z) &&
        !g(x, y + 1, z) &&
        free(p, g) &&
        !this.occupied(p, self)
      )
        return body(p)
    }
    return null
  }
  occupied(p: Pos, self?: Peer) {
    return [...this.peers.values()].some((other) => {
      const { state } = other
      return (
        other !== self &&
        !state.death &&
        Math.abs(state.p.x - p.x) < 0.59 &&
        Math.abs(state.p.z - p.z) < 0.59 &&
        Math.abs(state.p.y - p.y) < 1.8
      )
    })
  }
  canRejoin(p: Pos) {
    return (
      !this.occupied(p) &&
      free(p, this.chunks.get) &&
      !wet(this.chunks.get(Math.floor(p.x), Math.floor(p.y + 1.6), Math.floor(p.z))) &&
      solid(this.chunks.get(Math.floor(p.x), Math.floor(p.y - 0.05), Math.floor(p.z)))
    )
  }
  join(ws: WebSocket, u: User, sid: string) {
    if (this.stopping || this.maintenance || this.peers.size >= 16) {
      ws.close(4013, 'Server in Wartung oder voll')
      return
    }
    if (this.peers.has(u.id)) {
      ws.close(4009, 'Bereits in einem anderen Fenster aktiv')
      return
    }
    const row = this.db.prepare('SELECT state FROM players WHERE id=?').get(u.id)
    let state: State | undefined = row ? JSON.parse(String(row.state)) : undefined
    if (!state || !this.canRejoin(state.p)) {
      const p = this.safe()
      if (!p) return ws.close(4013, 'Kein freier Startplatz. Bitte später erneut versuchen.')
      if (state) state.p = p
      else {
        state = { p, inv: bag(), version: 0, hp: 100, air: 100, death: '' }
      }
    }
    state.food ??= 100
    state.p.starving = state.food === 0
    while (state.inv.length < inventorySize) state.inv.push(null)
    const time = Date.now()
    const a: Peer = {
      ws,
      u,
      sid,
      state,
      joined: time,
      atlas: new Atlas(this.db, u.id),
      ready: false,
      active: true,
      input: still,
      lastInput: 0,
      seq: 0,
      chatTimes: [],
      protect: time + 8000,
      slot: state.selected !== undefined && isSlot(state.selected, 10) ? state.selected : 0,
      step: 0,
      loaded: new Set(),
      wanted: new Set(),
      radius: 4,
      latency: 0,
      pingBusy: 0,
      pingOverlap: 0,
      pingAt: time,
      backlog: 0,
      pong: time,
      lastMsg: time,
      messages: 0,
      holdUntil: 0,
      actions: 0,
    }
    this.peers.set(u.id, a)
    this.persist(a)
    const profile = accounts.prepare('SELECT data FROM profiles WHERE player=?').get(u.id)
    send(a, {
      t: 'hello',
      armor: armor(state.gear ?? []),
      benches: [...this.chunks.stations.all.values()],
      settings: profile ? preferences(JSON.parse(String(profile.data))) : null,
      protocol: PROTOCOL,
      world: this.world,
      timeZone,
      epoch: this.epoch,
      id: u.id,
      now: time,
      state,
      motd: setting('motd'),
    })
    ws.on('pong', () => {
      a.pong = Date.now()
      a.latency = a.pong - a.pingAt
      a.pingOverlap = Math.min(a.pingBusy, a.latency)
    })
    ws.on('error', () => ws.terminate())
    ws.on('close', () => this.leave(a))
    ws.on('message', (buf, binary) => {
      if (this.peers.get(u.id) !== a || this.maintenance) return
      if (Date.now() - a.lastMsg >= 1000) {
        a.messages = 0
        a.actions = 0
        a.lastMsg = Date.now()
      }
      if (binary || ++a.messages > 70) {
        ws.close(4008, 'Nachrichtenlimit')
        return
      }
      let cmd
      try {
        cmd = JSON.parse(buf.toString())
      } catch {
        ws.close(4008)
        return
      }
      if (cmd && typeof cmd === 'object' && cmd.epoch === this.epoch) {
        try {
          this.action(a, cmd)
        } catch (e) {
          this.fail(e)
        }
      }
    })
  }
  leave(a: Peer) {
    if (this.peers.get(a.u.id) !== a) return
    this.hunger(a, Date.now())
    this.peers.delete(a.u.id)
    if (a.ready) this.presence(a, false)
    if (!this.maintenance)
      try {
        transaction(this.db, () => {
          this.persist(a)
          a.atlas.save()
        })
      } catch (e) {
        this.fail(e)
      }
  }
  disconnect(id: string, reason = 'Sitzung beendet', code = 4001) {
    const a = this.peers.get(id)
    if (!a) return
    a.ws.close(code, reason.slice(0, 28))
    this.leave(a)
  }
  fail(e: unknown) {
    console.error('Spielbetrieb unterbrochen', e instanceof Error ? e.message : 'Fehler')
    this.maintenance = true
    for (const a of this.peers.values()) a.ws.close(4013, 'Wartung')
  }
  inventory(a: Peer, uid?: string, applied = false) {
    send(a, {
      t: 'inventory',
      food: a.state.food ?? 100,
      gear: a.state.gear,
      armor: armor(a.state.gear ?? []),
      logging: a.state.logging,
      crafting: a.state.crafting,
      inv: a.state.inv,
      version: a.state.version,
      uid,
      applied,
    })
  }
  // A command commits ownership and block changes as one unit. No world update
  // is flushed to clients until the synchronous transaction has returned.
  change(a: Peer, uid: string, fn: () => boolean) {
    if (!isCommandId(uid)) return
    const result = transaction(this.db, () => {
      if (
        !this.db.prepare('INSERT OR IGNORE INTO commands VALUES (?,?,?)').run(a.u.id, uid, Date.now()).changes
      )
        return false
      const change = fn()
      if (!change) return false
      a.state.version++
      this.persist(a)
      return change
    })
    this.inventory(a, uid, result)
    this.flush()
    return !!result
  }
  private saveStation(b: Bench, remove = false) {
    if (remove) this.db.prepare('DELETE FROM workbenches WHERE uid=?').run(b.uid)
    else this.db.prepare('INSERT OR REPLACE INTO workbenches VALUES (?,?)').run(b.uid, JSON.stringify(b))
    this.chunks.stations.update(b, remove)
    this.stationChanges.set(b.uid, { b, remove })
  }
  private production(now: number) {
    for (const b of this.chunks.stations.all.values()) if (complete(b, b.output, now)) this.saveStation(b)
    for (const a of this.peers.values()) {
      const q = a.state.crafting
      if (q && complete(q, a.state.inv, now)) {
        a.state.version++
        this.persist(a)
        this.inventory(a)
      }
    }
    this.flush()
  }
  flush() {
    for (const change of this.stationChanges.values())
      for (const a of this.peers.values()) send(a, { t: 'station', ...change })
    this.stationChanges.clear()
    for (const d of this.chunks.updates) {
      for (const stack of this.drops.values()) {
        if (stack.readyAt === undefined || key(stack.x, stack.z) !== d.k) continue
        const y = Math.floor(stack.y)
        if ([y - 1, y].some((h) => index(Math.floor(stack.x), h, Math.floor(stack.z)) === d.idx))
          delete stack.readyAt
      }
      for (const b of this.peers.values()) {
        const hit = b.task?.hit
        if (hit && key(hit.x, hit.z) === d.k && index(hit.x, hit.y, hit.z) === d.idx) this.cancel(b)
        if (b.loaded.has(d.k)) send(b, { t: 'block', worldId: this.world.id, ...d })
      }
    }
    this.chunks.updates.length = 0
  }
  drop(p: Pos, s: Stack) {
    const d: Drop = { ...p, uid: randomUUID(), s, until: Date.now() + 600000, vy: 1.55 }
    this.db.prepare('INSERT INTO drops VALUES(?,?)').run(d.uid, JSON.stringify(d))
    this.drops.set(d.uid, d)
  }
  // Only moving items need simulation. A changed supporting block wakes the stack.
  private fall(now: number) {
    const landed: Drop[] = []
    for (const d of this.drops.values()) {
      if (d.readyAt !== undefined) continue
      const x = Math.floor(d.x),
        z = Math.floor(d.z)
      let y = Math.floor(d.y)
      while (y < H && solid(this.chunks.get(x, y, z))) y++
      if (y > Math.floor(d.y)) {
        d.y = y + 0.25
        d.vy = 0
      }
      const v = (d.vy ?? 0) - 18 * 0.05
      let next = d.y + v * 0.05
      if (v > 0 && solid(this.chunks.get(x, Math.floor(next + 0.2), z))) {
        next = d.y
        d.vy = 0
      } else d.vy = v
      if (v <= 0) {
        for (let floor = Math.floor(d.y); floor >= Math.floor(next - 0.25); floor--) {
          if (!solid(this.chunks.get(x, floor, z))) continue
          next = floor + 1.25
          delete d.vy
          d.readyAt = now + 350
          landed.push(d)
          break
        }
      }
      d.y = next
    }
    if (landed.length)
      transaction(this.db, () => {
        const update = this.db.prepare('UPDATE drops SET data=? WHERE uid=?')
        for (const d of landed) update.run(JSON.stringify(d), d.uid)
      })
  }
  private allowed(a: Peer, h: Hit, pain = false) {
    const tool = a.slot === 9 ? 0 : (a.state.inv[a.slot]?.id ?? 0)
    if (h.part === -5) return false
    if (h.part === -4) return tool === sword
    const required = h.n === 1 ? pick : h.n === logId ? axe : 0
    if (required && tool !== required) {
      if (!tool && pain && (a.painUntil ?? 0) <= Date.now()) {
        a.painUntil = Date.now() + 5000
        send(a, { t: 'hurtHand', until: a.painUntil, blood: h.n === 1 || h.n === logId })
      }
      return false
    }
    return h.n !== woodId || tool === 0
  }
  private mine(h: Hit, a: Peer) {
    if (h.n === benchId) {
      const b = this.chunks.stations.at(h.x, h.y, h.z)
      if (!b || b.jobs.length || b.output.some(Boolean)) {
        msg(a, 'Leere zuerst die Warteschlange und Ausgabe der Werkbank.')
        return false
      }
      this.saveStation(b, true)
      this.drop({ x: h.x + 0.5, y: h.y + 0.45, z: h.z + 0.5 }, { id: benchId, n: 1 })
      return true
    }
    if (this.chunks.stations.at(h.x, h.y + 1, h.z)) return false
    if (
      h.part === undefined &&
      this.grove
        .get(key(h.x, h.z))
        ?.some((t) => t.x === h.x + 0.5 && t.y === h.y + 1 && t.z === h.z + 0.5 && (!t.fallen || t.stump))
    )
      return false
    if (h.part !== undefined)
      return this.grove.cut(
        h,
        a.state.p,
        (p, s) => this.drop(p, s),
        () => {
          const skill = (a.state.logging ??= { xp: 0, level: 0 })
          if (skill.level === 0 && ++skill.xp >= 20) skill.level = 1
        },
      )
    this.chunks.write(h, 0)
    this.drop({ x: h.x + 0.5, y: h.y + 0.45, z: h.z + 0.5 }, { id: items[h.n].drop ?? h.n, n: 1 })
    return true
  }
  places(a: Peer, h: Hit, turn: number) {
    const s = a.slot === 9 ? null : a.state.inv[a.slot]
    if (h.part !== undefined) return false
    if (s?.id === benchId) {
      if (!isSlot(turn, 4)) return false
      const others = [...this.peers.values()].filter((o) => o !== a && !o.state.death).map((o) => o.state.p)
      const { base, valid } = planBench(a.state.p, h, turn, this.chunks.get, this.grove, others)
      if (!valid) return false
      this.saveStation({ ...base, ...queue(true), uid: randomUUID() })
      a.state.inv[a.slot] = null
      return true
    }
    const seed = crops.find((c) => c.seed === s?.id)
    if (s && (s.id === seedId || seed) && this.grove.plant(h, seed?.kind)) {
      if (!--s.n) a.state.inv[a.slot] = null
      return true
    }
    if (!s || !items[s.id]?.place) return false
    const cells = placement(h, s.id)
    const others: Pos[] = [
      ...[...this.peers.values()].filter((o) => o !== a && !o.state.death).map((o) => o.state.p),
    ]
    if (cells.some((q) => this.chunks.stations.at(q.x, q.y - 1, q.z))) return false
    if (cells.some((q) => this.grove.findPlant({ ...q, x: q.x + 0.5, z: q.z + 0.5, d: 0, prev: q })))
      return false
    const why = buildError(a.state.p, this.chunks.get, cells, others)
    if (why) {
      msg(a, why)
      return false
    }
    if (
      cells.some((q) => this.grove.top({ ...q, x: q.x + 0.5, z: q.z + 0.5 }, q.y, q.y + 1, 0.52) > -Infinity)
    )
      return false
    for (const cell of cells) {
      this.chunks.write(cell, cell.n)
      const { x, y, z } = cell
      if (this.chunks.get(x, y - 1, z) === B.Grass) this.chunks.write({ x, y: y - 1, z }, B.Soil)
    }
    if (!--s.n) a.state.inv[a.slot] = null
    return true
  }
  begin(a: Peer, uid: string, duration: number, action: Action) {
    const at = Date.now()
    a.task = { uid, slot: a.slot, at, end: at + duration, ...action }
    if (action.kind === 'break') send(a, { t: 'progress', duration, at, uid, ...action })
  }
  private meal(a: Peer, item: number) {
    const stack = a.slot === 9 ? null : a.state.inv[a.slot]
    if (!a.active || !stack || stack.id !== item || stack.n < 1 || (a.state.food ?? 100) >= 100) return
    const food = items[stack.id]?.food
    if (food) return { stack, food }
  }
  cancel(a: Peer) {
    const uid = a.task?.uid
    a.task = undefined
    send(a, { t: 'progress', uid })
  }
  finish(a: Peer, now: number) {
    const task = a.task
    if (!task) return
    if (task.slot !== a.slot) return this.cancel(a)
    if (task.kind === 'eat') {
      const meal = this.meal(a, task.item)
      if (!meal || a.ws.readyState !== WebSocket.OPEN) return this.cancel(a)
      if (now < task.end) return
      a.task = undefined
      this.change(a, task.uid, () => {
        a.state.food = Math.min(100, (a.state.food ?? 100) + meal.food)
        a.state.p.starving = false
        if (!--meal.stack.n) a.state.inv[a.slot] = null
        return true
      })
      return
    }
    const h = this.grove.target(a.state.p, ray(a.state.p, this.chunks.get))
    if (!h || !same(task.hit, h) || !this.allowed(a, h)) {
      return this.cancel(a)
    }
    if (now < task.end) return
    a.task = undefined
    this.change(a, task.uid, () => this.mine(task.hit, a))
    send(a, { t: 'progress', uid: task.uid })
  }
  private presence(a: Peer, joined: boolean) {
    const text = a.u.name + (joined ? ' hat die Welt betreten.' : ' hat die Welt verlassen.')
    for (const other of this.peers.values())
      if (other.ready) send(other, { t: 'chat', name: 'Welt', text, system: true })
  }
  chat(a: Peer, raw: unknown) {
    if (typeof raw !== 'string' || raw.length > 240) return
    const text = raw
      .replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g, ' ')
      .replace(/\s+/gu, ' ')
      .trim()
    if (!text) return
    const now = Date.now()
    a.chatTimes = a.chatTimes.filter((t) => now - t < 5000)
    if (a.chatTimes.length >= 4) return msg(a, 'Bitte warte einen Moment vor der nächsten Nachricht.')
    a.chatTimes.push(now)
    for (const other of this.peers.values()) if (other.ready) send(other, { t: 'chat', name: a.u.name, text })
  }
  action(a: Peer, m: any) {
    const st = a.state,
      p = st.p
    if (m.t === 'eat' && a.task?.uid === m.uid) return
    if (m.t !== 'input' && m.t !== 'cancel' && ++a.actions > 25) {
      // The inventory waits for an acknowledgement before accepting another move.
      if ((m.t === 'craft' || m.t === 'move' || m.t === 'eat') && isCommandId(m.uid)) this.inventory(a, m.uid)
      return
    }
    if (m.t === 'profile' && m.settings && typeof m.settings === 'object') {
      const data = JSON.stringify(preferences(m.initial ? { ...m.settings, flashes: true } : m.settings))
      if (m.initial) {
        accounts.prepare('INSERT OR IGNORE INTO profiles VALUES (?,?)').run(a.u.id, data)
        send(a, { t: 'imported' })
      } else accounts.prepare('INSERT OR REPLACE INTO profiles VALUES (?,?)').run(a.u.id, data)
      return
    }
    if (m.t === 'atlas' && a.ready) {
      a.atlas.request(st.death ? null : m.view)
      return
    }
    if (m.t === 'sync' && a.wanted.has(m.k)) {
      a.loaded.delete(m.k)
      return
    }
    if (m.t === 'view' && Number.isInteger(m.r)) {
      a.radius = clamp(m.r, 2, 6)
      return
    }
    if (m.t === 'ready') {
      if (!a.ready) {
        if (!free(st.p, this.chunks.get)) {
          const safe = this.safe(a)
          if (safe) {
            st.p = safe
            send(a, { t: 'teleport', p: safe })
          }
        }
        a.ready = true
        a.foodTick = Date.now()
        this.presence(a, true)
        a.atlas.visit(st.p)
        a.protect = Date.now() + 9500
      }
      return
    }
    if (m.t === 'input') {
      if (!validInput(m.input) || !Number.isSafeInteger(m.seq) || m.seq <= a.seq) return
      if (a.motion || m.span !== undefined) {
        if (!Number.isFinite(m.span) || m.span < 0 || m.span > 200) return
        a.motion ??= new MovementClock()
        if (a.ready && !st.death) a.motion.record(a.active ? a.input : still, m.span, m.seq)
        else a.motion.reset(m.seq)
      }
      a.input = m.input
      a.seq = m.seq
      a.active = !!m.active
      a.lastInput = Date.now()
      p.yaw = a.input.yaw
      p.pitch = a.input.pitch
      if (isSlot(m.slot, 10)) a.slot = m.slot
      if (a.task && (a.task.slot !== a.slot || !a.active)) this.cancel(a)
      return
    }
    if (!a.ready) return
    if (st.death) {
      if (m.t === 'respawn') {
        const point = this.safe()
        if (!point) return msg(a, 'Der Einstieg ist belegt. Bitte versuche es gleich noch einmal.')
        st.p = point
        a.motion?.reset(a.seq)
        a.input = still
        st.food = 100
        st.foodMs = 0
        a.foodTick = Date.now()
        st.hp = 100
        st.air = 100
        st.death = ''
        a.protect = Date.now() + 12000
        this.persist(a)
        send(a, { t: 'teleport', p: st.p })
      }
      return
    }
    if (m.t === 'cancel' && (!m.kind || m.kind === a.task?.kind)) {
      if (!m.action || a.task?.uid === m.action) this.cancel(a)
      return
    }
    if (m.t === 'chat') return this.chat(a, m.text)
    if (!isCommandId(m.uid)) return
    if (m.t === 'reset') {
      if (this.stopping || m.version !== st.version || m.confirm !== true)
        return msg(a, 'Reset nicht möglich. Bitte erneut versuchen.')
      const point = this.safe(a)
      if (!point) return msg(a, 'Kein sicherer Einstieg frei. Dein Spielstand bleibt erhalten.')
      const next: State = {
        p: point,
        inv: bag(),
        selected: 0,
        food: 100,
        hp: 100,
        air: 100,
        death: '',
        version: st.version + 1,
      }
      // Publish only after the replacement has been committed.
      let saved = false
      try {
        this.cancelSnapshot()
        saved = transaction(this.db, () => {
          if (
            !this.db.prepare('INSERT OR IGNORE INTO commands VALUES (?,?,?)').run(a.u.id, m.uid, Date.now())
              .changes
          )
            return false
          if (
            !this.db.prepare('UPDATE players SET state=? WHERE id=?').run(JSON.stringify(next), a.u.id)
              .changes
          )
            throw Error('Spielstand fehlt.')
          this.db.prepare('DELETE FROM exploration WHERE player=?').run(a.u.id)
          return true
        })
      } catch {
        return msg(a, 'Speichern fehlgeschlagen. Dein Spielstand bleibt erhalten.')
      }
      if (!saved) return
      a.atlas = new Atlas(this.db, a.u.id)
      a.state = next
      a.foodTick = Date.now()
      a.motion?.reset(a.seq)
      a.input = still
      a.slot = 0
      a.pickupAfter = Date.now() + 1500
      a.task = undefined
      a.protect = Date.now() + 12000
      this.inventory(a, m.uid, true)
      send(a, { t: 'teleport', p: next.p, reset: true })
      return
    }
    if (a.task || this.stopping) {
      if (m.t === 'craft' || m.t === 'move' || m.t === 'eat') this.inventory(a, m.uid)
      return
    }
    if (m.version !== st.version) {
      this.inventory(a, m.uid)
      return
    }
    const now = Date.now()
    if (
      (a.painUntil ?? 0) > now &&
      ['mine', 'place', 'pickup', 'drop', 'eat', 'harvest', 'collect', 'swing'].includes(m.t)
    ) {
      send(a, { t: 'progress' })
      return
    }
    if (m.t === 'eat') {
      if (!this.meal(a, m.item)) return this.inventory(a, m.uid)
      return this.begin(a, m.uid, eatMs, { kind: 'eat', item: m.item })
    }
    const h = this.grove.target(p, ray(p, this.chunks.get))
    if (m.t === 'swing') {
      if (a.active && !h && now - (a.swingAt ?? 0) >= 300) a.swingAt = now
      return
    }
    if (m.t === 'craft') {
      this.change(a, m.uid, () => {
        const b = h?.n === benchId ? this.chunks.stations.at(h.x, h.y, h.z) : undefined
        if (m.station && (!b || b.uid !== m.station || !a.loaded.has(key(h!.x, h!.z)))) return false
        const q = m.station ? b! : (st.crafting ??= queue())
        let changed = false
        if (m.cancel)
          changed = cancelJob(q, st.inv, a.u.id, m.cancel, now, (id, n) =>
            this.drop({ x: p.x, y: p.y + 0.5, z: p.z }, { id, n }),
          )
        else if (m.take !== undefined) {
          if (!isSlot(m.take, q.output.length)) return false
          const stack = q.output[m.take]
          if (!stack || stack.id !== m.item || !give(st.inv, stack.id, stack.n)) return false
          q.output[m.take] = null
          changed = true
        } else changed = enqueue(q, st.inv, m.code, a.u.id, m.uid, now, st.logging?.level)
        if (changed && m.station) this.saveStation(b!)
        return changed
      })
      return
    }
    if (m.t === 'pickup') {
      const d = this.drops.get(m.drop)
      if (
        d &&
        d.until > now &&
        d.readyAt !== undefined &&
        d.readyAt <= now &&
        a.loaded.has(key(d.x, d.z)) &&
        aimedDrop(p, this.chunks.get, this.nearbyDrops(a, now), h, now) === d.uid
      )
        this.pickup(a, d, m.uid)
      return
    }
    if (m.t === 'drop') {
      this.change(a, m.uid, () => {
        const s = a.slot === 9 ? null : st.inv[a.slot]
        if (!s) return false
        const v = look(p)
        const q = { x: p.x + v.x * 2.1, y: p.y + 0.4, z: p.z + v.z * 2.1 }
        if (solid(this.chunks.get(Math.floor(q.x), Math.floor(q.y), Math.floor(q.z)))) return false
        this.drop(q, { ...s, n: 1 })
        if (!--s.n) st.inv[a.slot] = null
        return true
      })
      return
    }
    if (m.t === 'move') {
      if (m.gear !== undefined) {
        this.change(a, m.uid, () => {
          const gear = (st.gear ??= bag(4))
          if (m.gear === 'all') return equipAll(st.inv, gear, m.remove === true)
          return equip(st.inv, gear, m.gear, m.place, m.remove === true)
        })
        return
      }
      this.change(a, m.uid, () => !m.from && !m.to && changeSlot(st.inv, m.i, st.inv, m.j, !!m.half, m.count))
      return
    }
    if (!h || !a.loaded.has(key(h.x, h.z)) || m.loc !== loc(h) || m.n !== h.n) {
      send(a, { t: 'progress' })
      return
    }
    if (m.t === 'collect') {
      this.change(a, m.uid, () => this.grove.collect(h, st.inv))
      return
    }
    if (m.t === 'harvest') {
      this.change(a, m.uid, () => this.grove.harvest(h, st.inv, now))
      return
    }
    if (m.t === 'mine') {
      if (now - (a.swingAt ?? 0) >= 300) a.swingAt = now
      if (!this.allowed(a, h, true)) return send(a, { t: 'progress' })
      const t = h.part !== undefined && h.part !== -1 ? 1 : breakTime(h.n)
      if (t) this.begin(a, m.uid, t * 1000, { kind: 'break', hit: h })
      else msg(a, 'Grundgestein')
    }
    if (m.t === 'place') this.change(a, m.uid, () => this.places(a, h, m.turn))
  }
  private nearbyDrops(a: Peer, now: number) {
    const p = a.state.p
    const list = [...this.drops.values()].filter(
      (d) => d.until > now && dist(p, d) < 65 && a.loaded.has(key(d.x, d.z)),
    )
    if (list.length > 128) list.sort((l, r) => dist(l, p) - dist(r, p))
    return list.slice(0, 128)
  }
  stream(a: Peer) {
    const { x, z, yaw } = a.state.p
    const cx = Math.floor(x / 16),
      cz = Math.floor(z / 16),
      r = a.radius
    const list: { k: string; d: number }[] = []
    a.wanted.clear()
    for (let i = -r; i <= r; i++)
      for (let j = -r; j <= r; j++) {
        const k = [cx + i, cz + j].join(','),
          d = Math.hypot(i, j)
        if (d > r + 0.65) continue
        a.wanted.add(k)
        if (!a.loaded.has(k)) list.push({ k, d: d + (i * Math.sin(yaw) + j * Math.cos(yaw)) * 0.29 })
      }
    for (const k of a.loaded)
      if (!a.wanted.has(k)) {
        a.loaded.delete(k)
        send(a, { t: 'forget', worldId: this.world.id, k })
      }
    if (!list.length || a.ws.bufferedAmount > 16000) return
    let sent = 0
    for (const { k } of list.sort((a, b) => a.d - b.d)) {
      const ch = this.chunks.request(k)
      if (!ch) continue
      send(a, { worldId: this.world.id, ...this.chunks.packet(k, ch), trees: this.grove.load(k) })
      a.loaded.add(k)
      if (++sent === 3 || a.ws.bufferedAmount > 16000) break
    }
  }
  damage(a: Peer, n: number, why: string) {
    const s = a.state
    if (s.death || Date.now() < a.protect || !a.ready) return
    a.protect = Date.now() + 650
    s.hp = Math.max(0, s.hp - n)
    send(a, { t: 'hurt', n, why })
    if (!s.hp) {
      s.death = why + ' · ' + Math.floor(s.p.x) + ' / ' + Math.floor(s.p.z)
      a.task = undefined
      this.persist(a)
    }
  }
  private hunger(a: Peer, now: number) {
    const st = a.state
    if (!a.ready || st.death) return
    const elapsed = Math.max(0, now - (a.foodTick ?? now))
    a.foodTick = now
    const total = (st.foodMs ?? 0) + elapsed
    st.food = Math.max(0, (st.food ?? 100) - Math.floor(total / 15000))
    st.foodMs = st.food ? total % 15000 : 0
    st.p.starving = !st.food
  }
  stepPlayer(a: Peer, now: number) {
    this.hunger(a, now)
    const st = a.state,
      p = st.p,
      g = this.chunks.get
    if (!a.ready || st.death) return
    const input =
      now - a.lastInput < 360 && a.active ? { ...a.input } : { ...still, yaw: p.yaw, pitch: p.pitch }
    // Mirror the browser's solid boundary until terrain and trees have
    // been queued. Never generate an unknown chunk on the movement path.
    const terrain = Object.assign(
      (x: number, y: number, z: number) => (y >= H ? 0 : a.loaded.has(key(x, z)) ? g(x, y, z) : 18),
      { collision: g.collision, loaded: (x: number, z: number) => a.loaded.has(key(x, z)) },
    )
    const speed = a.motion ? a.motion.step(p, terrain, now) : move(p, input, terrain)
    if (speed > 13.7) this.damage(a, Math.round((speed - 13) * 4), 'Sturz')
    this.finish(a, now)
    if (st.death || !st.food || st.air <= 0 || st.hp >= 100 || now < a.protect) a.healSince = undefined
    else {
      a.healSince ??= now
      const amount = Math.floor((now - a.healSince) / HEAL_INTERVAL)
      if (amount > 0) {
        st.hp = Math.min(100, st.hp + amount)
        a.healSince += amount * HEAL_INTERVAL
      }
    }
    if (this.step % 5 === 0) {
      const water = wet(g(Math.floor(p.x), Math.floor(p.y + 1.6), Math.floor(p.z)))
      st.air = clamp(st.air + (water ? -1.65 : 6), 0, 100)
      if (!st.air) this.damage(a, 7, 'Keine Luft')
      if (st.death) return

      if (now < (a.pickupAfter ?? 0)) return
      for (const d of this.drops.values()) {
        if (
          d.readyAt !== undefined &&
          d.readyAt <= now &&
          d.until > now &&
          dist(p, d) < 1.9 &&
          visibleDrop(p, g, d) &&
          this.pickup(a, d)
        )
          break
      }
    }
  }
  pickup(a: Peer, d: Drop, uid?: string) {
    const inv = a.state.inv.map((s) => s && { ...s })
    if (!give(inv, d.s.id, d.s.n)) {
      if (uid) msg(a, 'Inventar voll.')
      return false
    }
    const ok = this.change(a, uid ?? 'get-' + d.uid, () => {
      if (!this.db.prepare('DELETE FROM drops WHERE uid=?').run(d.uid).changes) return false
      this.drops.delete(d.uid)
      a.state.inv = inv
      return true
    })
    if (ok) send(a, { t: 'picked' })
    return ok
  }
  update() {
    if (this.maintenance) return
    if (this.chunks.problem) throw this.chunks.problem
    const now = Date.now(),
      start = performance.now()
    const peaks = this.peaks
    if (this.lastTick) peaks.gap = Math.max(peaks.gap, start - this.lastTick)
    this.lastTick = start
    this.step++
    if (this.step % 20 === 1) {
      const live = new Set<string>()
      for (const a of this.peers.values()) for (const k of a.loaded) live.add(k)
      this.grove.tick(now, live)
    }
    if (this.step % 2 === 0) this.production(now)
    this.fall(now)
    for (const a of this.peers.values()) {
      if (this.step % 40 === 17 && !user(a.sid)) {
        this.disconnect(a.u.id)
        continue
      }
      a.backlog = Math.max(a.backlog, a.ws.bufferedAmount)
      if (this.step % 100 === 43) {
        if (now - a.pong > 24000 || a.ws.bufferedAmount > 2000000) {
          a.ws.terminate()
          continue
        }
        if (a.pingAt <= a.pong) {
          a.pingAt = Date.now()
          a.pingBusy = 0
          a.ws.ping()
        }
      }
      this.stepPlayer(a, now)
    }
    const simulated = performance.now()
    if (this.step % 2 === 0) {
      const { season, next } = calendar(this.world.anchor, now, 0, this.world.seasonShift)
      for (const a of this.peers.values()) {
        // Preserve the acknowledgement cadence while throttling secondary
        // payloads. Bound even the high priority stream for a stalled socket.
        if (a.ws.bufferedAmount > 192000) continue
        const s = a.state
        const compact = a.ws.bufferedAmount > 95000
        const visible = (p: Pos) => dist(p, s.p) < 65
        send(a, {
          t: compact ? 'motion' : 'frame',
          timeZone,
          season,
          next,
          p: s.p,
          seq: a.motion?.confirmed ?? a.seq,
          discarded: a.motion?.discarded || undefined,
          latency: a.latency,
          timing:
            this.step % 20 === 0
              ? {
                  gap: Math.round(peaks.gap),
                  tick: Math.round(peaks.tick),
                  simulation: Math.round(peaks.simulation),
                  stream: Math.round(peaks.stream),
                  worker: Math.round(this.chunks.workerMs),
                  sync: Math.round(this.chunks.syncMs),
                  save: Math.round(this.saveMs),
                  queue: a.backlog,
                  busy: Math.round(a.pingOverlap),
                }
              : undefined,
          food: s.food ?? 100,
          hp: s.hp,
          air: s.air,
          death: s.death,
          now,
          players: compact
            ? undefined
            : [...this.peers.values()]
                .filter(
                  (b) =>
                    b !== a &&
                    b.ready &&
                    !b.state.death &&
                    visible(b.state.p) &&
                    a.loaded.has(key(b.state.p.x, b.state.p.z)),
                )
                .map((b) => ({
                  ...b.state.p,
                  ...b.u,
                  gear: b.state.gear,
                  swingAt: b.swingAt,
                  mining: b.task?.kind === 'break',
                  eatingAt: b.task?.kind === 'eat' ? b.task.at : undefined,
                  slow: b.active && b.input.slow,
                  swimming: wet(
                    this.chunks.get(
                      Math.floor(b.state.p.x),
                      Math.floor(b.state.p.y) + 1,
                      Math.floor(b.state.p.z),
                    ),
                  ),
                  slot: b.slot === 9 ? 0 : b.state.inv[b.slot]?.id,
                })),
          drops: compact ? undefined : this.nearbyDrops(a, now),
          ms: this.tickMs,
        })
      }
    }
    for (const a of this.peers.values()) {
      if (a.ws.readyState !== 1) continue
      this.stream(a)
      if (a.ws.bufferedAmount < 16000 && (!a.weatherAt || now - a.weatherAt >= 5000)) {
        send(a, {
          t: 'weather',
          region: region(this.world, a.state.p.x, a.state.p.z, this.atmosphere.state, now),
        })
        a.weatherAt = now
      }
      if (this.step % 5 === 0 && a.ready && !a.state.death) {
        a.atlas.visit(a.state.p)
        if (a.atlas.open && a.ws.bufferedAmount < 8000) {
          const packet = a.atlas.update(
            [...this.peers.values()]
              .filter((b) => b !== a && b.ready && !b.state.death)
              .map(({ u, state }) => ({ name: u.name, x: Math.floor(state.p.x), z: Math.floor(state.p.z) })),
          )
          if (packet) send(a, packet)
        }
      }
      a.backlog = Math.max(a.backlog, a.ws.bufferedAmount)
    }
    const streamed = performance.now()
    if (this.step % 4 === 0) this.chunks.flow()
    if (this.step % 1200 === 333) this.chunks.compact()
    if (this.step % 100 === 71) {
      const keep = new Set([...this.peers.values()].flatMap((a) => [...a.wanted]))
      this.chunks.expire(keep)
      if (freeSpace() < 104857600) throw Error('Zu wenig Speicher')
      for (const [k, d] of this.drops)
        if (d.until < now) {
          this.db.prepare('DELETE FROM drops WHERE uid=?').run(k)
          this.drops.delete(k)
        }
    }
    if ((this.step % 100 === 0 || this.retrySave) && this.peers.size) {
      this.autosave()
    }
    this.flush()
    this.tickMs = performance.now() - start
    this.maxTick = Math.max(this.maxTick, this.tickMs)
    // Time occupied by simulation while waiting for the pong. This is
    // an overlap measure, not a way to subtract network transit time.
    for (const a of this.peers.values())
      if (a.pingAt > a.pong) a.pingBusy += Math.min(this.tickMs, Date.now() - a.pingAt)
    if (this.step % 20 === 0) {
      for (const a of this.peers.values()) a.backlog = 0
      this.chunks.workerMs = this.chunks.syncMs = 0
      this.peaks = { gap: 0, tick: 0, simulation: 0, stream: 0 }
    }
    this.peaks.stream = Math.max(this.peaks.stream, streamed - simulated)
    this.peaks.tick = Math.max(this.peaks.tick, this.tickMs)
    this.peaks.simulation = Math.max(this.peaks.simulation, this.tickMs - (streamed - simulated))
  }
}
