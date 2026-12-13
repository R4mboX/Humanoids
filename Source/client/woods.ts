import { stone } from './stone.js'
import { plant } from './berries.js'
import { crop, regrowMs } from '../shared/berries.js'
import * as T from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import { tree, juvenile, deadwood, uniforms as u } from './botany.js'
import { Forest, stage, type Plant } from '../shared/forest.js'
import { clamp, type Pos, type calendar } from '../shared/world.js'

// Combine trunk segments, roots and limbs into a single draw for an intact tree.
// Keep the articulated model for the fall and individually exposed cut faces.
function standing(group: T.Group) {
  const joined = new T.Group(),
    parts: T.BufferGeometry[] = []
  group.updateMatrixWorld()
  const wood = (group.children[0].children[0] as T.Mesh).material
  group.traverseVisible((mesh) => {
    if (!(mesh instanceof T.Mesh)) return
    const g = mesh.geometry.clone().applyMatrix4(mesh.matrixWorld)
    if (mesh.material === wood) parts.push(g)
    else joined.add(new T.Mesh(g, mesh.material))
  })
  joined.add(new T.Mesh(mergeGeometries(parts), wood))
  return joined
}
const templates = new Map<string, T.Group>()
export class Woods extends Forest {
  private visible = new Map<Plant, { id: string; group: T.Group }>()
  constructor(private scene: T.Scene) {
    super()
  }
  draw(
    p: Pos,
    now: number,
    s: ReturnType<typeof calendar>,
    range: number,
    fog: T.Color,
    wind: T.Vector2,
    snow: number,
    light: number,
  ) {
    u.range.value = range
    u.light.value = light
    u.time.value = (now % 6000000) / 1000
    u.breeze.value.copy(wind)
    u.fog.value.set(fog.r, fog.g, fog.b)
    u.snow.value = snow
    const autumn = clamp(1 - s.next / 86400000)
    const weight = (season: number) =>
      (s.season === season ? s.blend : 0) + (s.prev === season ? 1 - s.blend : 0)
    u.season.value.set(
      weight(0),
      weight(2),
      weight(3) + weight(2) * (s.season === 2 ? 0.7 * autumn * autumn : 0.7),
    )
    const keep = new Set<Plant>()
    let allocated = false
    for (const list of this.values())
      for (const t of list) {
        const d = Math.hypot(p.x - t.x, p.z - t.z)
        if (d > range + 4) continue
        const a = stage(t),
          detail = t.fallen ? 1 : d < (range > 40 ? 10 : 6) ? 2 : d < range * 0.42 ? 1 : 0
        const id =
          t.kind === 6
            ? 'stone' + t.form
            : t.kind
              ? 'd' + t.kind
              : a === 2
                ? (t.fallen ? 'f' : 't') + t.form + detail
                : 's' + a
        let v = this.visible.get(t)
        if (v && v.id !== id) {
          this.scene.remove(v.group)
          this.visible.delete(t)
          v = undefined
        }
        if (!v) {
          let proto = templates.get(id)
          if (!proto) {
            if (allocated && !t.fallen) continue
            allocated = true
            if (t.kind === 6) {
              proto = new T.Group()
              proto.add(stone(t.form))
            } else
              proto = (
                crop(t.kind)
                  ? plant(t.kind - 4)
                  : t.kind
                    ? deadwood(t.kind - 1)
                    : a === 2
                      ? tree(2, 136 + t.form * 17, detail)
                      : juvenile(a === 0)
              ).group
            if (a === 2 && !t.fallen) proto = standing(proto)
            templates.set(id, proto)
          }
          const group = proto.clone()
          v = { id, group }
          this.visible.set(t, v)
          group.position.set(t.x, t.y, t.z)
          group.rotation.y = -t.angle
          group.scale.setScalar(t.size)
          this.scene.add(group)
        }
        if (crop(t.kind)) {
          v.group.children[1].visible = now >= (t.ripeAt ?? 0)
          v.group.scale.setScalar(
            t.planted !== undefined ? 0.23 + 0.77 * clamp((now - t.planted) / regrowMs) : 1,
          )
        }
        keep.add(t)
        if (!t.fallen) continue
        const [stump, hinge] = v.group.children
        const [branches, ...logs] = hinge.children[0].children
        const f = clamp((now - t.fallen) / 1450) ** 2
        stump.visible = !!t.stump
        stump.children[1].visible = true
        hinge.rotation.z = -f * (Math.PI / 2 - Math.atan(t.slope || 0))
        hinge.position.x = 0.85 * f
        // Release the canopy at impact. Keep the trunk in place while the crown settles.
        const impact = clamp((now - t.fallen - 1450) / 570)
        branches.position.y = 8 * impact
        branches.position.x = impact * 0.6
        branches.scale.setScalar(1 - impact)
        branches.visible = branches.scale.x > 0
        logs.forEach((g, i) => {
          g.visible = !((t.cuts || 0) & (1 << i))
          g.children[1].visible = true
        })
      }
    for (const [t, v] of this.visible)
      if (!keep.has(t)) {
        this.scene.remove(v.group)
        this.visible.delete(t)
      }
  }
}
