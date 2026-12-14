// Bake the original periodic density and gradients without premultiplying
// the fourth data channel as a canvas would. Only the PNG ships with Godot.
import { writeFile } from 'node:fs/promises'
import { crc32, deflateSync } from 'node:zlib'
import { build } from 'esbuild'

const { outputFiles } = await build({
  entryPoints: [new URL('../client/clouds.ts', import.meta.url).pathname],
  bundle: true, write: false, format: 'esm',
})
const { cloudMap } = await import('data:text/javascript;base64,' + Buffer.from(outputFiles[0].contents).toString('base64'))
const { data, width, height } = cloudMap().image
const word = n => {
  const b = Buffer.alloc(4)
  b.writeUInt32BE(n)
  return b
}
function chunk(type, bytes) {
  const body = Buffer.concat([Buffer.from(type), bytes])
  return Buffer.concat([word(bytes.length), body, word(crc32(body))])
}
const stride = width * 4
const rows = Buffer.alloc((stride + 1) * height)
for (let y = 0; y < height; y++) {
  rows.set(data.subarray(y * stride, (y + 1) * stride), y * (stride + 1) + 1)
}
await writeFile(new URL('../godot/world/clouds.png', import.meta.url), Buffer.concat([
  Buffer.from('89504e470d0a1a0a', 'hex'),
  chunk('IHDR', Buffer.concat([word(width), word(height), Buffer.from([8, 6, 0, 0, 0])])),
  chunk('IDAT', deflateSync(rows)),
  chunk('IEND', Buffer.alloc(0)),
]))
