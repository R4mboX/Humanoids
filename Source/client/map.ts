import { TILE, WINDOW, type Marker, type Tile, type MapPacket } from '../shared/atlas.js'
import { column, clamp, type World } from '../shared/world.js'
import type { Body } from '../shared/move.js'

// Compute relief only where the server has supplied discovery bits.
// Keep raster tiles separate from the 3D world and its chunk cache.
const tones = [
  '91 38%',
  '111 33%',
  '135 23%',
  '46 48%',
  '235 10%',
  '213 38%',
  '41 57%',
  '',
  '',
  '',
  '121 36%',
]
const lightness = [51, 45, 43, 66, 50, 84, 71, 0, 0, 0, 33]
function raster(w: World, tx: number, tz: number, bits: string) {
  const c = document.createElement('canvas')
  c.width = c.height = TILE
  const g = c.getContext('2d')!,
    mask = atob(bits)
  for (let i = 0; i < TILE * TILE; i++) {
    if (!(mask.charCodeAt(i >> 3) & (1 << (i & 7)))) continue
    const x = i % TILE,
      z = Math.floor(i / TILE)
    const t = column(w, tx * TILE + x, tz * TILE + z)
    const h = t.y - w.sea
    g.fillStyle =
      t.y < t.water
        ? 'hsl(188 54% ' + Math.max(28, 60 - (t.water - t.y) * 2.6) + '%)'
        : 'hsl(' +
          tones[t.biome] +
          ' ' +
          clamp(lightness[t.biome] + (h - 10) * 0.68 + (t.y % 5 === 0 ? -3 : 0), 26, 96) +
          '%)'
    g.fillRect(x, z, 1, 1)
  }
  return c
}

