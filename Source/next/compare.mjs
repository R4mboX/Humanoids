import { firefoxPeakKiB, rendererPeakKiB } from './memory.mjs'
import { once } from 'node:events'
import { readFile, writeFile } from 'node:fs/promises'
import { createServer } from 'node:http'
import { extname, join } from 'node:path'
import { chromium, firefox } from '../../Temp/node_modules/playwright/index.mjs'
import { sandbox } from './local.mjs'

const engine = process.argv[2] || 'chromium'
const tag = process.argv[3] || 'reference'
const endpoint = process.argv[4]
const output = join(sandbox, 'reference', tag + '-' + engine + '.json')
const mime = {
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.html': 'text/html',
  '.png': 'image/png',
  '.wasm': 'application/wasm',
}
async function local(req, res) {
  const name = req.url === '/' ? '/index.html' : req.url
  if (!/^\/[\w.-]+$/.test(name)) return res.writeHead(404).end()
  const file = await readFile(join(sandbox, 'build/reference/web', name)).catch(() => null)
  if (!file) return res.writeHead(404).end()
  res.setHeader('content-type', mime[extname(name)] || 'application/octet-stream')
  res.end(file)
}

const host = endpoint ? null : createServer(local).listen(0, '127.0.0.1')
if (host) await once(host, 'listening')
const target = endpoint || 'http://127.0.0.1:' + host.address().port
const browser =
  engine === 'firefox'
    ? await firefox.launch({
        headless: false,
        firefoxUserPrefs: { 'webgl.force-enabled': true, 'webgl.disabled': false },
      })
    : await chromium.launch({ args: ['--enable-unsafe-swiftshader'] })
try {
  const cdp = engine === 'chromium' ? await browser.newBrowserCDPSession() : null
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, ignoreHTTPSErrors: true })
  const results = { browser: browser.version(), tag, shots: [] }
  const source = new URL(target)
  const expected = source.searchParams.has('radius') ? 5 : 15
  const done = Promise.withResolvers()
  const timeout = setTimeout(() => done.reject(Error('Unvollständige Messroute')), 1800000)
  timeout.unref()
  const started = performance.now()
  page.on('pageerror', done.reject)
  page.on('response', (res) => {
    const url = new URL(res.url())
    if (url.protocol === 'blob:') return
    if (url.origin !== source.origin || res.status() >= 400) done.reject(Error('Ressource ' + url.pathname))
    if (url.pathname.endsWith('.wasm')) results.engine = url.pathname
  })
  page.on('console', (m) => {
    const line = m.text()
    console.log(line.slice(0, 320))
    if (line.includes('OpenGL API')) results.gl = line
    if (line.includes('Build configuration')) results.mode = line
    if (line.includes('HUMANOIDS_THREADS')) results.threads = line.includes('true')
    if (!results.startupMs && line.includes('HUMANOIDS_READY')) results.startupMs = Math.round(performance.now() - started)
    if (line.includes('HUMANOIDS_SHOT ')) {
      const sample = JSON.parse(line.split('HUMANOIDS_SHOT ')[1])
      if (!results.shots.length) results.untilFirstShotMs = Math.round(performance.now() - started)
      results.shots.push(sample)
    }
    if (line.includes('HUMANOIDS_DONE')) done.resolve()
    if (line.includes('SCRIPT ERROR')) done.reject(Error(line))
  })
  await page.goto(target)
  results.capabilities = await page.evaluate(() => ({
    isolated: window.crossOriginIsolated,
    shared: typeof SharedArrayBuffer !== 'undefined',
  }))
  console.log(results.capabilities)
  await done.promise
  results.rendererPeakKiB = cdp ? await rendererPeakKiB(cdp) : await firefoxPeakKiB()
  if (results.shots.length !== expected || results.shots.some((s) => s.first < 0)) throw Error('Fehlende Aufnahme')
  await writeFile(output, JSON.stringify(results, null, 2))
} finally {
  await browser.close()
  host?.close()
}
