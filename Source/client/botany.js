import * as T from 'three'
const V = T.Vector3,
  PI = Math.PI,
  TAU = PI * 2
export function random(seed) {
  return () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
    return seed / 4294967296
  }
}
const clamp = (t) => Math.max(0, Math.min(1, t))
const rgb = (n) => [(n >> 16) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255]
const mul = (a, t) => a.map((v) => v * t)
const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * clamp(t))
function painted(w, h, draw) {
  const canvas = document.createElement('canvas')
  canvas.width = w
  canvas.height = h
  const g = canvas.getContext('2d')
  draw(g, random(63241))
  const tex = new T.CanvasTexture(canvas)
  tex.wrapS = tex.wrapT = T.RepeatWrapping
  tex.anisotropy = 4
  return tex
}
const bark = painted(512, 1024, (g, r) => {
  g.fillStyle = '#cac6bc'
  g.fillRect(0, 0, 512, 1024)
  function spot(x, y, w, h, tone, a = 0) {
    g.fillStyle = tone
    g.beginPath()
    g.ellipse(x, y, w, h, a, 0, TAU)
    g.fill()
  }
  for (let j = 0; j < 310; j++) {
    const x = r() * 512,
      y = r() * 1024
    const rr = r() * 27 + 4
    for (let i = 0; i < 36; i++)
      spot(
        x + (r() - 0.5) * rr * 1.1,
        y + (r() - 0.5) * rr * 2.7,
        r() * rr * 0.53,
        r() * rr * 0.55,
        j % 4 ? '#625d5009' : '#ffffff14',
      )
  }
  for (let i = 0; i < 21000; i++) {
    const x = r() * 512,
      y = r() * 1024
    g.fillStyle = i % 3 ? '#443e371e' : '#fffee438'
    g.fillRect(x, y, 1 + r() ** 4 * 9, 0.4 + r() * 2)
  }
  for (let i = 0; i < 330; i++) {
    let x = r() * 512,
      y = r() * 1024
    for (let j = 0; j < 8; j++) {
      spot(x, y, 1 + r() * 3, r() * 1.8, i % 2 ? '#55504139' : '#fbffe764')
      x += (r() - 0.5) * 8
      y += r() * 3
    }
  }
  for (const [x, y, w] of [
    [74, 650, 11],
    [216, 180, 17],
    [392, 431, 21],
    [426, 938, 8],
    [258, 840, 8],
    [51, 44, 6],
    [179, 493, 5],
  ]) {
    for (let j = 4; j > 0; j--) {
      let l = w * (0.6 + j * 0.19)
      g.lineWidth = j * 0.6
      g.strokeStyle = j % 2 ? '#575347b0' : '#ede7d7a5'
      g.beginPath()
      g.moveTo(x - 3 * l, y + l * 1.0)
      g.bezierCurveTo(x - l, y + l, x, y - l * 1.7, x + l * 2.7, y + l)
      g.stroke()
    }
    spot(x, y, w * 0.67, w * 0.88, '#655740', -0.38)
    spot(x + 1, y + 2, w * 0.56, w * 0.84, '#99856d', -0.38)
    spot(x + 2, y + 2, w * 0.37, w * 0.57, '#625841', -0.35)
    spot(x + 3, y, w * 0.22, w * 0.39, '#4e4436', -0.4)
  }
})
const cut = painted(256, 256, (g, r) => {
  for (let j = 200; j > 0; j--) {
    g.beginPath()
    g.fillStyle =
      j > 121
        ? '#877058'
        : j > 111
          ? '#fde2af'
          : j % 7 === 0
            ? '#b97446'
            : j % 7 === 1
              ? '#e7ac70'
              : '#f3c68c'
    for (let i = 0; i <= 120; i++) {
      let a = (TAU * i) / 120,
        b = j * (1 + 0.024 * Math.sin(5 * a) + 0.038 * Math.sin(3 * a + j / 56)) + 0.7 * r()
      g.lineTo(128 + Math.cos(a) * b, 128 + Math.sin(a) * b)
    }
    g.fill()
  }
  for (let i = 0; i < 8; i++) {
    g.save()
    g.translate(128, 128)
    g.rotate(r() * TAU)
    g.fillStyle = '#8c5c37'
    g.beginPath()
    g.moveTo(123, 1)
    g.lineTo(123, -2)
    g.lineTo(54 + 62 * r(), 1)
    g.fill()
    g.restore()
  }
})
function sprig(k) {
  return painted(384, 384, (g, r) => {
    function line(x, y, a, b, w, col) {
      g.strokeStyle = col
      g.lineWidth = w
      g.beginPath()
      g.moveTo(x, y)
      g.lineTo(a, b)
      g.stroke()
    }
    function leaf(x, y, a, len) {
      g.save()
      g.translate(x, y)
      g.rotate(a)
      const v = Math.floor(142 + 112 * r())
      g.fillStyle = 'rgb(' + v + ',' + v + ',' + v + ')'
      g.beginPath()
      g.moveTo(0, 0)
      g.bezierCurveTo(len * 0.19, -len * 0.42, len * 0.74, -len * 0.24, len, 0)
      g.bezierCurveTo(len * 0.74, len * 0.32, len * 0.12, len * 0.38, 0, 0)
      g.fill()
      line(0, 0, len * 0.87, 0, 0.8, '#f9ffe172')
      g.restore()
    }
    for (let j = 0; j < 17; j++) {
      let a = (TAU * j) / 17 + r() * 0.36,
        d = 70 + r() * 80
      let x = 192,
        y = 192
      for (let i = 1; i <= 6; i++) {
        const u = x + (Math.cos(a) * d) / 6,
          v = y + (Math.sin(a) * d) / 6
        line(x, y, u, v, 2.4 - i * 0.27, '#696969')
        if (i > 1) {
          for (let sign of [-1, 1])
            leaf(u, v, a + sign * (0.42 + 0.85 * r()), (23 + 24 * r()) * (k === 2 ? 0.8 : 1))
        }
        a += r() * 0.36 - 0.18
        x = u
        y = v
      }
      leaf(x, y, a, 27)
    }
  })
}
const leaves = [sprig(0), sprig(2)]
export const uniforms = {
  time: { value: 0 },
  breeze: { value: new T.Vector2() },
  light: { value: 1 },
  range: { value: 60 },
  season: { value: new V() },
  snow: { value: 0 },
  fog: { value: new V(0.8, 0.91, 1) },
}
function mat(texture, foliage = false) {
  return new T.ShaderMaterial({
    uniforms: { ...uniforms, atlas: { value: texture } },
    side: T.DoubleSide,
    vertexShader: `
 uniform float time,range; uniform vec2 breeze;
 attribute vec3 tint;
 varying vec3 spot; varying vec3 c; varying vec2 coord;varying float haze;
 void main(){
  vec3 p=(modelMatrix*vec4(position,1.)).xyz;
  c=tint;coord=uv;spot=p;
  float rear=smoothstep(4.,15.,distance(p,cameraPosition)); p.xz+=breeze*pow(max(0.,position.y)*.055,2.)*(.6+.4*sin(dot(p.xz,vec2(.13,.21))-time));
  c*=mix(vec3(1.),vec3(.69,.75,.73),rear);
  ${
    foliage
      ? `float wind=sin(p.x*.72+p.z*.48-time*1.58)+.47*sin(p.y*1.1+time*2.45-p.x);
   p.xz+=breeze*.13*wind;
   p.y+=.043*sin(p.x*3.+p.z*2.+time*3.1)*length(uv-.5);
   c*=1.+.037*wind;`
      : ''
  }
  float d=distance(cameraPosition,p);
  haze=smoothstep(.34*range,range,d);
  gl_Position=projectionMatrix*viewMatrix*vec4(p,1.);
 }`,
    fragmentShader: `
 uniform vec3 season;uniform float light,snow;uniform sampler2D atlas; uniform vec3 fog;
 varying vec3 spot; varying vec3 c;varying vec2 coord;varying float haze;
 void main(){
  vec4 tex=texture2D(atlas,coord);
  ${foliage ? 'if(tex.a<.43)discard;' : ''}
  vec3 color=tex.rgb*c;
 ${
   foliage
     ? `
 float leafCluster=sin(spot.x*3.+spot.z*1.9+spot.y)*.5+.5;
 if(season.z>.001&&leafCluster<season.z)discard;
 color=mix(color,color*vec3(1.24,1.17,.82),season.x);
 color=mix(color,mix(vec3(.79,.24,.062),vec3(1.,.75,.11),leafCluster)*(.27+color.g),season.y);`
     : `
 vec3 n=normalize(cross(dFdx(spot),dFdy(spot)));
 color=mix(color,vec3(.92,.97,1.),snow*smoothstep(.54,.91,n.y));`
 }
 color*=light;
  ${
    texture === bark
      ? `
  vec2 q=spot.xy+vec2(.21*spot.z,.65*spot.z);
  float mask=sin(q.x*4.+q.y*2.7)+sin(q.x*2.7-q.y*4.4)+.44*sin(q.y*13.+q.x*9.)+.36*sin(q.y*11.-q.x*8.);
  float shadow=.24+.23*smoothstep(-.4,.51,mask);
  color*=mix(vec3(1.),vec3(.44,.55,.63),shadow);
  `
      : ''
  }
  
  
  gl_FragColor=vec4(mix(color,fog*vec3(.90,.96,1.),haze),1.);
 }`,
  })
}
const wood = mat(bark),
  rings = mat(cut),
  green = leaves.map((t) => mat(t, true))
