import { deflateRawSync, inflateRawSync } from 'node:zlib'
import { test, after } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, writeFileSync, rmSync, mkdirSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { calendar, H, decode, encode, generate, spawn } from '../dist/shared/world.js'
import { B, items } from '../dist/shared/items.js'
import { body, buildError, placement, ray, still } from '../dist/shared/move.js'
import { Atlas } from '../dist/server/atlas.js'
import { Forest } from '../dist/shared/forest.js'
import { MovementClock, Prediction } from '../dist/shared/motion.js'
const root = resolve('../Temp')
mkdirSync(root, { recursive: true })
const tmp = mkdtempSync(join(root, 'r4-test-'))
process.env.DATA_DIR = tmp
process.env.PASS_FILE = join(tmp, 'entry')
const { gate, makeHash } = await import('../dist/server/auth.js')
const { accounts, newWorld, load, restore, saveBackup } = await import('../dist/server/data.js')
after(() => {
  accounts.close()
  rmSync(tmp, { recursive: true })
})
test('Gate resets on success and expires after exactly one hour per address', async () => {
  writeFileSync(process.env.PASS_FILE, await makeHash('cinnamon'))
  let t = 1000
  const via = (pw, ip = '192.0.2.1') => gate(ip, pw, () => t)
  for (let i = 0; i < 2; i++) await assert.rejects(via('x'), { status: 403 })
  await via('cinnamon')
  for (let i = 0; i < 2; i++) await assert.rejects(via('x'), { status: 403 })
  await assert.rejects(via('x'), { status: 429, wait: 3600000 })
  t += 59 * 60000
  await assert.rejects(via('cinnamon'), { status: 429, wait: 60000 })
  await via('cinnamon', '192.0.2.2')
  t += 60000
  await via('cinnamon')
})
test('world snapshot preserves inventories and edits across regeneration', async () => {
  const v = { seed: 413, name: 'Farnhain' }
  const first = newWorld(v),
    a = load()
  a.db.exec("INSERT INTO players VALUES('p','{}');INSERT INTO edits VALUES('0,0',37,2)")
  const atlas = new Atlas(a.db, 'p')
  atlas.visit({ x: -101, y: 40, z: 24 })
  atlas.visit({ x: 101, y: 40, z: 24 })
  atlas.save()
  a.db.close()
  const snap = await saveBackup('world')
  const next = newWorld(v)
  assert.notEqual(first.id, next.id)
  const b = load()
  assert.deepEqual(generate(first, 1, -1), decode(encode(generate(next, 1, -1))))
  assert.deepEqual(spawn(first), next.spawn)
  assert.equal(b.db.prepare('select count(*) n from edits').get().n, 0)
  assert.equal(b.db.prepare('select count(*) n from exploration').get().n, 0)
  b.db.close()
  await restore(snap.name)
  const c = load()
  assert.equal(c.db.prepare('select n from edits').get().n, 2)
  assert.equal(c.db.prepare('select id from players').get().id, 'p')
  const map = new Atlas(c.db, 'p')
  map.request({ x: -5, z: -2, w: 10, h: 5 })
  const explored = map.update([]).tiles
  assert.ok(explored.some(([x]) => x === -4) && explored.some(([x]) => x === 3))
  assert.ok(explored.every(([x]) => Math.abs(x) >= 2))
  assert.equal(map.update([]), undefined)
  c.db.close()
})
test('legacy terrain, packed edits and chest contents migrate once', () => {
  const w = newWorld({ seed: 473, name: 'Testtal' }),
    { db } = load()
  assert.deepEqual(spawn(w, Math.floor(w.spawn.x), Math.floor(w.spawn.z), true), w.spawn)
  db.exec(`DROP TABLE exploration;
 CREATE TABLE chests(loc TEXT PRIMARY KEY,uid TEXT UNIQUE,data TEXT NOT NULL);
 CREATE TABLE harvest(loc TEXT PRIMARY KEY,block INTEGER,ready INTEGER,harvested INTEGER);
 PRAGMA user_version=3;
 INSERT INTO edits VALUES('0,0',40,59),('0,0',41,157),('0,0',42,57),('0,0',43,3);`)
  const packed = Buffer.alloc(H * 512, 255)
  ;[38, 59, 3, 5].forEach((n, i) => packed.writeUInt16LE(n, i * 2))
  db.prepare('INSERT INTO packed VALUES(?,?)').run('1,0', deflateRawSync(packed))
  const inv = [{ id: 40, n: 3 }, null, { id: B.Clay, n: 7 }]
  db.prepare('INSERT INTO players VALUES(?,?)').run('p', JSON.stringify({ inv, food: 32, full: 99 }))
  db.prepare('INSERT INTO chests VALUES(?,?,?)').run('6,43,9', 'chest', JSON.stringify({ inv }))
  db.prepare('INSERT INTO drops VALUES(?,?)').run('old', JSON.stringify({ s: inv[0] }))
  db.close()
  for (let i = 0; i < 2; i++) {
    const { db } = load()
    try {
      assert.deepEqual(
        db
          .prepare('SELECT n FROM edits ORDER BY idx')
          .all()
          .map((row) => row.n),
        [1, 0, 0, 3],
      )
      const data = inflateRawSync(db.prepare('SELECT payload FROM packed').get().payload)
      assert.deepEqual(
        [0, 2, 4, 6, 8].map((i) => data.readUInt16LE(i)),
        [0, 1, 3, 5, 65535],
      )
      assert.deepEqual(JSON.parse(db.prepare('SELECT state FROM players').get().state), {
        inv: [null, null, inv[2]],
      })
      assert.deepEqual(
        db
          .prepare('SELECT data FROM drops')
          .all()
          .map((row) => JSON.parse(row.data).s),
        [inv[2]],
      )
    } finally {
      db.close()
    }
  }
})
test('seasons change at Berlin midnight across both DST transitions', () => {
  for (const [iso, hours] of [['2026-03-28T23:00Z', 23], ['2026-10-24T22:00Z', 25]]) {
    const start = Date.parse(iso), end = start + hours * 3600000
    const anchor = start - 12345678
    assert.equal(calendar(anchor, start - 1).season, 0)
    assert.equal(calendar(anchor, start).next, end - start)
    assert.equal(calendar(anchor, end - 1, 180).season, 1)
    assert.equal(calendar(anchor, end).time, '00:00:00')
    assert.equal(calendar(anchor, end).season, 2)
    assert.equal(calendar(anchor, end, 0, 3).season, 1)
  }
})
test('terrain can be mined and placed without tools, water does not block aiming', () => {
  const p = body({ x: 0.5, y: 1, z: 3.5 })
  const scene = (x, y, z) =>
    y === 0 ? B.Grass : x !== 0 || y !== 2 ? 0 : z === 1 ? B.Water : z === 0 ? B.Rock : 0
  const h = ray(p, scene)
  assert.equal(h.n, B.Rock)
  assert.ok(items[h.n].time > 0)
  const cells = placement(h, B.Soil)
  assert.deepEqual(cells, [{ x: 0, y: 2, z: 1, n: B.Soil }])
  assert.equal(buildError(p, scene, cells, []), '')
  assert.ok(buildError(p, scene, cells, [{ x: 0.5, y: 1, z: 1.5 }]))
  assert.equal(items[B.Base].time, 0)
})
test('climbing a bank and stopping stays in sync across a delayed position update', () => {
  const get = (x, y) => (x >= 0 ? (y < 11 ? B.Rock : 0) : y < 10 ? B.Water : 0)
  const server = body({ x: -1.5, y: 8, z: 0.5 })
  const local = { ...server }
  const prediction = new Prediction(local, get)
  const clock = new MovementClock()
  const swim = { ...still, jump: true, x: 1 }
  prediction.sample(1, swim, 1000)
  for (let seq = 2; seq <= 31; seq++) {
    const now = 1000 + (seq - 1) * 50
    clock.record(swim, prediction.sample(seq, swim, now))
    clock.step(server, get, now)
  }
  const delayed = { ...server }
  clock.record(swim, prediction.sample(32, still, 2521))
  prediction.draw(local, 2521)
  assert.ok(local.ground && local.y === 11 && local.x > 0)
  const stop = local.x
  prediction.acknowledge(delayed, 31)
  prediction.draw(local, 2560)
  assert.equal(local.x, stop)
  clock.step(server, get, 2550)
  assert.equal(server.x, stop)
  assert.equal(server.y, local.y)
})

