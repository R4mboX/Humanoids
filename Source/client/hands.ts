import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js'
import { tools, mountTool, type Hold } from './tools.js'
import { pick } from '../shared/forest.js'
import { heldFruit } from './berries.js'
import { props } from './stations.js'
import * as T from 'three'
import { B, items, shovel, sword } from '../shared/items.js'

export type Gesture = {
  bite: number
  damage: number
  lift: number
  swing: number
  follow: number
  motion: boolean
  bob: number
}

// One batch per moving piece. Local Y points up, the player looks along -Z.
const unit = new T.BoxGeometry()
const material = new T.MeshLambertMaterial()
type Box = [number, number, number, number, number, number, number, number?, number?, number?]
function model(parts: Box[], geometry = unit) {
  const mesh = new T.InstancedMesh(geometry, material, parts.length)
  const pose = new T.Object3D(),
    color = new T.Color()
  parts.forEach(([x, y, z, w, h, d, c, angle, yaw, pitch], i) => {
    pose.position.set(x, y, z)
    pose.rotation.set(pitch ?? 0, yaw ?? 0, angle ?? 0)
    pose.scale.set(w, h, d)
    pose.updateMatrix()
    mesh.setMatrixAt(i, pose.matrix)
    mesh.setColorAt(i, color.setHex(c))
  })
  return mesh
}
function sleeveParts(gripping = false): Box[] {
  const sleeve = 0x327378
  return [
    [0, -0.015, gripping ? 0.6 : 0.435, 0.169, 0.17, gripping ? 0.89 : 0.56, sleeve],
    [0, -0.008, 0.26, 0.177, 0.18, 0.072, 0x458789],
    [0, -0.008, 0.211, 0.181, 0.18, 0.03, 0xffcf77],
    [0, -0.008, 0.169, 0.177, 0.18, 0.056, 0x1f494e],
    gripping ? [0, 0, 0.094, 0.113, 0.117, 0.101, 0xdda076] : [0, 0, 0.098, 0.132, 0.134, 0.09, 0xc78564],
    [-0.09, 0.009, 0.166, 0.013, 0.046, 0.039, 0xf5c679],
    [0, 0.084, 0.27, 0.09, 0.006, 0.02, 0xffe6aa],
    [0, 0.084, 0.27, 0.024, 0.007, 0.08, 0xffe6aa],
  ]
}
function arm() {
  const parts = sleeveParts()
  parts.push(
    [0, 0, 0.008, 0.157, 0.157, 0.166, 0xeaae81],
    [-0.079, 0.023, 0.005, 0.054, 0.084, 0.093, 0xf6bb8e, -0.19],
  )
  for (let j = 0; j < 3; j++)
    parts.push([(j - 1) * 0.049, 0.011, -0.065, 0.047, 0.142, 0.054, j === 1 ? 0xf9bd8f : 0xf1b585])
  return model(parts)
}
function grasp() {
  // The thumb lies over the tips on the inside of the right fist. Leave
  // a channel along local Y for the grip, right through to the little finger.
  const parts: Box[] = [
    [0.061, 0, 0.015, 0.063, 0.143, 0.113, 0xe7a475, 0, 0.09],
    [0.022, -0.003, 0.062, 0.125, 0.132, 0.06, 0xe2a073, 0, -0.12],
    [-0.043, 0.027, 0.065, 0.073, 0.084, 0.066, 0xf0af81, -0.23, -0.36],
    [-0.072, 0.052, 0.033, 0.049, 0.046, 0.074, 0xf7ba8a, -0.15, 0.41, 0.39],
    [-0.085, 0.042, -0.014, 0.043, 0.043, 0.064, 0xf9bd90, 0.08, 0.01, -0.53],
    [-0.106, 0.038, -0.024, 0.005, 0.027, 0.03, 0xffd5aa, 0.08, 0.01, -0.53],
  ]
  for (let i = 0; i < 4; i++) {
    const y = 0.055 - i * 0.037
    const h = i === 3 ? 0.032 : 0.037
    const tip = [0.006, 0.011, 0.007, 0.002][i]
    parts.push(
      [0.048, y, -0.038, 0.067, h, 0.054, 0xf2b689, 0, -0.75],
      [-0.002, y, -0.058, 0.078, h, 0.041, 0xe8a679, 0, -0.05],
      [-0.047, y, -0.039, 0.044, h, 0.058, 0xf5b98b, 0, -0.69],
      [-0.054, y, tip, 0.039, h, 0.057, 0xe8a87d, 0, 0.17],
    )
  }
  const bevel = new RoundedBoxGeometry(1, 1, 1, 1, 0.11)
  bevel.computeVertexNormals()
  return model(parts, bevel)
}

