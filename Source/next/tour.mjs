// Local --valley export. Serve it with the development Caddy configuration.
import { mkdir, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { chromium, firefox } from '../../Temp/node_modules/playwright/index.mjs'
import { rendererPeakKiB, firefoxPeakKiB } from './memory.mjs'
import { sandbox } from './local.mjs'

const [engine = 'chromium', mode = 'profile', tag = 'tour'] = process.argv.slice(2)
if (!['chromium', 'firefox'].includes(engine) || !['profile', 'compact', 'probe', 'travel'].includes(mode) ||
    !/^[a-zA-Z0-9-]+$/.test(tag)) throw Error('Aufruf mit Browser, Messweg und lokalem Namen')
const dir = join(sandbox, tag + '-' + engine)
await mkdir(dir, { recursive: true })
const browser = engine === 'firefox'
  ? await firefox.launch({ headless: false, firefoxUserPrefs: { 'webgl.force-enabled': true, 'webgl.disabled': false } })
  : await chromium.launch({ args: ['--enable-unsafe-swiftshader'] })
try {
  const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, ignoreHTTPSErrors: true })
  const cdp = engine === 'chromium' ? await browser.newBrowserCDPSession() : null
  const report = { engine, version: browser.version(), mode, shots: [] }
  const readings = []
  const peak = () => cdp ? rendererPeakKiB(cdp) : firefoxPeakKiB()
  const done = Promise.withResolvers()
  const timer = setTimeout(() => done.reject(Error('Zeitüberschreitung')), 1200000)
  timer.unref()
  const start = performance.now()
  page.on('pageerror', done.reject)
  page.on('console', async (msg) => {
    try {
      const t = msg.text()
      if (/^(HUMANOIDS_|OpenGL)/.test(t)) console.log(t)
      if (/ERROR:|SCRIPT ERROR|SHADER ERROR/.test(t)) throw Error(t.slice(0, 340))
      if (t.startsWith('HUMANOIDS_READY')) report.ready = performance.now() - start
      if (t.startsWith('HUMANOIDS_SHOT ')) {
        const shot = JSON.parse(t.slice('HUMANOIDS_SHOT '.length))
        report.shots.push(shot)
        if (mode === 'travel') readings.push(peak().then((n) => { shot.peak_KiB = n }))
      }
      if (t.startsWith('HUMANOIDS_CAPTURE ')) {
        const i = Number(t.split(' ')[1])
        await page.screenshot({ path: join(dir, i + '.png'), timeout: 60000 })
        await page.evaluate((i) => { location.hash = 'view' + i }, i)
      }
      if (t === 'HUMANOIDS_DONE') done.resolve()
    } catch (error) { done.reject(error) }
  })
  await page.goto('https://127.0.0.1:18444/?set=' + mode)
  await page.bringToFront()
  await done.promise
  report.elapsed = performance.now() - start
  if (cdp) {
    const {processInfo} = await cdp.send('SystemInfo.getProcessInfo')
    report.cpu_seconds = {}
    for (const {type,cpuTime} of processInfo)
      report.cpu_seconds[type] = (report.cpu_seconds[type] || 0) + cpuTime
  }
  await Promise.all(readings)
  report.peak_KiB = await peak()
  Object.assign(report, await page.evaluate(() => {
    const gl = document.querySelector('canvas').getContext('webgl2')
    const resources = [...performance.getEntriesByType('navigation'),...performance.getEntriesByType('resource')]
    return {
      resolution: [gl.drawingBufferWidth,gl.drawingBufferHeight],
      timer: !!gl.getExtension('EXT_disjoint_timer_query_webgl2'),
      download: resources.reduce((s,r) => s+r.encodedBodySize,0),
      raw: resources.reduce((s,r) => s+r.decodedBodySize,0)
    }
  }))
  await writeFile(join(dir,'report.json'),JSON.stringify(report,null,2))
  if (['profile', 'compact'].includes(mode) && report.shots.length !== 5) throw Error('Unvollständige Route')
} finally {
  await browser.close()
}