class Batch {
  pos = []
  col = []
  uv = []
  ix = []
  pt(p, c, u, v) {
    this.pos.push(p.x, p.y, p.z)
    this.col.push(...c)
    this.uv.push(u, v)
  }
  quad(a, b, c, d) {
    this.ix.push(a, b, d, b, c, d)
  }
  mesh(parent, m) {
    if (!this.pos.length) return
    const g = new T.BufferGeometry()
    for (const [key, a, d] of [
      ['position', this.pos, 3],
      ['tint', this.col, 3],
      ['uv', this.uv, 2],
    ])
      g.setAttribute(key, new T.Float32BufferAttribute(a, d))
    g.setIndex(this.ix)
    const mesh = new T.Mesh(g, m)
    parent.add(mesh)
    return mesh
  }
}
const up = new V(0, 1, 0),
  sun = new V(-0.68, 0.7, 0.25).normalize()
function tube(b, path, radii, n, stain = 1, style = 1, offset = 0) {
  let prev = new V(1, 0, 0),
    distance = offset
  for (let j = 0; j < path.length; j++) {
    const tang = path[Math.min(j + 1, path.length - 1)]
      .clone()
      .sub(path[Math.max(j - 1, 0)])
      .normalize()
    if (Math.abs(prev.dot(tang)) > 0.99) prev.set(0, 0, 1)
    const side = new V().crossVectors(tang, prev).normalize()
    const front = (prev = new V().crossVectors(side, tang).normalize())
    if (j) distance += path[j].distanceTo(path[j - 1])
    const base = b.pos.length / 3,
      pt = path[j]
    for (let i = 0; i <= n; i++) {
      let a = (TAU * i) / n
      const dir = front.clone().multiplyScalar(Math.cos(a)).addScaledVector(side, Math.sin(a))
      let flute = Math.sin(a * 5 + 0.4) + Math.sin(a * 3 + 1.5)
      let r = radii[j] * (1 + (0.022 + 0.078 * Math.exp(-Math.max(0, pt.y) * 2)) * flute)
      let p = pt.clone().addScaledVector(dir, r)
      let lit = 0.5 + 0.5 * dir.dot(sun),
        moss = clamp(1.13 - p.y * 1.14 + 0.26 * flute + 0.23 * Math.sin(p.x * 9 + p.y * 4))
      let light = 0.68 + 0.41 * lit + 0.26 * Math.max(0, dir.dot(sun)) + 0.029 * flute
      let c = mix([0.71, 0.76, 0.87], style === 2 ? [1.23, 1.15, 1.04] : [1.13, 1.09, 1], lit)
      c = mix(c, [0.49, 0.55, 0.25], moss * 0.87)
      b.pt(
        p,
        mul(c, light * stain * (1 - 0.32 * clamp((pt.y - 3) / 6))),
        (i / n) * (n >= 9 ? 1 : 0.5) + (style === 2 ? 0.41 : style === 0 ? 0.73 : 0),
        distance / (n >= 9 ? 5.3 : 2.6),
      )
      if (i && j) b.quad(base + i - n - 2, base + i - n - 1, base + i, base + i - 1)
    }
  }
}
function cap(b, p, r, n) {
  const start = b.pos.length / 3
  b.pt(p, [1, 1, 1], 0.5, 0.5)
  for (let i = 0; i <= n; i++) {
    const a = (TAU * i) / n,
      x = Math.cos(a),
      z = -Math.sin(a)
    b.pt(p.clone().add(new V(x * r, 0, z * r)), [1, 1, 1], 0.5 + 0.5 * x, 0.5 + 0.5 * z)
    if (i) b.ix.push(start, start + i, start + i + 1)
  }
}
const palettes = [
  [0x243d27, 0x598830, 0xc0dc4c],
  [0x162f23, 0x447731, 0xa9d844],
  [0x153539, 0x499c5b, 0xf5ff8b],
].map((p) => p.map(rgb))
export const sizes = [12.45, 15, 13.3]
export function tree(style, seed, detail = 2, standing = false) {
  const r = random(seed),
    range = (a, b) => a + (b - a) * r()
  const group = new T.Group(),
    stump = new T.Group(),
    hinge = new T.Group(),
    top = new T.Group(),
    branches = new T.Group()
  group.add(stump, hinge)
  hinge.position.y = 0.56
  hinge.add(top)
  top.position.y = -0.56
  top.add(branches)
  const woodMesh = new Batch(),
    leafMesh = new Batch(),
    root = new Batch(),
    cutMesh = new Batch()
  const tintSeed = 0.04 * Math.sin(seed)
  let h = sizes[style],
    R = [0.57, 0.428, 0.52][style],
    lowest = [3.05, 5.25, 2.7][style],
    width = [4.3, 3.8, 5.2][style]
  lowest = range(0.29, 0.5) * h
  width *= range(0.64, 1.15)
  const trunk = (y) => {
    let w = y / h,
      d = w * w
    return new V(
      (style === 2 ? 0.45 * Math.sin(w * 6) + w * 0.36 : 0.21 * Math.sin(w * 6)) * w +
        (0.25 + 5 * tintSeed) * d,
      y,
      (0.22 * Math.sin(9 * w) + 0.16) * w,
    )
  }
  const radius = (y) => R * (1 - (0.18 * y) / h - 0.78 * (y / (h * 0.95)) ** 3)
  const count = detail === 2 ? 16 : detail ? 9 : 6
  const end = h * 0.795
  const segments = Math.ceil((end - 0.56) / 2.35)
  const heights = [-0.2, 0.08, 0.32, 0.56]
  const widths = [R * 1.62, R * 1.42, R * 1.15, radius(0.56)]
  if (standing) {
    // Share each ring, its tangent and its bark coordinates across future cuts.
    for (let i = 1; i <= 2 * segments; i++) {
      const y = 0.56 + ((end - 0.56) * i) / (2 * segments)
      heights.push(y)
      widths.push(radius(y))
    }
    heights.push(h * 0.88, h * 0.975)
    widths.push(R * 0.25, 0.04)
  }
  tube(root, heights.map(trunk), widths, count, 1, style)
  if (detail) {
    for (let i = 0; i < 8; i++) {
      let a = (i * TAU) / 8 + 0.17 * r(),
        dir = new V(Math.cos(a), 0, Math.sin(a))
      let steps = [
        [0.52, 0.38],
        [0.94, 0.17],
        [1.68, 0.06],
        [range(2.1, 3.3), -0.06],
      ]
      tube(
        root,
        steps.map(([f, y]) =>
          dir
            .clone()
            .multiplyScalar(f * R)
            .add(new V(0, y, r() * 0.12)),
        ),
        [0.21, 0.17, 0.1, 0.025],
        6,
        0.86,
        style,
      )
    }
  }
  root.mesh(stump, wood)
  const logs = []
  if (!standing) {
    cap(cutMesh, trunk(0.56), radius(0.56), count)
    cutMesh.mesh(stump, rings).visible = false
    for (let i = 0; i < segments; i++) {
      let a = 0.56 + ((end - 0.56) * i) / segments,
        b = 0.56 + ((end - 0.56) * (i + 1)) / segments
      const log = new T.Group(),
        wb = new Batch(),
        cb = new Batch()
      const ys = [a, (a + b) * 0.5, b]
      tube(wb, ys.map(trunk), ys.map(radius), count, 1, style, a + 0.2)
      cap(cb, trunk(a), radius(a), count)
      cap(cb, trunk(b), radius(b), count)
      wb.mesh(log, wood)
      const ends = cb.mesh(log, rings)
      ends.visible = false
      log.userData = { a, b, ra: radius(a), rb: radius(b), center: trunk((a + b) * 0.5) }
      top.add(log)
      logs.push(log)
    }
    tube(
      woodMesh,
      [trunk(end), trunk(h * 0.88), trunk(h * 0.975)],
      [radius(end), R * 0.25, 0.04],
      count,
      0.96,
      style,
      end + 0.2,
    )
  }
  const pal = palettes[style]
  function tuft(point, rx, ry, rz, brightness, extra = 0) {
    const quantity = Math.ceil((detail === 2 ? 7 : detail ? 4 : 1) * rx * ry) + (detail ? 2 : 1)
    const golden = 2.39996323
    let bias = range(-0.105, 0.105) + brightness
    for (let j = 0; j < quantity; j++) {
      const u = (j / quantity) * 2 - 1 + (r() * 2) / quantity,
        theta = j * golden + seed * 0.27
      const n = new V(Math.sqrt(1 - u * u) * Math.cos(theta), u, Math.sqrt(1 - u * u) * Math.sin(theta))
      const p = point.clone().add(new V(rx * n.x, ry * n.y, rz * n.z).multiplyScalar(range(0.52, 1.03)))
      const size =
        (detail === 2 ? 0.85 : detail ? 1.11 : 1.43) * range(0.69, 1.19) * Math.min(1.14, 0.36 + rx * 0.61)
      const ang = range(0, TAU),
        tilt = range(0.06, 1.5)
      let ex = new V(Math.cos(ang), 0, Math.sin(ang)).multiplyScalar(size)
      let ey = new V(
        -Math.sin(ang) * Math.sin(tilt),
        Math.cos(tilt),
        Math.cos(ang) * Math.sin(tilt),
      ).multiplyScalar(size * range(0.68, 1.08))
      const l = leafMesh.pos.length / 3
      let light =
        bias -
        tintSeed * 0.7 +
        0.17 * n.dot(sun) +
        0.125 * u -
        (0.1 * p.x) / width +
        0.19 * (p.y / h - 0.55) +
        range(-0.05, 0.05)
      for (const [a, b] of [
        [-1, -1],
        [1, -1],
        [1, 1],
        [-1, 1],
      ]) {
        const q = p.clone().addScaledVector(ex, a).addScaledVector(ey, b)
        const t = clamp(light + 0.13 * (q.y - p.y) + 0.066 * (p.x - q.x) + extra)
        let color = t < 0.5 ? mix(pal[0], pal[1], t * 2) : mix(pal[1], pal[2], t * 2 - 1)
        leafMesh.pt(q, mul(color, 1.16), (a + 1) * 0.5, (b + 1) * 0.5)
      }
      leafMesh.quad(l, l + 1, l + 2, l + 3)
    }
  }
  const limbs = !detail ? 6 : style === 2 ? 11 : style === 1 ? 15 : 16
  for (let i = 0; i < limbs; i++) {
    const k = i / (limbs - 1),
      a = i * 2.4 + seed * 0.128 + range(-0.2, 0.2)
    let from = lowest + (end - lowest) * k + Math.sin(7 * i) * 0.31
    const dir = new V(Math.cos(a), 0, Math.sin(a)),
      side = new V(-dir.z, 0, dir.x)
    const len = width * range(0.86, 1.09) * (1 - 0.45 * k * k) * (i === 0 ? 0.8 : 1)
    const height =
      style === 1
        ? range(3.2, 4.35) - k * 0.62
        : style === 2
          ? range(2.4, 3.18)
          : range(2.02, 3.44) - 0.32 * k
    const rise = height + (style === 0 ? Math.sin(k * PI) * 0.3 : 0)
    let bend = range(-0.81, 0.81)
    function pos(v, b = 0, y = 0) {
      let lift = style === 2 ? Math.sin(v * 1.565) * 0.98 + 0.02 * v : 0.64 * v + 0.36 * Math.sin(v * 1.55)
      return trunk(from)
        .addScaledVector(dir, len * (0.51 * v + 0.49 * v ** 1.5))
        .addScaledVector(side, bend * Math.sin(v * 4) + b)
        .addScaledVector(up, rise * lift + y)
    }
    const br = R * (i < 3 ? 0.48 : 0.35) * (1 - k * 0.42)
    const joint = pos(0.38, Math.sin(i) * 0.08, 0.18 * Math.cos(8 * i)),
      fork = pos(0.68, Math.sin(5 * i) * 0.21, -0.19 * Math.sin(3 * i)),
      tip = pos(1)
    tube(
      woodMesh,
      [pos(0), pos(0.16), joint, fork, tip],
      [br, br * 0.84, br * 0.51, br * 0.26, 0.026],
      detail ? 7 : 4,
      0.94,
      style,
    )
    const base = style === 1 ? 1.37 : style === 2 ? 1.76 : 1.48
    const fat = style === 2 ? 0.44 : style === 1 ? 0.93 : 0.83
    tuft(tip, base, base * fat, base * 0.97, 0.48 + 0.13 * k)
    for (let j = 0; j < (detail === 0 ? 1 : 3); j++) {
      const sign = j % 2 ? -1 : 1,
        far = j === 2
      let start = far ? fork : joint
      let finish = pos(far ? 0.98 : 0.71, sign * range(0.86, 1.55), far ? -0.61 : range(-0.52, 1.21))
      let mid = start.clone().lerp(finish, 0.5).addScaledVector(up, range(-0.2, 0.34))
      tube(woodMesh, [start, mid, finish], [br * 0.4, br * 0.21, 0.014], 5, 0.85, style)
      tuft(finish, base * 0.78, base * fat * 0.81, base * 0.78, far ? 0.39 : 0.44 + 0.13 * k)
      if (detail === 2) {
        if (j === 0 && i < 7) {
          const lower = pos(0.66, -1.17, -0.55),
            farther = lower.clone().addScaledVector(dir, 0.53).addScaledVector(up, -0.24)
          tube(woodMesh, [joint, lower, farther], [br * 0.31, 0.039, 0.015], 4, 0.93, style)
          tuft(farther, 0.49, 0.32, 0.54, 0.42)
        }
        const end2 = finish
          .clone()
          .addScaledVector(dir, 0.63)
          .addScaledVector(side, 0.42 * sign)
          .addScaledVector(up, range(-0.7, 0.3))
        tube(woodMesh, [mid, finish, end2], [0.042, 0.029, 0.009], 4, 0.83, style)
        tuft(end2, 0.64, 0.48, 0.64, far ? 0.51 : 0.59)
        if (style === 2 && far) {
          tube(
            woodMesh,
            [end2, end2.clone().addScaledVector(up, -0.88).addScaledVector(side, 0.24)],
            [0.026, 0.009],
            4,
            0.9,
            style,
          )
          for (let l = 0; l < 3; l++) {
            const q = end2
              .clone()
              .addScaledVector(up, -0.45 * l)
              .addScaledVector(side, 0.12 * l)
            tuft(q, 0.29, 0.35, 0.29, 0.61, 0.09)
          }
        }
      }
    }
  }
  for (let i = 0; i < 6; i++)
    tuft(
      trunk(h * 0.91).add(new V(Math.cos(i * 1.04) * 1.13, r() * 0.67, Math.sin(i * 1.04) * 1.13)),
      1.44,
      style === 2 ? 0.82 : 1.29,
      1.48,
      0.65,
    )
  woodMesh.mesh(branches, wood)
  leafMesh.mesh(branches, green[+(style === 1)])
  return { group, stump, hinge, top, branches, logs, R, end, trunk }
}
const veinMap = painted(256, 448, (g, r) => {
  g.fillStyle = '#e2e2e2'
  g.fillRect(0, 0, 256, 448)
  function seg(x, y, u, v, w, c) {
    g.lineWidth = w
    g.strokeStyle = c
    g.beginPath()
    g.moveTo(x, y)
    g.lineTo(u, v)
    g.stroke()
  }
  for (let sign of [-1, 1])
    for (let i = 0; i < 9; i++) {
      let y = 482 - i * 51
      for (let j = 0; j < 20; j++) {
        let offset = r() * 48
        seg(128, y - offset, 128 + sign * 128, y - 76 - offset, 4, j % 2 ? '#ffffff1d' : '#66666614')
      }
      for (let j = 1; j <= 6; j++) {
        let x = 128 + sign * (18 * j),
          v = y - j * 11
        seg(x, v, x + sign * 37, v - 3, 1.3, '#e9fbbeb0')
      }
      seg(128, y, 128 + sign * 128, y - 76, 4, '#959e8085')
      seg(128, y - 2, 128 + sign * 128, y - 78, 2.4, '#f9ffc8')
    }
  seg(128, 448, 128, 0, 8, '#92a275')
  seg(128, 448, 128, 0, 4, '#fffed2')
})
const youngLeaf = mat(veinMap, true)
youngLeaf.vertexShader = youngLeaf.vertexShader.replace(
  'float d=distance',
  'p.x+=.018*coord.y*sin(2.4*time+spot.z*3.+spot.x*2.); p.y+=.013*coord.y*sin(3.*time+spot.y*5.);float d=distance',
)
export function juvenile(sapling) {
  const group = new T.Group(),
    shoots = new Batch(),
    greens = new Batch()
  const r = random(527),
    H = sapling ? 0.93 : 4.83,
    V3 = (...xyz) => new V(...xyz)
  const origin = (y) =>
    V3((0.026 * H * Math.sin((y / H) * 7.5) * y) / H, y, 0.018 * H * Math.sin((y / H) * 10))
  const twig = (path, rad, t) => tube(shoots, path, rad, sapling ? 8 : 7, t, 2)
  const root = Array.from({ length: 15 }, (_, i) => origin((H * i) / 14))
  twig(
    root,
    root.map((_, j) => H * (sapling ? 0.027 : 0.031) * (1 - (0.96 * j) / 14) ** 0.93),
    sapling ? 0.8 : 0.95,
  )
  function leaf(base, az, upangle, len, light) {
    const f = V3(Math.cos(az), 0, Math.sin(az)),
      side = V3(-f.z, 0, f.x)
    const start = greens.pos.length / 3,
      twist = (r() - 0.5) * 1.8
    const c = mix([0.065, 0.36, 0.19], [0.835, 0.999, 0.245], light)
    for (let i = 0; i <= 12; i++) {
      let t = i / 12,
        w = 0.3 * Math.sin(PI * t) ** 0.77 * (1 + 0.04 * Math.cos(i * PI)) * (1.15 - 0.33 * t)
      for (let j = -1; j <= 1; j++) {
        let p = base
          .clone()
          .addScaledVector(f, t * len * Math.cos(upangle))
          .addScaledVector(side, j * w * len * Math.cos(twist))
        p.y +=
          len *
          (Math.sin(upangle) * t + 0.167 * Math.sin(t * PI) + w * (j * Math.sin(twist) + 0.15 * Math.abs(j)))
        greens.pt(p, mul(c, (1.02 + 0.22 * t - 0.19 * j * f.z) * (1 + 0.08 * r())), 0.5 + 0.5 * j, t)
        let a = start + i * 3 + j + 1
        if (i && j > -1) greens.quad(a - 4, a - 3, a, a - 1)
      }
    }
  }
  if (sapling) {
    for (let i = 0; i < 10; i++) {
      let t = 0.26 + i * 0.078,
        a = 2.4 * i - 0.46,
        pos = origin(H * t),
        len = 0.3 - 0.086 * t + 0.05 * r()
      const mid = pos.clone().add(V3(Math.cos(a) * 0.078, 0.058, Math.sin(a) * 0.078))
      twig([pos, mid], [0.009, 0.004], 0.78)
      leaf(mid, a, -0.35 + 0.95 * t, len, 0.18 + 0.59 * t + r() * 0.19)
      if (i === 2 || i === 5 || i === 7) leaf(mid, a + 1.18, 0.33, len * 0.73, 0.7)
    }
    leaf(origin(H), 0.8, 1.1, 0.245, 0.87)
    leaf(origin(H), 3.49, 0.77, 0.216, 0.96)
  } else {
    for (let i = 0; i < 14; i++) {
      const k = i / 14,
        a = i * 2.4 + 0.22,
        dir = V3(Math.cos(a), 0, Math.sin(a)),
        side = V3(-dir.z, 0, dir.x)
      const len = (1.61 - 0.91 * k * k) * (0.75 + 0.4 * r()),
        base = origin(H * (0.176 + 0.73 * k)),
        arc = 0.49 + 0.46 * r()
      function at(t) {
        return base
          .clone()
          .addScaledVector(dir, len * t)
          .addScaledVector(side, 0.18 * Math.sin(t * 4.8 + i) * t)
          .addScaledVector(up, arc * (t * 0.63 + 0.37 * Math.sin(t * 1.6)))
      }
      twig(
        [base, at(0.26), at(0.57), at(0.77), at(1)],
        [0.049, 0.039, 0.028, 0.017, 0.007].map((w) => w * (1 - 0.45 * k)),
        0.87,
      )
      for (let j = 0; j < 7; j++) {
        const t = 0.24 + 0.112 * j,
          sz = (0.35 + 0.26 * r()) * (1 - 0.26 * k),
          b = at(t)
        let phi = a + (j % 2 ? 1 : -1) * (0.73 + 0.83 * r()),
          d = V3(Math.cos(phi), 0.36 + r() * 0.86, Math.sin(phi))
        const end = b.clone().addScaledVector(d, sz)
        twig([b, b.clone().lerp(end, 0.55).addScaledVector(up, 0.047), end], [0.018, 0.011, 0.003], 0.86)
        for (let n = 0; n < 11; n++) {
          let p = b.clone().lerp(end, 0.2 + 0.08 * n)
          p.y += 0.05 * Math.sin(n * 0.35)
          let ang = phi + (n % 2 ? 1 : -1) * (0.71 + 0.86 * r())
          leaf(
            p,
            ang,
            -0.53 + 0.83 * r(),
            0.2 + 0.126 * r(),
            clamp(0.06 + 0.36 * k + 0.26 * r() + (0.23 * n) / 11 - 0.1 * p.x),
          )
        }
        leaf(end, phi, 0.4, 0.24, 0.68 + 0.23 * k)
      }
    }
    for (let i = 0; i < 13; i++) leaf(origin(H * (0.91 + i * 0.007)), i * 2.4, 0.42, 0.3, 0.81)
  }
  shoots.mesh(group, wood)
  greens.mesh(group, youngLeaf)
  return { group }
}
const worn = painted(512, 1024, (g, r) => {
  g.fillStyle = '#885637'
  g.fillRect(0, 0, 512, 1024)
  function strip(x, y, w, h, tint) {
    g.fillStyle = tint
    g.beginPath()
    g.moveTo(x, y)
    for (let j = 0; j <= 8; j++)
      g.lineTo(x + w * (r() * 0.32 + Math.sin(j * 0.393)) + 0.06 * h * Math.sin(j), y + (j * h) / 8)
    for (let j = 8; j >= 0; j--)
      g.lineTo(x + w * (r() * 0.31 - 0.35) + 0.06 * h * Math.sin(j), y + (j * h) / 8)
    g.fill()
  }
  for (let i = 0; i < 1900; i++)
    strip(
      r() * 530 - 9,
      r() * 1180 - 160,
      2 + 24 * r(),
      18 + 130 * r(),
      ['#301e1c30', '#f1c99b32', '#46231336', '#e9c49b4f', '#26181760'][i % 5],
    )
  for (let i = 0; i < 980; i++) {
    let x = r() * 512,
      y = r() * 1100 - 80
    for (let j = 0; j < 4; j++) {
      const dx = r() * 8 - 4,
        dy = r() * 20 + 4
      for (let k = 0; k < 2; k++) {
        g.lineWidth = r() * 2 + 0.7
        g.strokeStyle = k ? '#321e19aa' : '#ffe6b677'
        g.beginPath()
        g.moveTo(x + k * 2, y)
        g.lineTo(x + dx + k * 2, y + dy)
        g.stroke()
      }
      x += dx
      y += dy
    }
  }
  for (let i = 0; i < 33; i++) {
    let x = r() * 512,
      y = r() * 1024
    for (let j = 0; j < 36; j++) {
      g.fillStyle = ['#a4a4817a', '#e9d8b099', '#46443066'][j % 3]
      g.beginPath()
      g.arc(x + (r() - 0.5) * 39, y + (r() - 0.5) * 52, r() * 6, 0, TAU)
      g.fill()
    }
  }
  for (let i = 0; i < 14000; i++) {
    g.fillStyle = i % 2 ? '#2a0a083a' : '#fee3a942'
    g.fillRect(r() * 512, r() * 1024, 1 + r() * 2, 1 + r() * 5)
  }
})
const raw = mat(worn),
  flat = mat(
    painted(2, 2, (g) => {
      g.fillStyle = 'white'
      g.fillRect(0, 0, 2, 2)
    }),
  )
