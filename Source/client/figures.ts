import { heldFruit, bitePose } from './berries.js'
import { props } from './stations.js'
import { mountTool, tools, stroke } from './tools.js'
import { trace, type Body } from '../shared/move.js'
import type { Read } from '../shared/world.js'
import type { Bag } from '../shared/items.js'
import { character } from './character.js'
import * as T from 'three'
import { items, eatMs, sword, shovel } from '../shared/items.js'
import { hash } from '../shared/world.js'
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
type Player = Body & {
  id: string
  name: string
  gear?: Bag
  slot?: number
  slow: boolean
  swimming: boolean
  swingAt?: number
  eatingAt?: number
  mining: boolean
}
const cube = new T.BoxGeometry(0.23, 0.23, 0.23)
const blocks = new Map<number, T.Mesh>()
function heldItem(id: number) {
  const fruit = heldFruit(id)
  if (fruit) return fruit
  const prop = props.get(id)?.clone()
  if (prop) {
    const tool = tools[id]
    if (tool) return mountTool(prop, tool, 0.73)
    prop.scale.setScalar(id === 85 ? 0.21 : 0.73)
    prop.position.y = id === 85 ? 0 : -0.16
    prop.rotation.y = Math.PI / 2
    return prop
  }
  if (!blocks.has(id)) blocks.set(id, new T.Mesh(cube, new T.MeshLambertMaterial({ color: items[id].color })))
  return blocks.get(id)!.clone()
}
function avatar(obj: Player) {
  const rig = character()
  const grip = new T.Group()
  grip.position.set(0, -0.55, -0.16)
  rig.feet[3].add(grip)
  rig.group.rotation.y = obj.yaw
  rig.group.position.set(obj.x, obj.y, obj.z)
  const target = rig.group.position.clone()
  return {
    ...rig,
    grip,
    target,
    obj,
    slot: 0,
    stamp: 0,
    bite: 1,
    phase: 0,
    pace: 0,
    side: 0,
    forward: 0,
    land: 0,
    swim: 0,
    air: 0,
    strike: 1,
    stride: 0,
    crouch: 0,
  }
}
type Avatar = ReturnType<typeof avatar>
function pose(a: Avatar, dt: number) {
  const {
    group: g,
    feet: [left, arm, right, hand],
    obj: o,
  } = a
  const blend = 1 - Math.exp(-dt * 13)
  const turn = o.yaw - g.rotation.y
  g.rotation.y += Math.atan2(Math.sin(turn), Math.cos(turn)) * blend
  a.neck.rotation.x += (o.pitch * 0.64 - a.neck.rotation.x) * blend
  const dx = a.target.x - g.position.x,
    dz = a.target.z - g.position.z
  g.position.lerp(a.target, blend)
  const c = Math.cos(g.rotation.y),
    s = Math.sin(g.rotation.y)
  const step = Math.hypot(dx, dz) * blend
  const pace = Math.min(7, step / Math.max(0.001, dt))
  a.pace += (pace - a.pace) * blend
  const scale = (blend / Math.max(0.001, dt)) * 0.13
  a.side += ((dx * c - dz * s) * scale - a.side) * blend
  a.forward += ((-dx * s - dz * c) * scale - a.forward) * blend
  a.crouch += (Number(o.slow) - a.crouch) * blend
  a.swim += (Number(o.swimming) - a.swim) * blend
  a.air += (Number(!o.ground && !o.swimming) - a.air) * blend
  a.land *= Math.exp(-dt * 9)
  a.stride = (a.stride + step * (o.slow ? 3.5 : 2.55)) % (Math.PI * 2)
  a.phase += dt * (2 + a.pace * 1.1)
  const swing = Math.sin(a.stride) * (1 - a.air) * (1 - a.swim)
  const kick = Math.sin(a.phase) * a.swim
  const jump = a.air * T.MathUtils.clamp(o.vy * 0.08, -0.42, 0.58)
  const tool = tools[a.slot]
  const leg = a.forward * swing + jump + kick * 0.41
  const side = a.side * swing * 0.47
  left.rotation.set(leg + 0.21 * a.air, 0, side)
  right.rotation.set(-leg - 0.12 * a.air, 0, -side)
  arm.rotation.set(-leg * 0.81 + 0.8 * a.swim + 0.32 * a.air, 0, -side - 0.48 * a.air - 0.23 * a.swim)
  hand.rotation.set(
    leg * (tool ? 0.4 : 0.81) + 0.8 * a.swim + 0.32 * a.air + (tool ? 0.38 : a.slot ? 0.24 : 0),
    0,
    side + 0.48 * a.air + 0.23 * a.swim,
  )
  if (o.eatingAt) {
    a.strike = 1
    a.bite += (dt * 1000) / eatMs
    const lift = bitePose(a.bite)
    hand.rotation.x += (1.98 - hand.rotation.x) * lift
    hand.rotation.z += (-0.61 - hand.rotation.z) * lift
  } else if (a.strike < 1 || o.mining) {
    if (a.strike >= 1) a.strike = 0
    a.strike = Math.min(1, a.strike + (dt * 1000) / (tool?.duration ?? 330))
    if (tool) {
      const { lift, swing, follow } = stroke(tool, a.strike)
      const scoop = a.slot === shovel
      hand.rotation.x +=
        (scoop ? 0.38 : 1.65) * lift + (0.9 + o.pitch * 0.45) * swing + (scoop ? 1.21 : 0.52) * follow
      hand.rotation.z += a.slot === sword ? 0.37 * lift - 0.31 * swing - 0.59 * follow : -0.24 * swing
    } else {
      const arc = Math.sin(a.strike * Math.PI)
      hand.rotation.x += arc * (1.72 + o.pitch * 0.45)
      hand.rotation.z -= arc * 0.28
    }
  }
  g.rotation.x = -a.swim * 0.77 - a.crouch * 0.1
  g.scale.y = 1 - 0.12 * a.crouch - 0.1 * a.land
}
export class Figures {
  map = new Map<string, Avatar>()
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
    seen.clear()
    for (const obj of m.players as Player[]) {
      seen.add(obj.id)
      let a = this.map.get(obj.id)
      if (!a) {
        a = avatar(obj)
        this.map.set(obj.id, a)
        this.scene.add(a.group)
        this.parent.append(a.label)
        a.label.textContent = obj.name
      }
      a.target.set(obj.x, obj.y, obj.z)
      if (a.group.position.distanceToSquared(a.target) > 16) {
        a.group.position.copy(a.target)
        a.group.rotation.y = obj.yaw
        a.side = a.forward = a.pace = 0
      }
      if (!a.obj.ground && obj.ground && a.obj.vy < -1) a.land = 1
      a.obj = obj
      if (obj.eatingAt) a.bite = (m.now - obj.eatingAt) / eatMs
      if (a.slot !== (obj.slot ?? 0)) {
        a.slot = obj.slot ?? 0
        a.strike = 1
        const tool = tools[a.slot]
        a.grip.clear()
        // The avatar's arm hangs down from the shoulder. Keep the handle
        // inside its palm even when the arm swings forward.
        if (tool) {
          a.grip.position.set(0, -0.58, tool.crossbar ? -0.127 : -0.095)
          if (tool.crossbar) a.grip.rotation.set(-1.02, 0, -1.4)
          else if (a.slot === sword) a.grip.rotation.set(-1.52, 0, -0.29)
          else a.grip.rotation.set(-1.76, 0, 0)
        } else {
          a.grip.position.set(0, -0.55, -0.16)
          a.grip.rotation.set(0, 0, 0)
        }
        if (a.slot) a.grip.add(heldItem(a.slot))
      }
      if (obj.swingAt && obj.swingAt !== a.stamp) {
        a.stamp = obj.swingAt
        if (m.now - obj.swingAt < (tools[a.slot]?.duration ?? 330)) a.strike = 0
      }
      a.dress(obj.gear ?? [])
    }
    for (const [k, a] of this.map)
      if (!seen.has(k)) {
        this.scene.remove(a.group)
        a.label.remove()
        this.map.delete(k)
      }
  }
  draw(cam: T.Camera, t: number, dt: number, get: Read) {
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
    for (const a of this.map.values()) {
      pose(a, dt)
      const { label } = a
      const p = a.group.position.clone()
      p.y += 2.16 * a.group.scale.y
      // A label can project above a wall that still hides the player's face.
      const blocked = (offset: number) => {
        const direction = p.clone().sub(cam.position)
        direction.y -= offset
        const distance = direction.length()
        return !!trace(cam.position, direction.normalize(), get, distance)
      }
      const distance = p.distanceTo(cam.position)
      const visible = p.clone().project(cam)
      label.hidden =
        distance > 23 ||
        visible.z < 0 ||
        visible.z > 1 ||
        Math.abs(visible.x) > 1 ||
        Math.abs(visible.y) > 1 ||
        blocked(0) ||
        blocked(0.62 * a.group.scale.y)
      if (!label.hidden)
        label.style.transform =
          'translate(' +
          ((visible.x + 1) * innerWidth) / 2 +
          'px,' +
          ((1 - visible.y) * innerHeight) / 2 +
          'px) translateX(-50%)'
    }
  }
}
