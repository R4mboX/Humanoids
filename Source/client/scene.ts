import { Workbenches } from './stations.js'
import { benchId } from '../shared/items.js'
import { sample, report, automatic, type Region, weatherTime } from '../shared/climate.js'
import { flash } from './bolt.js'
import { Woods } from './woods.js'
import * as T from 'three'
import { Meadow } from './meadow.js'
import { Precipitation } from './precipitation.js'
import { Figures } from './figures.js'
import { palette, skyShader, terrainShader } from './shaders.js'
import { id, items, wet, solid } from '../shared/items.js'
import {
  index,
  calendar,
  column,
  decode,
  key,
  H,
  clamp,
  type World,
  type Read,
  type Pos,
  hash,
} from '../shared/world.js'
import { type Body, type Hit, eye, placement, buildError } from '../shared/move.js'
import { ambience, tone } from './audio.js'
import { Hands, type Gesture } from './hands.js'
type Chunk = {
  a: Uint16Array
  ver: number
  tops?: Uint8Array
  openings?: number[]
  group?: T.Group
  grass?: Float32Array
  rev: number
  far?: boolean
}
export type Options = {
  resolution: number
  sensitivity: number
  fov: number
  brightness: number
  radius: number
  scale: number
  motion: boolean
  grass?: number
  flashes: boolean
  keys: Record<string, string>
}
const sides = [
  [1, 0],
  [-1, 0],
  [0, 1],
  [0, -1],
]
const corners = [
  [-1, -1],
  [1, -1],
  [-1, 1],
  [1, 1],
]
const neighbors = [...sides, ...corners]
function dispose(g: T.Group) {
  g.removeFromParent()
  for (const m of g.children) if (m instanceof T.Mesh) m.geometry.dispose()
}
export class Stage {
  hands = new Hands()
  scene = new T.Scene()
  // Terrain has its own shader. Standard materials on characters and props
  // need the equivalent daylight, skylight and atmospheric range.
  private keyLight = new T.DirectionalLight(0xffedcd)
  private skyLight = new T.HemisphereLight(0xe4eeff, 0xd4bbb4)
  private modelFog = new T.Fog(0xffffff, 20, 60)
  stations = new Workbenches(this.scene)
  forest = new Woods(this.scene)
  camera = new T.PerspectiveCamera(73, 1, 0.04, 380)
  renderer = new T.WebGLRenderer({ antialias: false, powerPreference: 'high-performance' })
  skyParams = palette()
  sky = new T.Mesh(new T.SphereGeometry(290, 32, 20), skyShader(this.skyParams))
  meadow = new Meadow(this.scene, this.skyParams)
  land = terrainShader(this.skyParams)
  water = terrainShader(this.skyParams, true)
  private fracturedLand = terrainShader(this.skyParams, false, true)
  private fracturedGlass = terrainShader(this.skyParams, true, true)
  private damaged?: T.Group
  aim = new T.LineSegments(
    new T.EdgesGeometry(new T.BoxGeometry(1.008, 1.008, 1.008)),
    new T.LineBasicMaterial({ color: 0xfff8d3 }),
  )
  nearby: Pos[] = []
  previewMatrix = new T.Matrix4()
  ghost = new T.InstancedMesh(
    new T.BoxGeometry(0.998, 0.998, 0.998),
    new T.MeshBasicMaterial({ transparent: true, opacity: 0.38, depthWrite: false }),
    8,
  )
  cache = new Map<string, Chunk>()
  jobs = new Set<string>()
  waiting = new Set<string>()
  workers: Worker[] = []
  ready: any[] = []
  sparks: { obj: T.Points<T.BufferGeometry, T.PointsMaterial>; age: number }[] = []
  figures: Figures
  last = 0
  counter = 0
  rain = new Precipitation()
  wetTime = -1
  boltKey = -1
  wetAmount = 0
  skyClock = calendar(0, Date.now())
  region?: Region
  get control() {
    return this.region?.c ?? automatic
  }
  conditions = report(
    { id: '', name: '', anchor: 0, seed: 0, gen: 4, sea: 29, scale: 1, spawn: { x: 0, y: 0, z: 0 } },
    0,
    0,
    automatic,
    0,
  )
  constructor(
    public parent: HTMLElement,
    public config: World,
    public opt: Options,
    public send: (t: string, v?: object) => void,
  ) {
    const scene = this.scene
    scene.add(this.keyLight, this.skyLight)
    scene.fog = this.modelFog
    this.get.loaded = (x, z) => this.cache.has(key(x, z))
    this.forest.attach(this.get)
    this.figures = new Figures(scene, parent)
    const canvas = this.renderer.domElement
    canvas.id = 'world'
    parent.prepend(canvas)
    // Opaque terrain writes depth first, so the sky shader runs only on visible sky.
    this.sky.renderOrder = 5
    this.ghost.frustumCulled = false
    scene.add(this.sky, this.aim, this.ghost, this.rain.mesh)
    this.resize()
    addEventListener('resize', () => this.resize())
    for (let i = 0; i < 2; i++) {
      const worker = new Worker('/mesh-worker.js', { type: 'module' })
      worker.onmessage = ({ data }) => {
        this.workers.push(worker)
        this.waiting.delete(data.k)
        if (this.cache.get(data.k)?.rev === data.rev) this.ready.push(data)
      }
      this.workers.push(worker)
    }
  }
  resize() {
    this.meadow.dirty = true
    this.renderer.setPixelRatio(
      clamp(this.opt.resolution / 100, 0.5, 1) *
        Math.min(devicePixelRatio, this.opt.radius <= 2 ? 0.85 : this.opt.radius <= 4 ? 1.2 : 1.55),
    )
    this.renderer.setSize(innerWidth, innerHeight)
    this.camera.aspect = innerWidth / innerHeight
    this.camera.fov = this.opt.fov
    this.camera.updateProjectionMatrix()
  }
  get: Read = (x: number, y: number, z: number) => {
    if (y >= H) return 0
    if (y < 0) return 18
    if (this.stations.at(x, y, z)) return benchId
    return this.cache.get(key(x, z))?.a[index(x, y, z)] ?? 18
  }
  dirty(k: string) {
    const a = this.cache.get(k)
    if (a) {
      this.jobs.add(k)
      a.rev = ++this.counter
    }
  }
  on(m: any) {
    if (m.worldId && m.worldId !== this.config.id) return
    if (m.t === 'forget') this.forest.delete(m.k)
    if (m.t === 'forest' || m.t === 'chunk') this.forest.set(m.k, m.trees || [])
    if (m.t === 'forest') return
    if (m.t === 'block' && m.ver <= (this.cache.get(m.k)?.ver ?? -1)) return
    if (m.t === 'chunk' && m.ver < (this.cache.get(m.k)?.ver ?? -1)) return
    const k = m.k,
      c = this.cache.get(k)
    if (m.t === 'frame') {
      this.nearby = m.players
      this.figures.update(m)
      return
    }
    if (m.t === 'block') {
      if (!c || m.ver !== c.ver + 1) {
        this.send('sync', { k })
        return
      }
      c.a[m.idx] = m.n
      c.ver = m.ver
      this.dirty(k)
    } else if (m.t === 'forget' || m.t === 'chunk') {
      if (c?.group) dispose(c.group)
      this.jobs.delete(k)
      this.cache.delete(k)
      if (c?.grass?.length) this.meadow.dirty = true
      if (m.t === 'chunk') {
        this.cache.set(k, { a: decode(m.data), ver: m.ver, rev: 0 })
        this.dirty(k)
      }
    } else return
    const [x, z] = k.split(',').map(Number)
    for (const [a, b] of neighbors) {
      const n = [x + a, z + b].join(',')
      if (
        m.t === 'block' &&
        ((a > 0 && m.idx % 16 !== 15) ||
          (a < 0 && m.idx % 16 !== 0) ||
          (b > 0 && ((m.idx >> 4) & 15) !== 15) ||
          (b < 0 && ((m.idx >> 4) & 15) !== 0))
      )
        continue
      this.dirty(n)
    }
  }
  private detailRange() {
    return Math.max(40, (this.opt.grass || 0) + 15)
  }
  meshMs = 0
  mesh(p: Body) {
    const start = performance.now()
    for (const [k, c] of this.cache) {
      if (c.far === undefined || this.jobs.has(k)) continue
      const [x, z] = k.split(',').map(Number)
      const d = Math.hypot(x * 16 + 8 - p.x, z * 16 + 8 - p.z)
      if (c.far ? d < this.detailRange() - 2 : d > this.detailRange() + 4) this.dirty(k)
    }
    for (let i = 0; i < 3 && this.ready.length; i++) {
      if (i && performance.now() - start > 1) break
      const d = this.ready.shift()!,
        c = this.cache.get(d.k)
      if (!c || d.rev !== c.rev) continue
      const g = new T.Group()
      const [cx, cz] = d.k.split(',').map(Number)
      g.userData.x = cx * 16 + 8
      g.userData.z = cz * 16 + 8
      for (const [b, mat] of [
        [d.land, this.land],
        [d.liquid, this.water],
      ] as const) {
        if (!b.ix.length) continue
        const geo = new T.BufferGeometry()
        geo.setIndex(new T.BufferAttribute(b.ix, 1))
        geo.setAttribute('position', new T.BufferAttribute(b.pos, 3))
        geo.setAttribute('tint', new T.BufferAttribute(b.tint, 3))
        geo.setAttribute('info', new T.BufferAttribute(b.data, 4))
        if (b.currents) geo.setAttribute('currents', new T.BufferAttribute(b.currents, 4))
        geo.userData.ranges = d.ranges[b === d.land ? 0 : 1]
        geo.computeBoundingSphere()
        g.add(new T.Mesh(geo, mat))
      }
      if (c.grass?.length || d.grass.length) this.meadow.dirty = true
      c.grass = d.grass
      if (c.group) dispose(c.group)
      c.group = g
      c.tops = d.tops
      c.openings = d.openings
      this.lastEye.x = Infinity
      this.scene.add(g)
    }
    if (!this.jobs.size || !this.workers.length || this.ready.length > 6) return
    const distance = (k: string) => {
      const [x, z] = k.split(',').map(Number)
      return Math.hypot(x * 16 + 8 - p.x, z * 16 + 8 - p.z)
    }
    for (const k of [...this.jobs].sort((a, b) => distance(a) - distance(b))) {
      if (!this.workers.length) break
      if (this.waiting.has(k)) continue
      this.jobs.delete(k)
      const c = this.cache.get(k)
      if (!c) continue
      const [x, z] = k.split(',').map(Number)
      const edges = sides.map(([a, b]) => {
        const adjacent = this.cache.get([x + a, z + b].join(','))
        if (!adjacent) return null
        const edge = new Uint16Array(H * 16)
        for (let i = 0; i < edge.length; i++)
          edge[i] = adjacent.a[index(a ? (a > 0 ? 0 : 15) : i, i >> 4, b ? (b > 0 ? 0 : 15) : i)]
        return edge
      })
      // Each corner belongs to a diagonal chunk, not to either side strip.
      const diagonals = corners.map(([a, b]) => {
        const adjacent = this.cache.get([x + a, z + b].join(','))
        if (!adjacent) return null
        const stack = new Uint16Array(H)
        for (let y = 0; y < H; y++) stack[y] = adjacent.a[index(a > 0 ? 0 : 15, y, b > 0 ? 0 : 15)]
        return stack
      })
      this.waiting.add(k)
      c.far = distance(k) > this.detailRange()
      this.workers.pop()!.postMessage({
        far: c.far,
        k,
        blocks: c.a,
        rev: c.rev,
        sides: edges,
        diagonals,
        seed: this.config.seed,
      })
    }
  }
  particles(p: Pos, n: number, chip = false) {
    if (!this.opt.motion || this.sparks.length >= 16) return
    const g = new T.BufferGeometry(),
      dots = new Float32Array(chip ? 15 : 36)
    for (let i = 0; i < dots.length; i++) dots[i] = (Math.random() - 0.5) * (chip ? 0.33 : 1)
    g.setAttribute('position', new T.BufferAttribute(dots, 3))
    const obj = new T.Points(
      g,
      new T.PointsMaterial({ color: items[id(n)]?.color ?? '#ffeab8', size: 0.082 }),
    )
    obj.position.copy(p)
    this.scene.add(obj)
    this.sparks.push({ obj, age: 0 })
  }
  animate(dt: number) {
    for (let i = this.sparks.length - 1; i >= 0; i--) {
      const s = this.sparks[i],
        p = s.obj
      s.age += dt
      p.scale.setScalar(1 + s.age * 1.7)
      p.material.size = 0.08 * (1 - s.age * 2)
      p.position.y += dt * (1.9 - 10 * s.age)
      if (s.age > 0.48) {
        p.removeFromParent()
        p.geometry.dispose()
        p.material.dispose()
        this.sparks.splice(i, 1)
      }
    }
  }
  covered(x: number, y: number, z: number) {
    const c = this.cache.get(key(x, z))
    if (!c?.tops) return true
    return c.tops[((Math.floor(z) & 15) + 1) * 18 + (Math.floor(x) & 15) + 1] > y
  }
  environment(p: Body, now: number, dt: number) {
    const u = this.skyParams,
      t = performance.now() / 1000
    const x = Math.floor(p.x),
      z = Math.floor(p.z),
      y = Math.floor(p.y + 1.6)
    if (now - this.last > 225 || this.last === 0 || this.last > now) {
      this.skyClock = calendar(this.config.anchor, now, this.control.offset, this.config.seasonShift)
      this.conditions = this.region
        ? sample(this.config, p.x, p.z, now, this.region)
        : report(this.config, p.x, p.z, this.control, now)
      this.last = now
    }
    const s = this.skyClock,
      w = this.conditions,
      night = 1 - s.day
    const inside = this.covered(p.x, p.y + 1.65, p.z),
      dive = wet(this.get(x, y, z))
    u.pulse.value = 0
    const weatherMs = now
    if ((w.storm || this.region?.horizon.some((n) => n > 1.3)) && this.control.speed > 0) {
      const event = Math.floor(weatherMs / 14000),
        seed = this.config.seed
      const chance = hash(event, 22, seed),
        style = chance < 0.6 ? 0 : chance < 0.9 ? 1 : 2
      const at = ((weatherMs % 14000) - 1200 - 6800 * hash(event, 1, seed)) / 1000
      const source = hash(event, 5, seed) * Math.PI * 2
      const fx = Math.round(x / 512) * 512 + 214 * Math.cos(source),
        fz = Math.round(z / 512) * 512 + 214 * Math.sin(source)
      const dir = Math.atan2(fz - p.z, fx - p.x),
        distance = Math.hypot(fx - p.x, fz - p.z)
      const bearing = dir - (style === 0 ? Math.atan(0.073) : 0)
      if (w.storm && at >= 0 && at < 1.5 && event !== this.wetTime) {
        this.wetTime = event
        for (const offset of style === 2 ? [-0.13, 0.18] : [style === 1 ? -0.03 : 0.073]) {
          const delay = Math.max(
            0,
            Math.hypot(distance, offset * distance, style === 1 ? distance * 0.56 : 0) / 343 +
              (style === 2 && offset > 0 ? 0.116 : 0) -
              at,
          )
          for (let i = 0; i < 7; i++)
            tone(36 + 7 * i, 0.09 / (1 + distance / 350), 2.1, 'triangle', delay + i * 0.04, 0, 'ambient')
        }
      }
      if (this.opt.flashes) {
        if (w.storm && at > -0.98 && at < 1.4 && this.boltKey !== event) {
          u.lightning.value?.dispose()
          u.lightning.value = flash(style, event % 10003)
          this.boltKey = event
        }
        if (at > 0 && at < 1.4) {
          const power = (q: number, r: number, tail: number) =>
            q <= 0
              ? 0
              : q < r
                ? 0.4 + 0.6 * Math.sin(((q / r) * Math.PI) / 2)
                : Math.exp(-Math.max(0, q - r - 0.033) / tail)
          const A =
            style === 0
              ? power(at, 0.101, 0.142) + 0.36 * power(at - 0.265, 0.022, 0.094)
              : style === 1
                ? power(at, 0.218, 0.268)
                : power(at, 0.107, 0.24)
          const B = style === 2 ? power(at - 0.116, 0.104, 0.163) : 0
          u.lightA.value = w.storm ? A : 0
          u.lightB.value = w.storm ? B : 0
          u.phase.value = at
          u.styleId.value = style
          u.pulse.value = Math.max(A, B) * (0.76 + 0.24 * hash(event, 47, seed))
          u.ion.value.set(style === 1 ? 0.695 : 0.425, style === 1 ? 0.488 : 0.675, 1)
          u.strike.value.set(Math.cos(bearing), Math.sin(bearing))
        }
      }
    }
    u.flow.value = column(this.config, x, z).flow
    u.quality.value = this.opt.radius - 2
    u.wind.value = this.opt.motion ? 1 : 0
    u.tm.value = t
    u.overcast.value = w.cloud
    u.damp.value = Math.max(w.snow ? 0 : this.wetAmount, w.wet)
    u.mistLevel.value = w.fog
    // Integrate the same advection field as the server, without multiplying time by changing wind.
    const sec = (weatherTime(this.control, now) - this.config.anchor) / 1000
    const driftX = 0.124 * sec + 165 * Math.sin(sec / 3400 + (this.config.seed % 12))
    const driftZ = 0.047 * sec + 296 * Math.sin(sec / 3800 + (this.config.seed % 12))
    u.drift.value.set(-driftX * 0.0015, -driftZ * 0.0015)
    const horizon = this.region?.horizon || []
    for (let i = 0; i < 4; i++) {
      const j = i * 2
      const dest = (horizon[j] || 0) * 0.64 + 0.18 * ((horizon[(j + 7) % 8] || 0) + (horizon[j + 1] || 0))
      u.fronts.value.setComponent(
        i,
        u.fronts.value.getComponent(i) + (dest - u.fronts.value.getComponent(i)) * Math.min(1, dt * 0.8),
      )
    }

    u.cloudShear.value.set(
      0.054 * Math.sin(t * 0.028 * u.wind.value),
      0.038 * Math.sin(t * 0.036 * u.wind.value),
    )
    u.brightness.value = this.opt.brightness
    u.climate.value = s.season
    u.prev.value = s.prev
    u.late.value = s.blend
    const dusk = clamp(1 - Math.abs(s.sun - 0.09) * 3.65)
    u.day.value = s.day
    u.dusk.value = dusk
    u.sun.value.set(Math.sin(((12 - s.hour) * Math.PI) / 12), s.sun * 0.57, -0.9).normalize()
    this.wetAmount += (w.amount - this.wetAmount) * Math.min(1, dt * 1.6)
    u.rain.value = this.wetAmount
    const cover = clamp(w.cover + (w.snow ? w.amount * 0.06 : 0))
    u.snow.value += (cover - u.snow.value) * (1 - Math.exp(-dt * 0.6))
    u.fogTint.value.setRGB(
      0.8 - 0.57 * night + 0.19 * dusk,
      0.91 - 0.64 * night - 0.22 * dusk,
      1 - 0.53 * night - 0.31 * dusk,
    )
    if (w.fog > 0.05)
      u.fogTint.value.lerp(
        night > 0.6 ? new T.Color(0.48, 0.57, 0.87) : new T.Color(1, 0.66, 0.81),
        w.fog * (night > 0.6 ? 0.43 : s.hour < 10 ? dusk * 0.56 : 0.04),
      )
    if (dive) u.fogTint.value.setRGB(0.07, 0.37, 0.45)
    u.fogTint.value.multiplyScalar(1 - 0.22 * w.cloud - 0.21 * this.wetAmount)
    u.fogRange.value = dive
      ? 13
      : this.opt.radius * 16 * (1 - 0.1 * night - 0.2 * this.wetAmount - 0.42 * w.fog)
    this.modelFog.color.copy(u.fogTint.value)
    this.modelFog.near = u.fogRange.value * 0.43
    this.modelFog.far = u.fogRange.value
    this.skyLight.color.setRGB(0.51 + 0.49 * s.day, 0.66 + 0.34 * s.day, 1)
    this.skyLight.intensity = (1.03 + 1.02 * s.day) * this.opt.brightness
    this.keyLight.position.copy(u.sun.value)
    this.keyLight.position.y = Math.max(0.5, Math.abs(s.sun))
    this.keyLight.intensity = (0.72 + 1.62 * s.day) * (1 - 0.37 * w.cloud) * this.opt.brightness
    this.sky.position.copy(this.camera.position)
    this.sky.visible = !dive
    this.scene.background = dive ? u.fogTint.value : null
    u.showers.value = w.snow || dive ? 0 : this.wetAmount
    const seconds = (weatherTime(this.control, now) - this.config.anchor) / 1000
    const angle = Math.atan2(w.dz, w.dx)
    const strength = this.opt.motion
      ? w.strength *
        (1.38 + 0.32 * Math.sin(seconds * 0.19 - x * 0.08 - z * 0.06) + 0.09 * Math.sin(seconds * 0.77))
      : 0
    const k = 1 - Math.exp(-dt * 2)
    u.breeze.value.x += (Math.cos(angle) * strength - u.breeze.value.x) * k
    u.breeze.value.y += (Math.sin(angle) * strength - u.breeze.value.y) * k
    u.gustTime.value = this.opt.motion ? seconds : 0
    this.rain.material.uniforms.gold.value = !w.snow && w.amount < 0.31 && w.cloud < 0.74 && s.day > 0.76
    this.rain.update(
      p.x,
      p.y + 1.6,
      p.z,
      t,
      dive ? 0 : this.wetAmount,
      w.snow,
      u.breeze.value,
      this.opt.radius >= 4,
      (a, h, b) => this.covered(a, h, b) || wet(this.get(Math.floor(a), Math.floor(h), Math.floor(b))),
    )
    let waterLevel = 0,
      pan = 0
    for (let i = -6; i <= 6; i += 2)
      for (let k = -6; k <= 6; k += 2)
        for (let h = -4; h <= 0; h++)
          if (wet(this.get(x + i, y + h, z + k))) {
            const level = 1 - Math.hypot(i, k) / 10
            if (level > waterLevel) {
              waterLevel = level
              pan = clamp((i * Math.cos(p.yaw) - k * Math.sin(p.yaw)) / 5, -1, 1)
            }
          }
    ambience(night > 0.5, w.snow ? 0 : this.wetAmount, waterLevel, inside, dive, y < this.config.sea, pan, {
      hour: s.hour,
      season: s.season,
      storm: w.storm,
      dusk,
      strength,
    })
  }
  // Select the program when aiming so the first swing never waits for compilation.
  private damage(hit: Hit | null, level: number) {
    const group = hit ? this.cache.get(key(hit.x, hit.z))?.group : undefined
    this.skyParams.damage.value.set(hit?.x ?? 0, hit?.y ?? -5, hit?.z ?? 0, level)
    if (group === this.damaged) return
    for (const mesh of this.damaged?.children ?? []) {
      if (mesh instanceof T.Mesh)
        mesh.material = mesh.material === this.fracturedGlass ? this.water : this.land
    }
    this.damaged = group
    for (const mesh of group?.children ?? []) {
      if (mesh instanceof T.Mesh)
        mesh.material = mesh.material === this.water ? this.fracturedGlass : this.fracturedLand
    }
  }
  // A solid cross-section anywhere between the eye and an entire opening
  // hides that opening. Test the whole footprint, never a single center ray.
  private occluded(e: Pos, x: number, z: number, low: number, high: number) {
    for (const t of [0.86, 0.64, 0.4, 0.22, 0.975, 0.94, 0.78, 0.52, 0.33, 0.13]) {
      const x0 = Math.floor(e.x + (x - e.x - 0.501) * t),
        x1 = Math.floor(e.x + (x - e.x + 0.501) * t)
      const z0 = Math.floor(e.z + (z - e.z - 0.501) * t),
        z1 = Math.floor(e.z + (z - e.z + 0.501) * t)
      const y0 = Math.floor(e.y + (low - e.y) * t - 0.001),
        y1 = Math.floor(e.y + (high - e.y) * t + 0.001)
      let blocked = true
      for (let i = x0; i <= x1 && blocked; i++)
        for (let j = z0; j <= z1 && blocked; j++) {
          const a = this.cache.get(key(i, j))?.a
          if (!a) {
            blocked = false
            break
          }
          for (let y = y1; y >= y0; y--)
            if (!solid(a[index(i, y, j)])) {
              blocked = false
              break
            }
        }
      if (blocked) return true
    }
    return false
  }
  // Cull only if the entire chunk lies outside every possible sight line
  // through an opening. Expand both footprints for edges and chunk seams.
  private lastEye = new T.Vector3(Infinity, Infinity, Infinity)
  private caves(e: Pos) {
    if (this.lastEye.x === e.x && this.lastEye.y === e.y && this.lastEye.z === e.z) return
    this.lastEye.set(e.x, e.y, e.z)
    const inside = this.covered(e.x, e.y, e.z)
    const points: number[] = []
    if (!inside)
      for (const c of this.cache.values()) {
        const a = c.openings
        if (a)
          for (let i = 0; i < a.length; i += 6) {
            if ((e.x - a[i]) * a[i + 4] + (e.z - a[i + 1]) * a[i + 5] < -0.01) continue
            if (!this.occluded(e, a[i], a[i + 1], a[i + 2], a[i + 3])) points.push(a[i], a[i + 1], a[i + 2])
          }
      }
    for (const c of this.cache.values()) {
      if (!c.group) continue
      const dx = c.group.userData.x - e.x,
        dz = c.group.userData.z - e.z
      let floor = inside ? 0 : H
      const farthest = Math.hypot(Math.abs(dx) + 8, Math.abs(dz) + 8)
      for (let i = 0; floor > 0 && i < points.length; i += 3) {
        const x = points[i] - e.x,
          z = points[i + 1] - e.z
        if (
          x < Math.min(0, dx) - 9 ||
          x > Math.max(0, dx) + 9 ||
          z < Math.min(0, dz) - 9 ||
          z > Math.max(0, dz) + 9
        )
          continue
        if (Math.abs(dx * z - dz * x) > Math.abs(dx) + Math.abs(dz) + 8 * (Math.abs(x) + Math.abs(z) + 2))
          continue
        // A ray entering above eye level can only climb. For a descending
        // ray project the lower lip to the farthest corner of this chunk.
        const low = points[i + 2]
        const near = Math.max(0.001, Math.hypot(x, z) - 0.51)
        const limit = low >= e.y ? low : e.y + (low - e.y) * Math.max(1, farthest / near)
        floor = Math.min(floor, Math.max(0, Math.floor(limit) - 1))
      }
      for (const obj of c.group.children) {
        const g = (obj as T.Mesh).geometry
        const count = g.userData.ranges[floor]
        obj.visible = count > 0
        g.setDrawRange(0, count)
      }
    }
  }
  draw(p: Body, hit: Hit | null, item: number, now: number, dt: number, gesture?: Gesture, view = p) {
    const start = performance.now()
    this.mesh(p)
    this.meshMs = Math.max(this.meshMs, performance.now() - start)
    this.animate(dt)
    const e = eye(view)
    this.caves(e)
    this.camera.position.set(e.x, e.y, e.z)
    this.camera.rotation.set(p.pitch, p.yaw, 0, 'YXZ')
    this.skyParams.grassReach.value = this.opt.grass || (this.opt.radius > 2 ? 25 : 15)
    this.meadow.update(this.camera, this.cache, this.opt.radius > 2, this.skyParams.grassReach.value)
    this.environment(p, now, dt)
    this.forest.draw(
      p,
      now,
      this.skyClock,
      this.skyParams.fogRange.value,
      this.skyParams.fogTint.value,
      this.skyParams.breeze.value,
      this.skyParams.snow.value,
      0.37 + 0.63 * this.skyClock.day + 0.13 * this.skyParams.pulse.value,
    )
    this.figures.draw(this.camera, performance.now() / 1000, dt, this.get)
    this.aim.visible = !!hit
    this.ghost.visible = false
    this.damage(hit, gesture?.damage ?? 0)
    if (hit) {
      this.aim.position.set(hit.x + 0.5, hit.y + 0.5, hit.z + 0.5)
      if (items[item]?.place && !gesture?.damage) {
        const cells = placement(hit, item)
        const error = buildError(p, this.get, cells, this.nearby)
        this.ghost.visible = true
        this.ghost.material.color.set(error ? '#ff5257' : items[item].color)
        const cell = cells[0]
        this.ghost.setMatrixAt(
          0,
          this.previewMatrix.makeTranslation(cell.x + 0.5, cell.y + 0.5, cell.z + 0.5),
        )
        this.ghost.count = 1
        this.ghost.instanceMatrix.needsUpdate = true
      }
    }
    this.renderer.render(this.scene, this.camera)
    if (gesture)
      this.hands.draw(
        this.renderer,
        this.camera.aspect,
        item,
        gesture,
        this.skyClock.day,
        this.opt.brightness,
      )
  }
}
