import * as T from 'three'
import { character } from './character.js'
import type { Bag } from '../shared/items.js'
import { glyph } from './glyph.js'
import { protection } from '../shared/equipment.js'
const blank = [
  'M4 18V10a8 8 0 0 1 16 0v8l-4 3v-8H8v8zM4 10h16M12 3v7',
  'M4 4 9 2l3 4 3-4 5 2 2 6-4 2-1 9H7l-1-9-4-2zM7 16h10',
  'M5 3h14l2 18h-7l-2-10-2 10H3zM5 7h14',
  'M8 2h10v11l3 4v4H3v-4l5-3zM8 6h10M4 17h17',
]
export function gearCells(gear: Bag) {
  return blank
    .map((path, i) => {
      const name = ['Helm', 'Brust', 'Beine', 'Füße'][i] + ' · +' + protection[i]
      return `<button title="${name}" aria-label="${name}" class="cell ${gear[i] ? 'worn' : ''}" data-gear="${i}">${gear[i] ? glyph(88 + i) + '<small>+' + protection[i] + '</small>' : '<svg viewBox="0 0 24 24"><path d="' + path + '"/></svg>'}</button>`
    })
    .join('')
}
class Portrait {
  renderer = new T.WebGLRenderer({ alpha: true, antialias: true })
  scene = new T.Scene()
  camera = new T.OrthographicCamera(-1, 1, 1, -1, 0.1, 50)
  figure = character()
  yaw = -0.38
  constructor() {
    const sun = new T.DirectionalLight(0xffefd7, 2.25),
      rim = new T.DirectionalLight(0xffd691, 2.1)
    sun.position.set(-4, 7, 5)
    rim.position.set(1, 3, -4)
    this.scene.add(sun, rim, new T.HemisphereLight(0xfffaff, 0xffdbcd, 1.98), this.figure.group)
    const canvas = this.renderer.domElement
    canvas.setAttribute('aria-label', '3D-Charakter, zum Drehen ziehen')
    let x: number | undefined
    canvas.onpointerdown = (e) => {
      if (e.isTrusted) canvas.setPointerCapture(e.pointerId)
      x = e.clientX
    }
    canvas.onpointermove = (e) => {
      if (x !== undefined) {
        this.yaw += (e.clientX - x) * 0.014
        x = e.clientX
        this.draw()
      }
    }
    canvas.onpointerup = canvas.onpointercancel = () => {
      x = undefined
    }
    new ResizeObserver(() => this.draw()).observe(canvas)
  }
  draw() {
    const { camera, renderer } = this
    const w = renderer.domElement.clientWidth,
      h = renderer.domElement.clientHeight
    if (!w || !h) return
    const span = Math.max(2.36, (1.56 * h) / w) / 2
    renderer.setPixelRatio(Math.min(2, window.devicePixelRatio))
    renderer.setSize(w, h, false)
    Object.assign(camera, { left: (-span * w) / h, right: (span * w) / h, top: span, bottom: -span })
    camera.position.set(0, 1.003 + Math.sin(0.135) * 9, Math.cos(0.135) * 9)
    camera.lookAt(0, 1.003, 0)
    camera.updateProjectionMatrix()
    this.figure.group.rotation.y = Math.PI + this.yaw
    renderer.render(this.scene, camera)
  }
}
let portrait: Portrait
export function showPortrait(root: HTMLElement, gear: Bag) {
  const view = (portrait ??= new Portrait())
  root.querySelector('#stage')!.append(view.renderer.domElement)
  root.querySelector<HTMLElement>('#turn')!.onclick = () => {
    view.yaw += Math.PI / 2
    view.draw()
  }
  root.querySelector<HTMLElement>('#expand')!.onclick = () => {
    root.classList.toggle('large')
    view.draw()
  }
  view.figure.dress(gear)
  view.draw()
}
