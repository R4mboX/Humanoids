// One-time art conversion from 0.3.29. The Godot export only needs the baked
// models and grip data, so it remains independent of the old Web renderer.
import { readFile, writeFile, mkdir } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { build } from 'esbuild'
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js'

const source = resolve(import.meta.dirname, '..')
const target = join(source, 'godot/world/models')
await mkdir(target, { recursive: true })

// Node provides Blob but the Three.js exporter uses this DOM adapter.
globalThis.FileReader = class {
  async readAsArrayBuffer(blob) {
    this.result = await blob.arrayBuffer()
    this.onloadend()
  }
}

const hands = await readFile(join(source, 'client/hands.ts'), 'utf8')
const result = await build({
  bundle: true, write: false, format: 'esm', platform: 'node',
  stdin: {
    loader: 'ts', resolveDir: join(source, 'client'),
    contents: hands + `
      import { workshop } from './workshop.js'
      import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
      export { tools }

      function bake(set: T.InstancedMesh, skip = 0) {
        const parts = []
        const matrix = new T.Matrix4(), tint = new T.Color()
        for (let i = skip; i < set.count; i++) {
          set.getMatrixAt(i, matrix)
          set.getColorAt(i, tint)
          const shape = set.geometry.clone().applyMatrix4(matrix)
          const data = new Float32Array(shape.attributes.position.count * 3)
          for (let j = 0; j < data.length; j += 3) tint.toArray(data, j)
          shape.setAttribute('color', new T.BufferAttribute(data, 3))
          parts.push(shape)
        }
        return new T.Mesh(mergeGeometries(parts), new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.82 }))
      }

      const [bench, hatchet, spade, hammer, blade] = workshop()
      export const shapes = {
        palm: bake(arm(), sleeveParts().length),
        fingers: bake(grasp()),
        sleeve: bake(model(sleeveParts(true))),
        83: hatchet, 84: hammer, 85: bench, 86: spade, 87: blade,
        92: heldFruit(92), 93: heldFruit(93)
      }
    `,
  },
})
const { shapes, tools } = await import('data:text/javascript;base64,' + Buffer.from(result.outputFiles[0].contents).toString('base64'))
await writeFile(join(source, 'contracts/grips.json'), JSON.stringify(tools, null, 2) + '\n')
for (const [name, shape] of Object.entries(shapes)) {
  shape.name = 'Model'
  const data = await new GLTFExporter().parseAsync(shape, { binary: true })
  await writeFile(join(target, name + '.glb'), new Uint8Array(data))
}
