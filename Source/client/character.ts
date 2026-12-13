import * as T from 'three'
import { outfit } from './outfit.js'
import type { Bag } from '../shared/items.js'
const templates = outfit()
export function character() {
  const [group, helmet, body, legs, boots] = templates.map((o) => o.clone())
  const [
    torso,
    head,
    scarf,
    eyeA,
    legA,
    armA,
    handA,
    eyeB,
    legB,
    armB,
    handB,
    details,
    cuffB,
    shoeB,
    cuffA,
    shoeA,
    face,
  ] = group.children
  group.add(helmet)
  const [chest, shoulderB, shoulderA] = body.children
  group.add(chest)
  const pieces = [[helmet], [chest, shoulderB, shoulderA], [...legs.children], [...boots.children]]
  function joint(x: number, y: number, ...parts: T.Object3D[]) {
    const pivot = new T.Group()
    pivot.position.set(x, y, 0)
    group.add(pivot)
    for (const part of parts) {
      part.position.sub(pivot.position)
      pivot.add(part)
    }
    return pivot
  }
  const neck = joint(0, 1.3, head, eyeA, eyeB, face, helmet)
  const feet = [
    joint(-0.146, 0.61, legA, shoeA, pieces[2][1], pieces[3][1]),
    joint(-0.37, 1.18, armA, handA, cuffA, shoulderA),
    joint(0.146, 0.61, legB, shoeB, pieces[2][0], pieces[3][0]),
    joint(0.37, 1.18, armB, handB, cuffB, shoulderB),
  ]
  const label = document.createElement('span')
  label.className = 'nametag'
  const dress = (gear: Bag) => pieces.forEach((list, i) => list.forEach((o) => (o.visible = !!gear[i])))
  dress([])
  return { group, feet, label, dress, neck, torso, scarf, details }
}
