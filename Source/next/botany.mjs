// One-time conversion of the 0.3.29 models. Chromium supplies the canvas
// used by botany.js. No browser, Three.js or mesh processing during export.
import { mkdir, writeFile } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { build } from 'esbuild'
import { chromium } from '../../Temp/node_modules/playwright/index.mjs'

const source = resolve(import.meta.dirname, '..')
const target = join(source, 'godot/world/woods')
await mkdir(target, { recursive: true })
const browser = await chromium.launch()
try {
  const page = await browser.newPage()
  const { outputFiles } = await build({
    bundle: true, write: false, format: 'iife', globalName: 'art',
    stdin: {
      resolveDir: source,
      contents: `
        export * from './client/botany.js'
        export { plant } from './client/berries.js'
        export { workshop } from './client/workshop.js'
        export { stone } from './client/stone.js'
        export * as T from 'three'
        export { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js'
        export { MeshoptSimplifier } from 'three/addons/libs/meshopt_simplifier.module.js'
      `,
    },
  })
  await page.addScriptTag({ content: outputFiles[0].text })
  await page.exposeFunction('save', (name, data) =>
    writeFile(join(target, name), Buffer.from(data.split(',')[1], 'base64')))
  await page.evaluate(async () => {
    const { T, MeshoptSimplifier: opt, GLTFExporter, tree, juvenile, deadwood, plant } = art
    await opt.ready
    const scene = new T.Scene()
    const saved = new Set()
    const material = new T.MeshStandardMaterial({ vertexColors: true, side: T.DoubleSide })
    const maps = ['bark', 'rings', 'worn', 'moss', 'sprig', 'vein']
    const texture = async (mesh, kind) => {
      if (kind === 3 || kind >= maps.length || saved.has(kind)) return
      saved.add(kind)
      const image = mesh.material.uniforms.atlas.value.image
      const canvas = document.createElement('canvas')
      const scale = Math.min(1, 512 / image.height)
      canvas.width = image.width * scale
      canvas.height = image.height * scale
      canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height)
      await save(maps[kind] + '.png', canvas.toDataURL())
    }
    // Merge each object into one surface. The integer part of U / 2
    // selects a texture in woodland.gdshader. Linear tints include sun and
    // occlusion from the old generator and may be brighter than white.
    async function model(name, parts, scale, far = false, shadow = false) {
      const pos = [], uv = [], color = [], ix = []
      for (const [mesh, kind, budget] of parts) {
        if (!mesh) continue
        await texture(mesh, kind)
        const g = mesh.geometry
        const { position, tint = g.attributes.color, uv: coords } = g.attributes
        let indices = g.index?.array ?? Uint32Array.from({ length: position.count }, (_, i) => i)
        const p = i => new T.Vector3().fromBufferAttribute(position, i)
        const cards = kind === 4 && far
        if (kind >= 6 && far && indices.length > 3 * budget) {
          // Flat-shaded leaves and berries split vertices along colour seams.
          // Cluster in position space only on the distant version.
          const [coarse] = opt.simplifySloppy(indices, position.array, 3, null, 3 * budget, 0.1)
          if (coarse.length) indices = coarse
        } else if (kind === 5 && far) {
          // The young tree has many separate, curled leaves. Keep a
          // diamond per leaf on seedlings and one in three on taller trees.
          indices = []
          for (let i = 0; i < position.count; i += 39 * (name === 'Seed' ? 1 : 3)) {
            indices.push(i + 1, i + 18, i + 20, i + 20, i + 18, i + 37)
          }
        } else if (cards) {
          // Keep the original branch tips and thin out the sprays. Widen
          // those that survive so the crown stays full against the sky.
          indices = indices.filter((_, i) => Math.floor(i / 6) % 3 === 1)
        } else if (budget && indices.length > 3 * budget) {
          ;[indices] = opt.simplify(indices, position.array, 3, 3 * budget, far ? 0.08 : 0.01, ['Prune'])
        }
        const remap = new Map()
        for (const i of indices) {
          if (!remap.has(i)) {
            remap.set(i, pos.length / 3)
            const v = p(i)
            if (cards) {
              const middle = p(i & ~3).lerp(p((i & ~3) + 2), 0.5)
              v.lerp(middle, shadow ? 0.4 : -0.39)
            }
            pos.push(...v.multiply(scale).toArray())
            if (coords) uv.push(2 * kind + coords.getX(i), 1 - coords.getY(i))
            else uv.push(2 * kind, 0)
            for (const c of [tint.getX(i), tint.getY(i), tint.getZ(i)]) color.push(Math.min(255, Math.round(c * 127.5)))
            // A whole leaf or spray shares one autumn drop time across
            // levels of detail, the standing tree, its shadow and its fall.
            const leaf = Math.floor(i / (kind === 4 ? 4 : 39))
            color.push(kind === 4 || kind === 5 ? (leaf * 149 + 47) % 251 : 255)
          }
          ix.push(remap.get(i))
        }
      }
      const g = new T.BufferGeometry()
      g.setAttribute('position', new T.Float32BufferAttribute(pos, 3))
      g.setAttribute('uv', new T.Float32BufferAttribute(uv, 2))
      g.setAttribute('color', new T.Uint8BufferAttribute(color, 4, true))
      g.setIndex(ix)
      g.computeVertexNormals()
      const mesh = new T.Mesh(g, material)
      mesh.name = name + (shadow ? 'Shadow' : far ? 'Far' : '')
      scene.add(mesh)
    }
    const size = (x, y, z = x) => new T.Vector3(x, y, z)
    for (let form = 0; form < 6; form++) {
      const seed = 136 + form * 17
      const whole = tree(2, seed, 1, true)
      const { stump, branches, logs } = tree(2, seed, 1)
      const [limbs, leaves] = branches.children
      for (const far of [false, true]) {
        const parts = [[whole.stump.children[0], 0, far ? 92 : 0],
          [whole.branches.children[0], 0, far ? 172 : 0], [leaves, 4]]
        const crown = [[limbs, 0, far ? 172 : 0], [leaves, 4]]
        await model('Beech' + form, parts, size(0.82, 0.76), far)
        // Separate branches and foliage only for the brief felling animation.
        await model('Crown' + form, crown, size(0.82, 0.76), far)
        if (far) await model('Crown' + form, crown, size(0.82, 0.76), true, true)
        // The small opaque silhouettes cover the dense core of each spray
        // without sampling hundreds of cutouts in the sun shadow pass.
        if (far) await model('Beech' + form, parts, size(0.82, 0.76), true, true)
      }
      if (!form) {
        await model('Stump', [[stump.children[0], 0], [stump.children[1], 1]], size(1, 1))
        const [trunk, ends] = logs[0].children
        const center = logs[0].userData.center.negate().toArray()
        for (const part of [trunk, ends]) part.geometry.translate(...center)
        await model('Log', [[trunk, 0], [ends, 1]], size(0.86, 0.97))
      }
    }
    for (const sapling of [true, false]) {
      const [stem, leaves] = juvenile(sapling).group.children
      for (const far of [false, true]) {
        await model(sapling ? 'Seed' : 'Young',
          [[stem, 0, far ? 102 : 820], [leaves, 5, far ? 244 : 3050]],
          sapling ? size(1, 1) : size(0.86, 0.84), far)
      }
    }
    for (let i = 0; i < 3; i++) {
      const [worn, ends, moss] = deadwood(i).group.children
      for (const far of [false, true]) {
        await model('Wood' + (i + 1), [[worn, 2, far ? 116 : 1150],
          [ends, 1, far ? 44 : 410], [moss, 3, far ? 78 : 1500]],
        [size(0.59, 0.78), size(0.64, 0.84), size(0.62, 0.81)][i], far)
      }
    }
    for (let i = 0; i < 3; i++) {
      const rock = art.stone(i)
      for (const far of [false, true]) {
        await model('Rock' + i, [[rock, 8, far ? 48 : 0]], size(1, 1), far)
      }
    }
    // Up close the world and the hand share models/85.glb directly.
    await model('Bench', [[art.workshop()[0], 8, 1600]], size(1, 1), true)
    // Keep leaf and fruit origins identical through growth and harvest.
    for (const [type, name] of ['Bramble', 'Strawberry'].entries()) {
      const { body, berries } = plant(type)
      for (const far of [false, true]) {
        await model(name, [[body, 6, 480]], size(1, 1), far)
        await model(name + 'Fruit', [[berries, 7, 180]], size(1, 1), far)
      }
    }
    // A single folded leaf, using the existing foliage material and atlas.
    const leaf = new T.BufferGeometry()
    leaf.setAttribute('position', new T.Float32BufferAttribute([
      -0.13, 0, 0, 0, 0.035, -0.063, 0.13, 0, 0, 0, 0.035, 0.063,
    ], 3))
    leaf.setAttribute('uv', new T.Float32BufferAttribute([0, .5, .5, 0, 1, .5, .5, 1], 2))
    leaf.setAttribute('tint', new T.Float32BufferAttribute(Array(12).fill(0.94), 3))
    leaf.setIndex([0, 1, 2, 0, 2, 3])
    await model('Leaf', [[new T.Mesh(leaf), 5]], size(1, 1))
    const data = await new GLTFExporter().parseAsync(scene, { binary: true })
    const reader = new FileReader()
    const result = new Promise(resolve => { reader.onload = () => resolve(reader.result) })
    reader.readAsDataURL(new Blob([data]))
    await save('grove.glb', await result)
  })
} finally {
  await browser.close()
}