function held(n: number) {
  const fruit = heldFruit(n)
  if (fruit) {
    fruit.position.set(-0.018, 0.14, -0.024)
    return fruit
  }
  const prop = props.get(n)?.clone()
  if (prop) {
    const tool = tools[n]
    if (tool) return mountTool(prop, tool, tool.view.scale)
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
  private fist = arm()
  private fingers = grasp()
  private sleeve = model(sleeveParts(true))
  private swap?: { next: number; start: number; from: number[] }
  private subject?: T.Mesh
  private selected = -1
  private cache = new Map<number, T.Mesh>()
  private sun = new T.DirectionalLight(0xffedcb, 2.1)
  private fill = new T.HemisphereLight(0xfff6f0, 0xdeb89d, 1.9)
  constructor() {
    this.right.add(this.fist, this.fingers)
    this.sun.position.set(-2, 4, 2)
    this.scene.add(this.right, this.sleeve, this.sun, this.fill)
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
    this.fist.visible = !tools[n]
    this.fingers.visible = this.sleeve.visible = !!tools[n]
    this.fingers.scale.setScalar(n === pick ? 0.94 : 1)
    if (n === shovel) this.fingers.scale.set(0.9, 0.78, 0.9)
    if (this.subject) this.right.remove(this.subject)
    this.subject = undefined
    if (!n) return
    let m = this.cache.get(n)
    if (!m) {
      m = held(n)
      if (!tools[n]) m.rotation.y = -0.72
      this.cache.set(n, m)
    }
    this.subject = m
    this.right.add(m)
  }
  // Pass through a common grip before changing the mesh. In particular, a
  // new long handle must never inherit the shovel's sideways rotation.
  private change(n: number, motion: boolean, now: number) {
    if (!motion || !tools[n] || !tools[this.selected]) this.swap = undefined
    else if (this.swap?.next !== n && this.selected !== n) {
      const { position: p, rotation: r } = this.right
      const arm = this.sleeve.rotation
      this.swap = { next: n, start: now, from: [p.x, p.y, p.z, r.x, r.y, r.z, arm.x, arm.y] }
    }
    if (this.swap) {
      const elapsed = now - this.swap.start
      if (this.swap.next !== n || elapsed >= 110) this.swap = undefined
      else if (elapsed < 45) return
    }
    this.equip(n)
  }
  private pose(hold: Hold, g: Gesture, aspect: number, now: number) {
    const { rest, lift, contact, follow } = hold
    const width = T.MathUtils.clamp(aspect, 1.4, 2.18)
    const portrait = T.MathUtils.clamp((1.4 - aspect) / 0.82, 0, 1)
    const reach = g.swing + g.follow
    // Draw the raised tool inwards on narrow screens, clear of the clock.
    const raised = this.selected === shovel ? 0 : g.lift
    const inset = (width - 16 / 9) * (0.25 - 0.28 * reach) - Math.max(0, 16 / 9 - width) * 0.15 * raised
    const diagonal = this.selected === sword
    const value = (i: number) =>
      rest[i] +
      (lift[i] - rest[i]) * g.lift +
      (contact[i] - rest[i]) * g.swing +
      (follow[i] - rest[i]) * g.follow
    const wrist = this.right
    wrist.position.set(
      value(0) + inset + portrait * (diagonal ? 0 : 0.042),
      value(1) + g.bob + portrait * (diagonal ? 0.024 : -0.012),
      value(2),
    )
    wrist.rotation.set(value(3), value(4), value(5), 'YXZ')
    const arm = this.sleeve.rotation
    arm.set(0.56 + 0.13 * g.lift - 0.152 * reach, 0.57 + 0.324 * reach, 0.37 * wrist.rotation.z, 'YXZ')
    if (this.swap) {
      const { start, from } = this.swap
      const elapsed = now - start
      const out = elapsed < 45
      const blend = out
        ? T.MathUtils.smoothstep(elapsed, 0, 45)
        : 1 - T.MathUtils.smoothstep(elapsed, 45, 110)
      const mix = (i: number, target: number, mid: number) =>
        T.MathUtils.lerp(out ? from[i] : target, mid, blend)
      const p = wrist.position,
        r = wrist.rotation
      p.set(mix(0, p.x, 0.47), mix(1, p.y, -0.255), mix(2, p.z, -1.145))
      r.set(mix(3, r.x, -0.17), mix(4, r.y, 0.4), mix(5, r.z, -0.12), 'YXZ')
      arm.set(mix(6, arm.x, 0.56), mix(7, arm.y, 0.57), 0.37 * r.z, 'YXZ')
    }
    // Attach the sleeve at the heel of the palm, with less roll than the hand.
    this.sleeve.position.set(0.025, 0, 0.033).applyQuaternion(wrist.quaternion).add(wrist.position)
  }
  draw(renderer: T.WebGLRenderer, aspect: number, n: number, g: Gesture, day: number, brightness: number) {
    const now = performance.now()
    this.change(n, g.motion, now)
    const hold = tools[n]?.view
    const zoom = hold ? Math.min(1, aspect / 1.4) : 1
    if (aspect !== this.camera.aspect || zoom !== this.camera.zoom) {
      this.camera.zoom = zoom
      this.camera.aspect = aspect
      this.camera.updateProjectionMatrix()
    }
    this.sun.intensity = (1.03 + day * 1.35) * brightness
    this.fill.intensity = (1.48 + day * 0.48) * brightness
    this.fill.color.setRGB(0.48 + 0.52 * day, 0.6 + 0.34 * day, 1)
    const edge = Math.min(0.76, aspect * 0.337)
    const { swing, lift } = g
    if (hold) {
      this.pose(hold, g, aspect, now)
    } else {
      // Keep the knuckles to the right of the reticle even with a block equipped.
      this.right.position.set(
        edge * (1 + 0.05 * lift - 0.54 * swing) + (n ? 0.07 : 0) * swing,
        -0.29 + g.bob + 0.48 * lift + 0.05 * swing,
        -1.02 + 0.04 * lift - 0.035 * swing,
      )
      this.right.rotation.set(
        0.49 + 0.65 * lift - 0.32 * swing,
        0.31 - 0.19 * lift + 0.36 * swing,
        -0.21 + 0.48 * lift - 0.52 * swing,
        'XYZ',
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
