import { axe } from '../shared/forest.js'
import { heldFruit } from './berries.js'
import { props } from './stations.js'
import * as T from 'three'
import { B, items } from '../shared/items.js'

export type Gesture = {
  bite: number
  damage: number
  lift: number
  swing: number
  bob: number
}

// One batch per moving piece. Local Y points up, the player looks along -Z.
const unit = new T.BoxGeometry()
const material = new T.MeshLambertMaterial()
type Box = [number, number, number, number, number, number, number, number?]
function model(parts: Box[]) {
  const mesh = new T.InstancedMesh(unit, material, parts.length)
  const pose = new T.Object3D(),
    color = new T.Color()
  parts.forEach(([x, y, z, w, h, d, c, angle], i) => {
    pose.position.set(x, y, z)
    pose.rotation.z = angle ?? 0
    pose.scale.set(w, h, d)
    pose.updateMatrix()
    mesh.setMatrixAt(i, pose.matrix)
    mesh.setColorAt(i, color.setHex(c))
  })
  return mesh
}
function arm(side: number) {
  const skin = 0xeaae81,
    sleeve = 0x327378
  const parts: Box[] = [
    [0, -0.015, 0.435, 0.169, 0.17, 0.56, sleeve],
    [0, -0.008, 0.26, 0.177, 0.18, 0.072, 0x458789],
    [0, -0.008, 0.211, 0.181, 0.18, 0.03, 0xffcf77],
    [0, -0.008, 0.169, 0.177, 0.18, 0.056, 0x1f494e],
    [0, 0, 0.098, 0.132, 0.134, 0.09, 0xc78564],
    [0, 0, 0.008, 0.157, 0.157, 0.166, skin],
    [-side * 0.079, 0.023, 0.005, 0.054, 0.084, 0.093, 0xf6bb8e, -side * 0.19],
    [-side * 0.09, 0.009, 0.166, 0.013, 0.046, 0.039, 0xf5c679],
    [0, 0.084, 0.27, 0.09, 0.006, 0.02, 0xffe6aa],
    [0, 0.084, 0.27, 0.024, 0.007, 0.08, 0xffe6aa],
  ]
  for (let j = 0; j < 3; j++)
    parts.push([side * (j - 1) * 0.049, 0.011, -0.065, 0.047, 0.142, 0.054, j === 1 ? 0xf9bd8f : 0xf1b585])
  return model(parts)
}
function held(n: number) {
  const fruit = heldFruit(n)
  if (fruit) {
    fruit.position.set(-0.018, 0.14, -0.024)
    return fruit
  }
  const prop = props.get(n)?.clone()
  if (prop) {
    if (n === axe) {
      // Rotate the model around the centre of its wrapped grip.
      prop.scale.setScalar(0.61 * 1.25)
      prop.rotation.set(-0.96, Math.PI / 2, 0)
      prop.position.set(0, -0.15 * prop.scale.y, 0).applyQuaternion(prop.quaternion)
      return prop
    }
    const scale = n === 85 ? 0.17 : 0.61
    prop.scale.setScalar(scale)
    prop.position.y = n === 85 ? 0.085 : -0.11
    prop.rotation.z = -0.16
    return prop
  }
  const c = parseInt(items[n].color.slice(1), 16)
  const parts: Box[] = [[0, 0, 0, 0.245, 0.245, 0.245, c]]
  if (n === B.Grass) parts.push([0, -0.024, 0, 0.246, 0.19, 0.246, 0x945a38])
  const m = model(parts)
  m.position.y = 0.125
  return m
}
export class Hands {
  private scene = new T.Scene()
  private camera = new T.PerspectiveCamera(54, 1, 0.025, 3)
  private right = new T.Group()
  private subject?: T.Mesh
  private selected = -1
  private cache = new Map<number, T.Mesh>()
  private sun = new T.DirectionalLight(0xffedcb, 2.1)
  private fill = new T.HemisphereLight(0xfff6f0, 0xdeb89d, 1.9)
  constructor() {
    this.right.add(arm(1))
    this.sun.position.set(-2, 4, 2)
    this.scene.add(this.right, this.sun, this.fill)
  }
  private blood = new T.InstancedMesh(unit, new T.MeshBasicMaterial({ color: 0xce1429 }), 9)
  private impact = new T.Vector3()
  private splashTime = -1
  splash() {
    this.splashTime = 0
  }
  private droplets() {
    if (this.splashTime < 0) return
    const t = performance.now()
    if (!this.splashTime) {
      this.splashTime = t
      this.scene.add(this.blood)
      this.impact.set(0, 0.06, -0.1).applyQuaternion(this.right.quaternion).add(this.right.position)
    }
    const age = (t - this.splashTime) / 340
    if (age >= 1) {
      this.scene.remove(this.blood)
      this.splashTime = -1
      return
    }
    const pose = new T.Object3D()
    for (let i = 0; i < this.blood.count; i++) {
      pose.position
        .set(Math.sin(i * 4) * 0.18, 0.14 + (i % 5) * 0.054 - 0.36 * age, Math.cos(i * 3) * 0.1)
        .multiplyScalar(age)
        .add(this.impact)
      pose.scale.setScalar((0.012 + (i % 3) * 0.004) * (1 - age))
      pose.updateMatrix()
      this.blood.setMatrixAt(i, pose.matrix)
    }
    this.blood.instanceMatrix.needsUpdate = true
  }
  private equip(n: number) {
    if (n === this.selected) return
    this.selected = n
    if (this.subject) this.right.remove(this.subject)
    this.subject = undefined
    if (!n) return
    let m = this.cache.get(n)
    if (!m) {
      m = held(n)
      if (n !== axe) m.rotation.y = -0.72
      this.cache.set(n, m)
    }
    this.subject = m
    this.right.add(m)
  }
  draw(renderer: T.WebGLRenderer, aspect: number, n: number, g: Gesture, day: number, brightness: number) {
    this.equip(n)
    if (aspect !== this.camera.aspect) {
      this.camera.aspect = aspect
      this.camera.updateProjectionMatrix()
    }
    this.sun.intensity = (1.03 + day * 1.35) * brightness
    this.fill.intensity = (1.48 + day * 0.48) * brightness
    this.fill.color.setRGB(0.48 + 0.52 * day, 0.6 + 0.34 * day, 1)
    const edge = Math.min(0.76, aspect * 0.337)
    const { swing, lift } = g
    // Keep the knuckles to the right of the reticle even with a block equipped.
    if (n === axe) {
      const narrow = T.MathUtils.clamp((1.2 - aspect) / 0.65, 0, 1)
      this.right.position.set(
        edge * (0.9 - 0.21 * swing) + narrow * 0.074,
        -0.29 + g.bob + 0.12 * lift + 0.05 * swing,
        -1.05,
      )
      this.right.rotation.set(
        0.68 + 0.28 * lift - 0.52 * swing,
        0.38 + 0.1 * lift - 0.14 * swing - 0.19 * narrow,
        -0.12 + 0.05 * lift - 0.15 * swing,
      )
    } else {
      this.right.position.set(
        edge * (1 + 0.05 * lift - 0.54 * swing) + (n ? 0.07 : 0) * swing,
        -0.29 + g.bob + 0.48 * lift + 0.05 * swing,
        -1.02 + 0.04 * lift - 0.035 * swing,
      )
      this.right.rotation.set(
        0.49 + 0.65 * lift - 0.32 * swing,
        0.31 - 0.19 * lift + 0.36 * swing,
        -0.21 + 0.48 * lift - 0.52 * swing,
      )
    }
    if (g.bite) {
      this.right.position.x += (0.075 - this.right.position.x) * g.bite
      this.right.position.y += 0.045 * g.bite
      this.right.position.z += 0.385 * g.bite
      this.right.rotation.x -= 0.4 * g.bite
      this.right.rotation.y += 0.53 * g.bite
      this.right.rotation.z += 0.48 * g.bite
    }
    this.droplets()
    renderer.autoClear = false
    renderer.info.autoReset = false
    renderer.clearDepth()
    renderer.render(this.scene, this.camera)
    renderer.info.autoReset = true
    renderer.autoClear = true
  }
}
