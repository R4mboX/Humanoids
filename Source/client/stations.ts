import * as T from 'three'
import { Stations, footprint, type Bench } from '../shared/crafting.js'
import { workshop } from './workshop.js'

const [bench, axe, shovel, pick, sword] = workshop()
export const props = new Map([
  [85, bench],
  [83, axe],
  [84, pick],
  [86, shovel],
  [87, sword],
])

type Base = Pick<Bench, 'x' | 'y' | 'z' | 'turn'>
function place(object: T.Object3D, base: Base) {
  const [a, b] = footprint(base)
  object.position.set((a.x + b.x + 1) / 2, a.y, (a.z + b.z + 1) / 2)
  object.rotation.y = (base.turn * Math.PI) / 2
}

export class Workbenches extends Stations {
  private models = new Map<string, T.Object3D>()
  private ghost = new T.Group()
  private tint = new T.MeshBasicMaterial({ transparent: true, opacity: 0.48, depthWrite: false })
  constructor(private scene: T.Scene) {
    super()
    this.ghost.visible = false
    const model = bench.clone()
    model.material = this.tint
    this.ghost.add(model)
    const tile = new T.BoxGeometry(0.965, 0.017, 0.965)
    for (const x of [-0.5, 0.5]) {
      const cell = new T.Mesh(tile, this.tint)
      cell.position.set(x, 0.012, 0)
      this.ghost.add(cell)
    }
    scene.add(this.ghost)
  }
  update(b: Bench, remove = false) {
    super.update(b, remove)
    const old = this.models.get(b.uid)
    if (remove) {
      old?.removeFromParent()
      this.models.delete(b.uid)
    } else if (!old) {
      const model = bench.clone()
      place(model, b)
      this.models.set(b.uid, model)
      this.scene.add(model)
    }
  }
  preview(plan?: { base: Base; valid: boolean }) {
    this.ghost.visible = !!plan
    if (!plan) return
    place(this.ghost, plan.base)
    this.tint.color.setHex(plan.valid ? 0x6acaff : 0xff434b)
  }
}