flat.fragmentShader = `uniform float light;
varying vec3 spot; varying vec3 c;
float grain(vec3 p){
 vec3 q=fract(floor(p)*vec3(.1031,.103,.0973));
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
void main(){
 vec3 m=c;
 if(c.g>c.r){
   vec3 p=spot*134.;
   float n=grain(p)*.29+grain(p*.43)*.19+grain(p*2.7)*.30+grain(p*.21)*.22;
   m=m*(.48+n*.93)+vec3(.15,.14,.037)*smoothstep(.64,.88,n);
 }
 gl_FragColor=vec4(m*light,1.);
}`
export function deadwood(id) {
  const group = new T.Group(),
    r = random(5613 + id),
    wood = new Batch(),
    ends = new Batch(),
    extra = new Batch(),
    shadow = []
  const v = (...a) => new V(...a),
    dirt = [0.23, 0.14, 0.12]
  function lump(x, y, z, w, h, d, c, rot = 0) {
    let base = extra.pos.length / 3
    for (let j = 0; j <= 4; j++)
      for (let i = 0; i <= 7; i++) {
        let a = (TAU * i) / 7,
          b = PI * (j / 4 - 0.5),
          u = Math.cos(b) * Math.cos(a),
          q = Math.cos(b) * Math.sin(a),
          s = Math.sin(b)
        extra.pt(
          v(x + w * u, y + h * s + rot * u * w, z + d * q),
          mul(c, 0.72 + 0.24 * s - 0.14 * u + 0.1 * r()),
          0,
          0,
        )
        let k = base + j * 8 + i
        if (j * i) extra.quad(k - 9, k - 8, k, k - 1)
      }
  }
  function branch(arr, tone = 1, hollow = false, moss = false) {
    const pts = arr.map((a) => v(...a.slice(0, 3))),
      N = arr[0][3] > 0.14 ? 28 : arr[0][3] > 0.07 ? 16 : 9
    const trail = new T.CatmullRomCurve3(pts),
      steps = (arr.length - 1) * 4
    let prev = up,
      dis = r(),
      seed = r() * 6
    const ring = []
    for (let j = 0; j <= steps; j++) {
      let t = j / steps,
        idx = Math.min(Math.floor(j / 4), arr.length - 2),
        f = j / 4 - idx
      let rad = arr[idx][3] * (1 - f) + arr[idx + 1][3] * f
      let pos = trail.getPoint(t),
        axis = trail.getTangent(t)
      const side = v().crossVectors(axis, prev).normalize()
      const front = (prev = v().crossVectors(side, axis).normalize())
      if (j) {
        let b = trail.getPoint((j - 1) / steps)
        dis += b.distanceTo(pos)
        shadow.push([b, pos, rad])
      }
      let start = wood.pos.length / 3,
        edge = []
      for (let i = 0; i <= N; i++) {
        let a = (i * TAU) / N
        let norm = front.clone().multiplyScalar(Math.cos(a)).addScaledVector(side, Math.sin(a))
        let scale =
          1 +
          0.07 * Math.sin(a * 3 + seed + t * 3) +
          0.052 * Math.cos(a * 7 + t) +
          0.03 * Math.sin(a * 11 + seed)
        let end = j === 0 || j === steps,
          fracture = (j === 0 ? -1 : 1) * rad * (hollow ? 0.48 : 0.98)
        let split = end ? (i === N ? edge[0].split : (r() ** 3 - 0.28) * fracture) : 0
        let p = pos
          .clone()
          .addScaledVector(norm, rad * scale)
          .addScaledVector(axis, split)
        let light = 0.72 + 0.4 * norm.y + 0.22 * norm.dot(sun) + 0.07 * Math.sin(a * 11 + seed)
        let color = mix([0.8, 0.82, 1], [1.22, 1.14, 1.03], 0.55 + norm.y * 0.5)
        let weather = Math.sin(pos.x * 8 + a * 3 + seed) + 0.5 * Math.cos(a * 6 - t * 12)
        if (weather > 1.0) color = mul(color, 1.18)
        if (moss && norm.y > 0.42 + weather * 0.3) color = mix(color, [0.53, 0.92, 0.35], 0.9)
        wood.pt(p, mul(color, light * tone), i / N, dis / (rad > 0.13 ? 2 : 1.55))
        edge.push({ p, norm, split })
        if (i && j) wood.quad(start + i - N - 2, start + i - N - 1, start + i, start + i - 1)
      }
      if (moss && j > 0 && j < steps)
        for (let k = 0; k < 9; k++) {
          let a = (r() - 0.5) * 2.56
          let q = front.clone().multiplyScalar(Math.cos(a)).addScaledVector(side, Math.sin(a))
          let p = pos
            .clone()
            .addScaledVector(
              q,
              rad * (1.015 + 0.054 * Math.sin(a * 3 + seed + t * 3) + 0.05 * Math.cos(a * 7 + t)),
            )
            .addScaledVector(axis, (r() - 0.5) * 0.135)
          if (Math.sin(8 * p.x + 3 * p.z) + Math.cos(p.z * 12 + 4 * p.x) + 0.62 * r() < -0.33) continue
          let size = 0.018 + r() * 0.053
          lump(p.x, p.y, p.z, size * 1.25, size * 0.51, size, mul([0.49, 0.62, 0.139], 0.63 + 0.65 * r()))
        }
      if (j === 0 || j === steps) {
        let st = ends.pos.length / 3
        for (let k = 0; k <= 3; k++)
          for (let i = 0; i <= N; i++) {
            let a = (TAU * i) / N,
              th = hollow ? [1, 0.86, 0.695, 0.51][k] : [1, 0.89, 0.54, 0][k]
            let p = edge[i].p.clone().lerp(pos, 1 - th)
            let inset = hollow ? [0, -0.015, 0.16, 1.35][k] : [0, -0.04, 0.05, 0.22][k]
            p.addScaledVector(axis, (j === 0 ? 1 : -1) * rad * inset)
            ends.pt(
              p,
              mul(
                [1, 0.96, 0.89],
                (hollow ? [0.52, 0.88, 0.345, 0.055] : [0.61, 1.05, 0.95, 0.77])[k] * (0.86 + 0.22 * r()),
              ),
              0.5 + 0.49 * Math.sin(a) * th,
              0.5 + 0.49 * Math.cos(a) * th,
            )
            let ix = st + k * (N + 1) + i
            if (k && i) ends.quad(ix - N - 2, ix - N - 1, ix, ix - 1)
            if (hollow && k === 3 && i) {
              let b = extra.pos.length / 3
              for (let q of [
                p,
                edge[i - 1].p
                  .clone()
                  .lerp(pos, 0.55)
                  .addScaledVector(axis, (j === 0 ? 1 : -1) * rad * 1.35),
                pos.clone().addScaledVector(axis, (j === 0 ? 1 : -1) * rad * 1.37),
              ])
                extra.pt(q, [0.075, 0.046, 0.039], 0, 0)
              extra.ix.push(b, b + 1, b + 2)
            }
          }
      }
    }
  }
  if (id === 0) {
    branch(
      [
        [-1.31, 0.155, 0.39, 0.165],
        [-0.89, 0.145, 0.27, 0.15],
        [-0.59, 0.188, 0.18, 0.143],
        [-0.15, 0.22, 0.02, 0.15],
        [0.25, 0.148, -0.12, 0.112],
        [0.63, 0.104, -0.38, 0.09],
        [1.08, 0.08, -0.42, 0.071],
        [1.38, 0.072, -0.59, 0.048],
      ],
      1.12,
    )
    branch(
      [
        [-0.23, 0.215, 0.035, 0.126],
        [0.08, 0.226, 0.199, 0.114],
        [0.43, 0.166, 0.39, 0.083],
        [0.87, 0.11, 0.44, 0.071],
        [1.18, 0.091, 0.66, 0.054],
      ],
      1.18,
    )
    branch(
      [
        [0.47, 0.169, 0.39, 0.05],
        [0.79, 0.235, 0.21, 0.038],
        [1.08, 0.244, 0.19, 0.021],
      ],
      0.94,
    )
    branch(
      [
        [-0.73, 0.157, 0.22, 0.066],
        [-0.59, 0.379, 0.19, 0.051],
        [-0.58, 0.506, 0.12, 0.038],
      ],
      1.03,
    )
    branch(
      [
        [0.62, 0.105, -0.388, 0.057],
        [0.73, 0.244, -0.49, 0.047],
        [0.88, 0.386, -0.54, 0.029],
        [1.13, 0.49, -0.54, 0.019],
      ],
      1.02,
    )
    branch(
      [
        [0.86, 0.374, -0.53, 0.025],
        [0.89, 0.55, -0.58, 0.014],
      ],
      1,
    )
  } else if (id === 1) {
    branch(
      [
        [-1.07, 0.293, 0.48, 0.316],
        [-0.71, 0.318, 0.29, 0.329],
        [-0.25, 0.282, 0.1, 0.289],
        [0.32, 0.259, -0.12, 0.268],
        [0.76, 0.25, -0.28, 0.25],
        [1.16, 0.22, -0.49, 0.229],
      ],
      0.89,
      true,
      true,
    )
    branch(
      [
        [0.24, 0.39, -0.07, 0.112],
        [0.36, 0.6, -0.19, 0.084],
        [0.44, 0.72, -0.18, 0.068],
      ],
      0.93,
    )
    branch(
      [
        [0.79, 0.276, -0.27, 0.086],
        [1.05, 0.235, -0.043, 0.071],
        [1.23, 0.15, 0.043, 0.052],
      ],
      0.95,
    )
    for (const [x, y, z, s] of [
      [-0.59, 0.433, 0.543, 0.143],
      [-0.43, 0.331, 0.503, 0.109],
      [-0.68, 0.289, 0.593, 0.073],
      [0.59, 0.355, 0.037, 0.103],
      [0.72, 0.315, 0.019, 0.071],
    ]) {
      for (let j = 0; j < 5; j++)
        lump(
          x,
          y + j * 0.009,
          z + 0.075 - 0.01 * j,
          s * (1 - j * 0.12),
          0.018,
          s * 0.82 * (1 - 0.09 * j),
          [0xffe6b5, 0xfcc27b, 0xca7132, 0xd78b43, 0x964021].map(rgb)[j],
          0.05,
        )
    }
  } else {
    let list = [
      [-1.08, 0.14, 0.92, -0.54, 0.076],
      [-0.61, -0.58, 0.88, 0.42, 0.056],
      [-0.93, 0.55, 0.49, -0.73, 0.069],
      [-0.5, 0.63, 1.05, -0.27, 0.059],
      [-1.05, -0.31, 0.79, 0.51, 0.069],
      [-0.74, -0.51, 1.19, 0.21, 0.051],
      [-1.13, 0.05, 0.99, -0.09, 0.061],
      [-0.32, 0.7, 0.65, -0.67, 0.044],
      [-0.98, 0.32, 1.02, -0.52, 0.055],
    ]
    for (let [i, [x, z, X, Z, R]] of list.entries()) {
      let H = 0.055 + i * 0.051,
        s = (r() - 0.5) * 0.27,
        mid = v((x + X) / 2 + s, H, (z + Z) / 2 + s)
      let base = v(x, R * 1.06 + 0.001 * i, z),
        end = v(X, 0.027 + 0.002 * i, Z)
      let pt = (p, w) => [p.x, p.y, p.z, w]
      let l = base.clone().lerp(mid, 0.54),
        q = mid.clone().lerp(end, 0.58)
      l.y += 0.037
      q.z += 0.076
      let tone = 0.69 + r() * 0.59
      branch([pt(base, R), pt(l, R * 0.91), pt(mid, R * 0.78), pt(q, R * 0.64), pt(end, R * 0.46)], tone)
      let dir = i % 2 ? 1 : -1
      branch(
        [
          pt(q, R * 0.49),
          pt(q.clone().add(v(0.23, 0.061, dir * 0.15)), R * 0.35),
          pt(q.clone().add(v(0.51, 0.047, dir * 0.21)), R * 0.19),
        ],
        tone * 0.87,
      )
      if (i % 2 === 0)
        branch(
          [
            pt(l, R * 0.68),
            pt(l.clone().add(v(-0.14, 0.11, -0.13)), R * 0.45),
            pt(l.clone().add(v(-0.39, 0.18, -0.21)), R * 0.33),
          ],
          tone,
        )
    }
  }
  wood.mesh(group, raw)
  ends.mesh(group, rings)
  extra.mesh(group, flat)
  return { group, shadow }
}
