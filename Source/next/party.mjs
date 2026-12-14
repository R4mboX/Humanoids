import { readFile } from 'node:fs/promises'
import { join } from 'node:path'
import { chromium } from '../../Temp/node_modules/playwright/index.mjs'
import { sandbox } from './local.mjs'

// A disposable account and a dedicated browser context for the local server.
const origin = 'https://127.0.0.1:18444'
const key = (await readFile(join(sandbox, 'party/web.key'), 'utf8')).trim()
const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader'] })
try {
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, ignoreHTTPSErrors: true })
  const login = await page.request.post(origin + '/api/reference', { headers: { origin }, data: { key } })
  if (!login.ok()) throw Error('Beispielkonto konnte nicht angemeldet werden.')
  const done = Promise.withResolvers()
  const timeout = setTimeout(() => done.reject(Error('Partie unvollständig')), 120000)
  timeout.unref()
  const start = performance.now()
  page.on('pageerror', done.reject)
  page.on('console', (m) => {
    const line = m.text().slice(0, 250)
    console.log(Math.round(performance.now() - start), line)
    if (line.includes('HUMANOIDS_REJOIN web 3 7')) done.resolve()
    if (/SCRIPT ERROR|HUMANOIDS_DISCONNECT/.test(line)) done.reject(Error(line))
  })
  await page.goto(origin + '/?exercise')
  await done.promise
  await page.screenshot({ path: join(sandbox, 'party/web.png') })
} finally {
  await browser.close()
}