test('ordered bursts, stopping and contact at 240 FPS stay in sync within server time', () => {
  for (const delay of [200, 450]) {
    const get = (_x, y) => +(y <= 0)
    const server = body({ x: 0, y: 1, z: 0 }),
      local = { ...server }
    const prediction = new Prediction(local, get),
      clock = new MovementClock()
    const walk = { ...still, x: 1 }
    const packets = [],
      frames = []
    let previous = still,
      seq = 0
    for (let t = 0; t <= 3100; t += 50) {
      const input = t < 2600 ? walk : still
      packets.push({
        at: (t >= 1500 ? Math.max(t, 1500 + delay) : t) + 100,
        seq,
        span: prediction.sample(seq, input, 1000 + t),
        previous,
      })
      seq++
      previous = input
      while (packets[0]?.at <= t) {
        const packet = packets.shift()
        clock.record(packet.previous, packet.span, packet.seq)
      }
      clock.step(server, get, 1000 + t)
      if (t % 100 === 0) frames.push({ at: t + 100, p: { ...server }, seq: clock.confirmed })
      if (frames[0]?.at <= t) {
        const frame = frames.shift()
        assert.ok(prediction.acknowledge(frame.p, frame.seq) < 1e-6)
      }
      prediction.draw(local, 1000 + t)
      assert.ok(Math.abs(local.x - (4.65 * Math.min(t, 2600)) / 1000) < 1e-6)
    }
    assert.equal(local.x, server.x)
    clock.reset()
    clock.record(walk, 200, 101)
    clock.step(server, get, 5000)
    assert.equal(clock.confirmed, 0)
    assert.equal(local.x, server.x)
    clock.step(server, get, 5100)
    assert.equal(clock.confirmed, 101)
    const x = server.x
    for (let seq = 102; seq < 115; seq++) clock.record(walk, 50, seq)
    clock.step(server, get, 5150)
    assert.equal(clock.confirmed, 114)
    prediction.acknowledge(local, 114)
    const beforeGap = local.x
    for (let i = 1; i <= 18; i++) {
      prediction.sample(114 + i, walk, 4100 + i * 50)
      prediction.draw(local, 4100 + i * 50)
    }
    assert.ok(local.x - beforeGap <= 4.65 * 0.7 + 1e-6)
    assert.equal(clock.discarded, 114)
    prediction.acknowledge(server, 132)
    prediction.draw(local, 5000)
    assert.equal(local.x, server.x)
    assert.equal(server.x, x)
  }
  for (const trunk of [true, false]) {
    const get = (x, y) => +(y <= 0 || (!trunk && x >= 3))
    if (trunk) {
      const forest = new Forest()
      forest.set('0,0', [{ x: 3.5, y: 1, z: 0.5, kind: 0, size: 1, form: 0, angle: 0 }])
      forest.attach(get)
    }
    const p = body({ x: 0.5, y: 1, z: 0.5 })
    const prediction = new Prediction(p, get)
    for (let frame = 0; frame < 240; frame++) {
      const now = 1000 + (frame * 1000) / 240
      if (!(frame % 12)) prediction.sample(frame / 12, { ...still, x: 1 }, now)
      const before = p.x
      prediction.draw(p, now)
      assert.ok(p.x >= before)
    }
    assert.ok(Math.abs(p.x - (trunk ? 2.695 : 2.705)) < 0.00002)
  }
})
