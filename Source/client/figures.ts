import * as T from 'three'
import { items } from '../shared/items.js'
import { hash } from '../shared/world.js'
const cube = new T.BoxGeometry()
const colors = new Map<string | number, T.MeshBasicMaterial>()
function part(
  group: T.Group,
  c: string | number,
  x: number,
  y: number,
  z: number,
  w: number,
  h: number,
  d: number,
) {
  if (!colors.has(c)) colors.set(c, new T.MeshBasicMaterial({ color: c }))
  const b = new T.Mesh(cube, colors.get(c))
  b.position.set(x, y, z)
  b.scale.set(w, h, d)
  group.add(b)
  return b
}
// A single instanced mesh for all loose blocks, with separate top and side shading.
function miniatures() {
  const geometry = new T.BoxGeometry(0.265, 0.265, 0.265, 5, 5, 5).toNonIndexed()
  const tint = []
  for (let i = 0; i < geometry.attributes.position.count; i++) {
    const y = geometry.attributes.normal.getY(i),
      x = geometry.attributes.normal.getX(i)
    const c = (y > 0 ? 1 : y < 0 ? 0.45 : x ? 0.68 : 0.84) * (0.76 + 0.31 * hash(Math.floor(i / 6), 7, 55))
    tint.push(c, c, c)
  }
  geometry.setAttribute('color', new T.Float32BufferAttribute(tint, 3))
  const mesh = new T.InstancedMesh(geometry, new T.MeshBasicMaterial({ vertexColors: true }), 128)
  mesh.frustumCulled = false
  mesh.count = 0
  return mesh
}
function model(m: any) {
  const group = new T.Group(),
    feet: T.Mesh[] = []
  const c = new T.Color().setHSL((parseInt(m.id.substring(0, 3), 16) % 360) / 360, 0.47, 0.49).getHex()
  const skin = 0xefad72
  part(group, c, 0, 0.91, 0, 0.55, 0.69, 0.36)
  part(group, skin, 0, 1.51, 0, 0.54, 0.51, 0.5)
  part(group, 0x70383a, 0, 1.76, 0.04, 0.62, 0.22, 0.59)
  part(group, 0xffbd63, 0, 1.23, -0.025, 0.63, 0.14, 0.49)
  for (const a of [-1, 1]) {
    part(group, 0x26263b, 0.122 * a, 1.51, -0.283, 0.078, 0.073, 0.035)
    feet.push(part(group, 0x2b2c45, 0.146 * a, 0.31, 0, 0.235, 0.62, 0.29))
    feet.push(part(group, c, 0.37 * a, 0.96, 0, 0.168, 0.52, 0.21))
    part(group, skin, 0.37 * a, 0.61, -0.04, 0.17, 0.2, 0.2)
  }
  const label = document.createElement('span')
  label.className = 'nametag'
  return { group, feet, label }
}
export class Figures {
  map = new Map<string, ReturnType<typeof model> & { target: T.Vector3; angle: number }>()
  private blocks = miniatures()
  private motion = new Map<
    string,
    { position: T.Vector3; target: T.Vector3; landed: boolean; material: number }
  >()
  private pose = new T.Object3D()
  private color = new T.Color()
  constructor(
    readonly scene: T.Scene,
    readonly parent: HTMLElement,
  ) {
    scene.add(this.blocks)
  }
  update(m: any) {
    const seen = new Set<string>()
    for (const d of m.drops) {
      const target = new T.Vector3(d.x, d.y, d.z)
      this.motion.set(d.uid, {
        target,
        position: this.motion.get(d.uid)?.position ?? target.clone(),
        landed: d.readyAt !== undefined,
        material: d.s.id,
      })
      seen.add(d.uid)
    }
    for (const key of this.motion.keys()) if (!seen.has(key)) this.motion.delete(key)
    let i = 0
    for (const block of this.motion.values())
      this.blocks.setColorAt(i++, this.color.set(items[block.material].color))
    if (this.blocks.instanceColor) this.blocks.instanceColor.needsUpdate = true
    for (const obj of m.players) {
      const key = obj.id
      seen.add(key)
      const target = new T.Vector3(obj.x, obj.y, obj.z)
      let a = this.map.get(key)
      if (!a) {
        a = { ...model(obj), target, angle: 0 }
        a.group.position.copy(target)
        this.scene.add(a.group)
        this.parent.append(a.label)
        this.map.set(key, a)
      }
      a.target = target
      a.angle = obj.yaw || 0
      a.label.textContent = obj.name
    }
    for (const [k, a] of this.map)
      if (!seen.has(k)) {
        this.scene.remove(a.group)
        a.label.remove()
        this.map.delete(k)
      }
  }
  draw(cam: T.Camera, t: number, dt: number) {
    let i = 0
    for (const d of this.motion.values()) {
      d.position.lerp(d.target, 1 - Math.exp(-dt * 20))
      this.pose.position.copy(d.position)
      if (d.landed) this.pose.position.y += 0.045 * Math.sin(t * 2.7 + i)
      this.pose.rotation.set(0, t * 1.1 + i, 0)
      this.pose.updateMatrix()
      this.blocks.setMatrixAt(i++, this.pose.matrix)
    }
    this.blocks.count = i
    if (i) this.blocks.instanceMatrix.needsUpdate = true
    for (const { group: g, feet, target, angle, label } of this.map.values()) {
      const moving = g.position.distanceToSquared(target) > 0.002
      g.position.lerp(target, 1 - Math.exp(-dt * 17))
      if (feet.length) {
        g.rotation.y += Math.sin(angle - g.rotation.y) * Math.min(1, dt * 18)
        feet.forEach(
          (f, i) =>
            (f.rotation.x = (i === 1 || i === 2 ? -1 : 1) * Math.sin(t * 11) * (moving ? 0.56 : 0.03)),
        )
      }
      const p = g.position.clone()
      p.y += 2
      p.project(cam)
      label.hidden = !label.textContent || p.z < 0 || p.z > 1 || cam.position.distanceTo(target) > 23
      if (!label.hidden)
        label.style.transform =
          'translate(' +
          ((p.x + 1) * innerWidth) / 2 +
          'px,' +
          ((1 - p.y) * innerHeight) / 2 +
          'px) translateX(-50%)'
    }
  }
}
