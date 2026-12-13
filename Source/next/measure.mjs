import { rendererPeakKiB } from './memory.mjs'
import { readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { randomBytes } from 'node:crypto'
import { freshWorld, launch, sandbox } from './local.mjs'
import { chromium } from '../../Temp/node_modules/playwright/index.mjs'
import pkg from '../package.json' with { type: 'json' }

const stream = process.argv.includes('--stream')
const folder = join(sandbox, 'reference')
const route = JSON.parse(await readFile(join(folder, 'route.json'), 'utf8'))
const { world, time, shots, chunks } = route
const viewport = { width: 1280, height: 720 }
const fresh = await freshWorld()
const server = await launch(fresh)
let browser
try {
  browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader'] })
  const cdp = await browser.newBrowserCDPSession()
  const results = { version: pkg.version, browser: browser.version(), viewport, time, shots: [] }
  // Real client login and server traffic, independent of the static camera replay.
  const page = await browser.newPage({ viewport })
  let bytes = 0,
    count = 0,
    tick = []
  page.on('websocket', (ws) =>
    ws.on('framereceived', ({ payload }) => {
      bytes += Buffer.byteLength(payload)
      const m = JSON.parse(payload)
      if (m.t === 'chunk') count++
      if (m.t === 'frame') tick.push(m.ms)
    }),
  )
  await page.goto(server.origin)
  const submit = async (password) => {
    await page.fill('input[name=password]', password)
    await page.click('button[type=submit]')
  }
  await submit(fresh.password)
  await page.click('[data-nav=register]')
  await page.fill('input[name=name]', 'Vergleich')
  await submit(randomBytes(12).toString('hex'))
  const start = page.locator('[data-nav=start]')
  await start.waitFor()
  const ready = new Promise((resolve) =>
    page.once('websocket', (ws) =>
      ws.on('framesent', ({ payload }) => {
        if (JSON.parse(payload).t === 'ready') resolve(performance.now())
      }),
    ),
  )
  const t0 = performance.now()
  await start.click()
  await page.waitForSelector('canvas#world')
  const loadMs = Math.round(
    (await Promise.race([
      ready,
      delay(45000, null, { ref: false }).then(() => {
        throw Error('Einstieg zu langsam')
      }),
    ])) - t0,
  )
  await delay(5000)
  if (!count || !tick.length) throw Error('Verbindung zur lokalen Welt fehlt')
  results.server = {
    loadMs,
    elapsedMs: Math.round(performance.now() - t0),
    bytes,
    count,
    tickSamples: tick.length,
    tickMaxMs: Math.max(...tick),
    tickMeanMs: tick.reduce((a, b) => a + b) / tick.length,
  }
  console.log(results.server)
  await page.close()
  for (const radius of [2, 4, 6])
    for (const { p, name, weather } of stream ? shots.slice(0, 1) : shots) {
      const view = await browser.newPage({ viewport })
      view.on('pageerror', (e) => console.error(e.message))
      await view.goto(server.origin + '/three-license.txt')
      const visible = Object.values(chunks).filter((c) => {
        const [x, z] = c.k.split(',').map(Number)
        return Math.hypot(x - Math.floor(p.x / 16), z - Math.floor(p.z / 16)) <= radius + 0.65
      })
      const metrics = await view.evaluate(
        async ({ world, time, p, weather, radius, visible, stream }) => {
          document.body.replaceChildren()
          const { Stage } = await import('/scene.js')
          const s = new Stage(
            document.body,
            world,
            { radius, fov: 73, brightness: 1, resolution: 100, motion: true },
            () => {},
          )
          s.region = weather
          const begin = performance.now()
          for (const c of visible) s.on(c)
          if (stream) {
            const near = []
            for (let x = -1; x <= 1; x++)
              for (let z = -1; z <= 1; z++)
                near.push([x + Math.floor(p.x / 16), z + Math.floor(p.z / 16)].join(','))
            let first = -1,
              last = begin,
              peak = 0
            do {
              s.draw(p, null, 0, time, 0.05)
              await new Promise((resolve) => requestAnimationFrame(resolve))
              const t = performance.now()
              if (first < 0 && near.every((k) => s.cache.get(k)?.group)) {
                first = t - begin
                p.x += 0.05
              }
              peak = Math.max(peak, t - last)
              last = t
              if (last - begin > 90000) throw Error('Laden dauert zu lange')
            } while (s.waiting.size || s.jobs.size || s.ready.length)
            if (first < 0) throw Error('Nahbereich unvollständig')
            return { first, peak, load: last - begin }
          }
          do {
            s.mesh(p)
            if (performance.now() - begin > 45000) throw Error('Laden dauert zu lange')
            await new Promise((resolve) => setTimeout(resolve, 3))
          } while (s.waiting.size || s.jobs.size || s.ready.length)
          if (![...s.cache.values()].every((c) => c.group)) throw Error('Fehlende Geometrie')
          const meshMs = Math.round(performance.now() - begin)
          const gl = s.renderer.getContext()
          const ext = gl.getExtension('WEBGL_debug_renderer_info')
          const intervals = []
          let last = 0
          for (let i = 0; i < 35; i++) {
            const stamp = await new Promise((resolve) => requestAnimationFrame(resolve))
            if (i >= 10) intervals.push(stamp - last)
            last = stamp
            s.draw(p, null, 0, time + i * 50, 0.05)
          }
          intervals.sort((a, b) => a - b)
          return {
            meshMs,
            median: intervals[12],
            p95: intervals[23],
            blocks: [...s.cache.values()].reduce((sum, c) => sum + c.a.byteLength, 0),
            jsHeap: performance.memory?.usedJSHeapSize,
            calls: s.renderer.info.render.calls,
            triangles: s.renderer.info.render.triangles,
            renderer: ext && gl.getParameter(ext.UNMASKED_RENDERER_WEBGL),
          }
        },
        { world, time, p, weather, radius, visible, stream },
      )
      metrics.rendererPeakKiB = await rendererPeakKiB(cdp)
      results.shots.push({ radius, name, ...metrics })
      await view.close()
      await writeFile(join(folder, stream ? 'stream.json' : 'measure.json'), JSON.stringify(results, null, 2))
      console.log(radius, name, metrics)
    }
} finally {
  await browser?.close()
  await server.stop()
}
