// Pre-render the three fork patterns. RGB stores core, corona and bloom.
// The runtime drives their propagation and illumination from server time.
import { writeFile } from 'node:fs/promises'
import { build } from 'esbuild'
import { chromium } from '../../Temp/node_modules/playwright/index.mjs'

const { outputFiles } = await build({
  entryPoints: [new URL('../client/bolt.js', import.meta.url).pathname],
  bundle: true, write: false, format: 'iife', globalName: 'bolts',
})
const browser = await chromium.launch()
try {
  const page = await browser.newPage()
  await page.addScriptTag({ content: outputFiles[0].text })
  const image = await page.evaluate(() => {
    const canvas = document.createElement('canvas')
    canvas.width = 1024
    canvas.height = 1536
    const ctx = canvas.getContext('2d')
    for (let i = 0; i < 3; i++) ctx.drawImage(bolts.flash(i).image, 0, i * 512, 1024, 512)
    return canvas.toDataURL()
  })
  await writeFile(new URL('../godot/world/lightning.png', import.meta.url), Buffer.from(image.split(',')[1], 'base64'))
} finally {
  await browser.close()
}