const colors = ['#ff9b80', '#a4daff', '#d7afff', '#ffca7b', '#f4accc']
export class WorldMap {
  private canvas: HTMLCanvasElement
  private g: CanvasRenderingContext2D
  private tiles = new Map<string, HTMLCanvasElement>()
  private pending = new Map<string, Tile>()
  private markers: Marker[] = []
  private center = { x: 0, z: 0 }
  private scale = 7
  private view = ''
  private timer = 0
  private observer: ResizeObserver
  private width = 0
  private height = 0
  private frame = 0
  private events = new AbortController()
  constructor(
    private root: HTMLElement,
    private w: World,
    private player: Body,
    private send: (t: string, v: object) => void,
  ) {
    root.innerHTML = `<div class="chart"><canvas aria-label="Erkundetes Gelände"></canvas>
   <div class="north">N<svg viewBox="0 0 24 28"><path fill="#ffe5a0" d="M12 1L22 26 12 20 2 26Z"/><path fill="#bd8566" d="M12 1V20L2 26Z"/></svg></div>
   <div class="zoom"><button aria-label="Vergrößern">+</button><button aria-label="Verkleinern">−</button></div>
   <output></output></div><div class="mapbar"><button class="home">➤ &nbsp; Zentrieren</button>
   <div class="roster"></div><small>Ziehen zum Verschieben · Mausrad zum Zoomen</small></div>`
    const canvas = (this.canvas = root.querySelector('canvas')!)
    this.g = canvas.getContext('2d')!
    const [plus, minus, home] = root.querySelectorAll('button')
    plus.onclick = () => this.zoom(1.4)
    minus.onclick = () => this.zoom(1 / 1.4)
    home.onclick = () => this.focus(player)
    canvas.onwheel = (e) => {
      e.preventDefault()
      this.zoom(e.deltaY < 0 ? 1.2 : 1 / 1.2, e.offsetX - this.width / 2, e.offsetY - this.height / 2)
    }
    const options = { signal: this.events.signal }
    let drag: { id: number; locked: boolean; type: string } | undefined
    // Keep the native position separate from the clamped menu cursor. Some
    // browsers report zero movement on the first event after unlocking.
    let nativeX = 0,
      nativeY = 0
    const remember = (e: PointerEvent) => {
      nativeX = e.clientX
      nativeY = e.clientY
    }
    const stop = () => {
      if (drag && canvas.hasPointerCapture(drag.id)) canvas.releasePointerCapture(drag.id)
      drag = undefined
    }
    const start = (e: PointerEvent) => {
      if (e.isTrusted) {
        remember(e)
        if (document.pointerLockElement) return // Wait for the menu hit test.
        canvas.setPointerCapture(e.pointerId)
      }
      drag = { id: e.pointerId, locked: !!document.pointerLockElement, type: e.pointerType }
    }
    window.addEventListener(
      'pointerdown',
      (e) => {
        if (
          e.button === 0 &&
          e.isPrimary &&
          (e.target === canvas || (document.pointerLockElement && e.isTrusted))
        )
          start(e)
      },
      options,
    )
    window.addEventListener(
      'pointermove',
      (e) => {
        const locked = !!document.pointerLockElement
        // Count only the forwarded event under pointer lock.
        if (locked && e.isTrusted) {
          remember(e)
          return
        }
        // A second mouse button changes state via pointermove instead of pointerdown.
        if (!locked && e.target === canvas && e.pointerType === 'mouse' && e.button === 0 && e.buttons & 1)
          return start(e)
        if (!drag || drag.type !== e.pointerType) return
        const switched = drag.locked !== locked
        if (!switched && e.pointerId !== drag.id) return
        if (!(e.buttons & 1)) return stop()
        if (switched) {
          drag.id = e.pointerId
          drag.locked = locked
          if (!locked) canvas.setPointerCapture(e.pointerId)
        }
        const relative = locked || (switched && (e.movementX || e.movementY))
        this.center.x -= (relative ? e.movementX : e.clientX - nativeX) / this.scale
        this.center.z -= (relative ? e.movementY : e.clientY - nativeY) / this.scale
        if (!locked) remember(e)
        this.schedule()
      },
      options,
    )
    window.addEventListener(
      'pointerup',
      (e) => {
        if (e.button === 0 && drag?.type === e.pointerType) stop()
      },
      options,
    )
    window.addEventListener('pointercancel', stop, options)
    window.addEventListener('blur', stop, options)
    canvas.onlostpointercapture = (e) => {
      if (drag?.id === e.pointerId && !document.pointerLockElement && !canvas.hasPointerCapture(e.pointerId))
        stop()
    }
    document.addEventListener(
      'visibilitychange',
      () => {
        if (document.hidden) stop()
      },
      options,
    )
    this.observer = new ResizeObserver(() => this.resize())
    this.observer.observe(canvas)
    this.focus(player)
    this.resize()
  }
  private resize() {
    this.width = this.canvas.clientWidth
    this.height = this.canvas.clientHeight
    const dpr = Math.min(devicePixelRatio, 2)
    this.canvas.width = this.width * dpr
    this.canvas.height = this.height * dpr
    this.g.setTransform(dpr, 0, 0, dpr, 0, 0)
    this.zoom(1)
  }
  private zoom(f: number, x = 0, y = 0) {
    const old = this.scale
    this.scale = clamp(old * f, Math.max(this.width, this.height) / ((WINDOW - 1) * TILE), 24)
    this.center.x += x * (1 / old - 1 / this.scale)
    this.center.z += y * (1 / old - 1 / this.scale)
    this.schedule()
  }
  private focus(p: { x: number; z: number }) {
    this.center = { x: p.x, z: p.z }
    this.schedule()
  }
  close() {
    this.events.abort()
    this.observer.disconnect()
    cancelAnimationFrame(this.frame)
    clearTimeout(this.timer)
    this.send('atlas', { view: null })
    this.root.replaceChildren()
  }
  receive(m: MapPacket) {
    for (const tile of m.tiles ?? []) this.pending.set(tile[0] + ',' + tile[1], tile)
    if (m.markers) {
      this.markers = m.markers
      const list = this.root.querySelector('.roster')!
      list.replaceChildren(
        ...this.markers.map((p, i) => {
          const b = document.createElement('button')
          b.style.color = colors[i % colors.length]
          b.textContent = '◆ ' + p.name
          b.onclick = () => this.focus(p)
          return b
        }),
      )
    }
    this.schedule()
  }
  private schedule() {
    if (!this.frame)
      this.frame = requestAnimationFrame(() => {
        this.frame = 0
        this.draw()
      })
  }
  private draw() {
    const { g, width: w, height: h, scale: s, center } = this
    const left = center.x - w / (2 * s),
      top = center.z - h / (2 * s)
    const x = Math.floor(left / TILE),
      z = Math.floor(top / TILE)
    const view = { x, z, w: Math.ceil((left + w / s) / TILE) - x, h: Math.ceil((top + h / s) / TILE) - z }
    const id = JSON.stringify(view)
    if (id !== this.view && !this.timer) {
      this.send('atlas', { view })
      this.view = id
      this.timer = window.setTimeout(() => {
        this.timer = 0
        this.schedule()
      }, 130)
    }
    const X = (a: number) => Math.round((a - left) * s),
      Z = (b: number) => Math.round((b - top) * s)
    // Spread large explored regions over frames to keep dragging responsive.
    const deadline = performance.now() + 5
    for (const [key, [tx, tz, bits]] of this.pending) {
      this.pending.delete(key)
      this.tiles.set(key, raster(this.w, tx, tz, bits))
      if (performance.now() > deadline) break
    }
    if (this.pending.size) this.schedule()
    g.clearRect(0, 0, w, h)
    g.imageSmoothingEnabled = false
    for (let i = x; i < x + view.w; i++)
      for (let j = z; j < z + view.h; j++) {
        const k = i + ',' + j,
          tile = this.tiles.get(k),
          a = X(i * TILE),
          b = Z(j * TILE)
        const dx = X((i + 1) * TILE) - a,
          dz = Z((j + 1) * TILE) - b
        if (tile) {
          g.drawImage(tile, a, b, dx, dz)
          this.tiles.delete(k)
          this.tiles.set(k, tile)
        }
        g.strokeStyle = '#e3edff12'
        g.strokeRect(a + 0.5, b + 0.5, dx, dz)
        g.fillStyle = '#ddf2ff55'
        g.fillRect(a - 1, b - 1, 3, 3)
      }
    while (this.tiles.size > WINDOW ** 2 * 2) this.tiles.delete(this.tiles.keys().next().value!)
    g.font = 'bold 13px system-ui'
    g.textAlign = 'center'
    const labels: { x: number; y: number; half: number }[] = []
    this.markers.forEach((p, i) => {
      const a = X(p.x + 0.5),
        b = Z(p.z + 0.5)
      if (a < 0 || b < 0 || a > w || b > h) return
      const color = colors[i % colors.length]
      g.fillStyle = color
      g.strokeStyle = '#241f37'
      g.lineWidth = 2
      g.beginPath()
      g.moveTo(a, b - 9)
      g.lineTo(a + 8, b)
      g.lineTo(a, b + 9)
      g.lineTo(a - 8, b)
      g.closePath()
      g.fill()
      g.stroke()
      const half = g.measureText(p.name).width / 2 + 9
      const x = clamp(a, half, w - half)
      let y = b - 26
      while (labels.some((l) => Math.abs(l.x - x) < half + l.half && Math.abs(l.y - y) < 24)) y -= 25
      if (y < 12) y = b + 26
      labels.push({ x, y, half })
      g.fillStyle = '#161930e6'
      g.beginPath()
      g.roundRect(x - half, y - 11, half * 2, 22, 6)
      g.fill()
      g.fillStyle = color
      g.fillText(p.name, x, y + 5)
    })
    const p = this.player
    g.save()
    g.translate(X(p.x), Z(p.z))
    g.rotate(-p.yaw)
    g.beginPath()
    g.arc(0, 0, 17, 0, Math.PI * 2)
    g.fillStyle = '#25213e69'
    g.fill()
    g.beginPath()
    g.moveTo(0, -15)
    g.lineTo(10, 11)
    g.lineTo(0, 6)
    g.lineTo(-10, 11)
    g.closePath()
    g.lineWidth = 3
    g.strokeStyle = '#2c2543'
    g.stroke()
    g.fillStyle = '#fff0ab'
    g.fill()
    g.restore()
    this.root.querySelector('output')!.textContent =
      'X ' + Math.floor(center.x) + '   Z ' + Math.floor(center.z)
  }
}
