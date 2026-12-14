import { createServer } from 'node:http'
import { existsSync, unlinkSync, chmodSync } from 'node:fs'
import { WebSocketServer } from 'ws'
import { Game } from './game.js'
import { expire, limit, ClientError, address, auth, origin, session, trusted, user } from './auth.js'
import { accounts, socket } from './data.js'
import { serve, read, json } from './http.js'
import { PROTOCOL } from '../shared/move.js'
import { chart, report } from '../shared/climate.js'
import { calendar } from '../shared/world.js'
const game = new Game()
const server = createServer({ requestTimeout: 12000, headersTimeout: 10000 }, async (req, res) => {
  try {
    const path = req.url || ''
    if (!path.startsWith('/api/')) {
      await serve(req, res, 'web')
      return
    }
    if (!trusted(req)) throw new ClientError('Unzulässige Herkunft.', 403)
    limit(address(req), 100, 60000)
    if (game.maintenance || game.stopping) throw new ClientError('Der Server ist in Wartung.', 503)
    const data = await read(req)
    if (data.protocol !== PROTOCOL) throw new ClientError('Browser neu laden.', 409)
    const result = await auth(req, res, path.slice(5), data, (id) => game.disconnect(id))
    json(res, result)
  } catch (e) {
    if (e instanceof ClientError) json(res, { error: e.message, wait: e.wait }, e.status)
    else {
      console.error('API-Fehler', e instanceof Error ? e.name : 'unbekannt')
      json(res, { error: 'Dienst nicht verfügbar.' }, 503)
    }
  }
})
const sockets = new WebSocketServer({
  noServer: true,
  maxPayload: 2048,
  perMessageDeflate: { threshold: 1000, serverNoContextTakeover: true, concurrencyLimit: 4 },
})
server.on('upgrade', (req, s, head) => {
  s.on('error', () => s.destroy())
  try {
    limit('ws:' + address(req), 25, 60000)
    const sid = session(req),
      u = user(sid)
    if (game.stopping || game.maintenance || !u || !trusted(req) || req.url !== '/play?v=' + PROTOCOL) {
      s.destroy()
      return
    }
    sockets.handleUpgrade(req, s, head, (ws) => {
      try {
        game.join(ws, u, sid)
      } catch (e) {
        ws.close(4013, 'Welt nicht verfügbar')
        console.error('Beitritt fehlgeschlagen', e instanceof Error ? e.name : 'Fehler')
      }
    })
  } catch {
    s.destroy()
  }
})
function announce(text: string, id?: string) {
  for (const a of game.peers.values())
    if (!id || a.u.id === id) a.ws.send(JSON.stringify({ t: 'say', text, server: true }))
}
const control = createServer(async (req, res) => {
  try {
    const v = await read(req),
      a = game.peers.get(v.id)
    const climate = game.atmosphere.state
    if (v.cmd === 'chart') {
      const { x, z } = v
      if (!Number.isFinite(x) || !Number.isFinite(z) || Math.abs(x) > 1e7 || Math.abs(z) > 1e7)
        throw Error('Ort ungültig')
      json(res, chart(game.world, x, z, climate, Date.now()))
      return
    }
    if (v.cmd === 'status') {
      const { anchor, spawn } = game.world
      const c = calendar(anchor, Date.now(), climate.offset, game.world.seasonShift)
      json(res, {
        players: [...game.peers.values()].map(({ state, u, latency, joined }) => ({
          ...u,
          p: state.p,
          hp: state.hp,
          joined,
          latency,
        })),
        saved: game.saved,
        saveMs: game.saveMs,
        uptime: process.uptime(),
        memory: process.memoryUsage().rss,
        tick: game.tickMs,
        peak: game.maxTick,
        cache: game.chunks.cache.size,
        sky: c,
        climate,
        serverTime: calendar(anchor, Date.now()).time,
        weather: report(game.world, spawn.x, spawn.z, climate, Date.now()),
        maintenance: game.maintenance,
        stopping: game.stopping,
      })
      return
    }
    if (v.cmd === 'offset' || v.cmd === 'climate') {
      game.atmosphere.change(v)
      for (const p of game.peers.values()) p.weatherAt = 0
    } else if (v.cmd === 'announce') announce(v.text, v.id)
    else if (v.cmd === 'kick') game.disconnect(v.id, v.text || 'Vom Server getrennt', 4003)
    else if (v.cmd === 'rescue' && a) {
      const spawn = game.safe()
      if (!spawn) throw Error('Kein freier Startplatz.')
      a.state.p = spawn
      a.motion?.reset(a.seq)
      game.persist(a)
      a.ws.send(JSON.stringify({ t: 'teleport', p: a.state.p }))
      announce('Du wurdest zum Einstieg zurückgeholt.', v.id)
    } else if (v.cmd === 'save') game.save()
    else if (v.cmd === 'prepare') {
      if (game.maintenance) throw Error('Wartung')
      game.save()
      game.stopping = true
      announce('Wartung · Der Server stoppt in 10 Sekunden. Laufende Arbeiten werden abgeschlossen.')
      json(res, { ok: true, players: game.peers.size })
      return
    } else if (v.cmd === 'abort') {
      game.stopping = false
    } else throw Error('Befehl ungültig')
    json(res, { ok: true })
  } catch {
    json(res, { error: 'Aktion fehlgeschlagen.' }, 409)
  }
})
const interval = setInterval(() => {
  try {
    game.update()
  } catch (e) {
    game.fail(e)
  }
}, 50)
setInterval(expire, 60000).unref()
function stop() {
  game.stopping = true
  clearInterval(interval)
  try {
    if (game.maintenance) throw Error('Spielstand vor Neustart prüfen.')
    game.save()
    for (const a of game.peers.values()) game.disconnect(a.u.id, 'Server wird neu gestartet', 4012)
    game.chunks.close()
    game.db.close()
    accounts.close()
    control.close()
    server.close()
    setTimeout(() => process.exit(0), 450)
  } catch (e) {
    console.error('Stopp fehlgeschlagen', e)
    process.exit(1)
  }
}
process.once('SIGTERM', stop)
process.once('SIGINT', stop)
server.listen(Number(process.env.PORT || 4071), '127.0.0.1', () => {
  if (existsSync(socket)) unlinkSync(socket)
  control.listen(socket, () => chmodSync(socket, 0o600))
  console.log('Humanoids bereit', origin.origin)
})
