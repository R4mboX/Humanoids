// Bake the three approved trees into the same UV-indexed batches as botany.mjs.
import { writeFile } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { build } from 'esbuild'
import { chromium } from '../../Temp/node_modules/playwright/index.mjs'

const source = resolve(import.meta.dirname, '..')
const target = join(source, 'godot/world/woods')
const browser = await chromium.launch()
try {
  const page = await browser.newPage()
  const { outputFiles } = await build({
    bundle: true, write: false, format: 'iife', globalName: 'art',
    stdin: { resolveDir: source, contents: `
      export * from './next/spruce.js'
      export * as T from 'three'
      export { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js'
    ` },
  })
  await page.addScriptTag({ content: outputFiles[0].text })
  await page.exposeFunction('save', (name, data) =>
    writeFile(join(target, name), Buffer.from(data.split(',')[1], 'base64')))
  await page.evaluate(async () => {
    const { T, GLTFExporter, textures, models } = art
    await save('spruce.png', textures[0].toDataURL())
    await save('needles.png', textures[1].toDataURL())
    const scene = new T.Scene()
    const mat = new T.MeshStandardMaterial({ vertexColors: true, side: T.DoubleSide })
    for (const [form, parts] of models.entries()) {
      for (const suffix of ['', 'Far', 'Shadow']) {
        const pos = [], uv = [], color = [], ix = []
        for (const [kind, {p,i}] of parts.entries()) {
          const remap = new Map()
          for (let j = 0; j < i.length; j++) {
            // Keep the trunk and roots. Wider, sparser sprays form the distant silhouette.
            if (suffix && (kind ? Math.floor(j/6) % (suffix === 'Far' ? 3 : 7) !== 0 : i[j-j%6] >= 500)) continue
            const v = i[j], k = v*8
            if (!remap.has(v)) {
              remap.set(v, pos.length/3)
              const other = (v^1)*8
              for (let a = 0; a < 3; a++) {
                const wide = kind && suffix ? (p[k+a]-p[other+a])*0.35 : 0
                pos.push(p[k+a]+wide)
                color.push(Math.min(128, Math.round(p[k+5+a]*164)))
              }
              color.push(255)
              uv.push(kind ? 20+p[k+3] : 18+p[k+3]*0.5,p[k+4])
            }
            ix.push(remap.get(v))
          }
        }
        const g = new T.BufferGeometry()
        g.setAttribute('position', new T.Float32BufferAttribute(pos, 3))
        g.setAttribute('uv', new T.Float32BufferAttribute(uv, 2))
        g.setAttribute('color', new T.Uint8BufferAttribute(color, 4, true))
        g.setIndex(ix)
        g.computeVertexNormals()
        const mesh = new T.Mesh(g, mat)
        mesh.name = 'Spruce'+form+suffix
        scene.add(mesh)
      }
    }
    const bytes = await new GLTFExporter().parseAsync(scene, { binary: true })
    const reader = new FileReader()
    const url = new Promise(resolve => reader.onload = () => resolve(reader.result))
    reader.readAsDataURL(new Blob([bytes]))
    await save('spruce.glb',await url)
  })
} finally { await browser.close() }
