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
      import { outfit } from './outfit.js'
      import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
      export { tools }

      function bake(set: T.InstancedMesh, thumb = -1) {
        const parts = []
        const matrix = new T.Matrix4(), tint = new T.Color()
        for (let i = 0; i < set.count; i++) {
          set.getMatrixAt(i, matrix)
          set.getColorAt(i, tint)
          let shape = set.geometry.clone()
          if (i === thumb) {
            // Bevel in model units so that the thumb has a uniform radius.
            const pose = new T.Object3D()
            matrix.decompose(pose.position, pose.quaternion, pose.scale)
            shape = new RoundedBoxGeometry(...pose.scale.toArray(), 1, 0.005)
            shape.computeVertexNormals()
            pose.scale.setScalar(1)
            pose.updateMatrix()
            matrix.copy(pose.matrix)
          }
          shape.applyMatrix4(matrix)
          const data = new Float32Array(shape.attributes.position.count * 3)
          for (let j = 0; j < data.length; j += 3) tint.toArray(data, j)
          shape.setAttribute('color', new T.BufferAttribute(data, 3))
          parts.push(shape)
        }
        return new T.Mesh(mergeGeometries(parts), new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.82 }))
      }

      // The joints in character.ts group the original pieces by movement.
      // Keep independently equipped layers separate, merge the rest per joint.
      function suit() {
        const [base, helmet, body, legs, boots] = outfit()
        const [shirt, head, scarf, eyeL, legL, sleeveL, , eyeR, legR, sleeveR, ,
          details, cuffR, shoeR, cuffL, shoeL, face] = base.children
        const [chest, shoulderR, shoulderL] = body.children
        const result = new T.Group()
        const pigment = new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.88 })
        function part(name, ...meshes) {
          const geometry = meshes.map(mesh => {
            mesh.updateMatrix()
            const g = mesh.geometry.clone().applyMatrix4(mesh.matrix)
            g.deleteAttribute('uv')
            if (!g.attributes.color) {
              const data = new Float32Array(g.attributes.position.count * 3)
              const color = name.startsWith('Cloth') ? new T.Color(0xffffff) : mesh.material.color
              for (let i = 0; i < data.length; i += 3) color.toArray(data, i)
              g.setAttribute('color', new T.BufferAttribute(data, 3))
            }
            return g
          })
          const model = new T.Mesh(mergeGeometries(geometry), pigment)
          model.name = name
          result.add(model)
        }
        part('Cloth', shirt)
        part('Scarf', scarf, details)
        part('Head', head, eyeL, eyeR, face)
        part('Helmet', helmet)
        part('Chest', chest)
        for (const [i, side] of ['Left', 'Right'].entries()) {
          part('Cloth' + side, i ? sleeveR : sleeveL)
          if (i) part('CuffRight', cuffR)
          else part('CuffLeft', cuffL)
          part('Shoulder' + side, i ? shoulderR : shoulderL)
          part('Leg' + side, i ? legR : legL, i ? shoeR : shoeL)
          part('Shin' + side, legs.children[1 - i])
          part('Boot' + side, boots.children[1 - i])
        }
        return result
      }

      const [bench, hatchet, spade, hammer, blade] = workshop()
      export const shapes = {
        outfit: suit(),
        fingers: bake(grasp(), 3),
        sleeve: bake(model(sleeveParts(true))),
        83: hatchet, 84: hammer, 85: bench, 86: spade, 87: blade,
        92: heldFruit(92), 93: heldFruit(93)
      }
    `,
  },
})
const { shapes, tools } = await import('data:text/javascript;base64,' + Buffer.from(result.outputFiles[0].contents).toString('base64'))
const grips = JSON.parse(await readFile(join(source, 'contracts/grips.json'), 'utf8'))
const catalog = JSON.parse(await readFile(join(source, 'contracts/catalog.json'), 'utf8'))
Object.assign(grips, tools)
for (const item of catalog.items) {
  if (item.tool_base) grips[item.id] = {...grips[item.tool_base], duration: grips[item.id].duration}
}
await writeFile(join(source, 'contracts/grips.json'), JSON.stringify(grips, null, 2) + '\n')
for (const [name, shape] of Object.entries(shapes)) {
  shape.name = 'Model'
  const data = await new GLTFExporter().parseAsync(shape, { binary: true })
  await writeFile(join(target, name + '.glb'), new Uint8Array(data))
}
