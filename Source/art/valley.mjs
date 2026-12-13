// Render the two title views from an independent miniature. No game data is used.
import * as T from 'three'
export function valley(night, w = 2240, h = 1260) {
  let seed = 10561
  const r = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296
  const renderer = new T.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true })
  renderer.setSize(w, h)
  renderer.shadowMap.enabled = true
  renderer.shadowMap.type = T.BasicShadowMap
  const scene = new T.Scene(),
    camera = new T.PerspectiveCamera(49, w / h, 0.05, 480)
  camera.position.set(0, 5.75, 24)
  camera.lookAt(0, 6.1, -8)
  scene.fog = new T.FogExp2(night ? 0x575492 : 0xffb899, 0.0147)
  const sky = new T.Mesh(
    new T.SphereGeometry(340, 48, 32),
    new T.ShaderMaterial({
      side: T.BackSide,
      uniforms: { night: { value: night ? 1 : 0 } },
      vertexShader:
        'varying vec3 v;void main(){v=position;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
      fragmentShader:
        'varying vec3 v; uniform float night; void main(){vec3 u=normalize(v);float s=distance(u,normalize(vec3(.186,.224,-1.)));float a=smoothstep(-.06,.2,u.y); vec3 c=mix(mix(vec3(1.,.55,.29),vec3(.09,.28,.59),smoothstep(.0,.42,u.y)),vec3(.016,.022,.103)+vec3(.19,.084,.17)*(1.-a),night);c+=mix(vec3(1.,.48,.21),vec3(.16,.29,.49),night)*exp(-s*5.); c+=mix(vec3(1.,.8,.29),vec3(.43,.58,.67),night)*exp(-s*14.); c=mix(c,vec3(1.,.98,.83),1.-smoothstep(.065,.067,s));gl_FragColor=vec4(c,1.);\n#include <colorspace_fragment>\n}',
    }),
  )
  scene.add(sky)
  const sun = new T.DirectionalLight(night ? 0x9baaff : 0xffdda0, night ? 1.32 : 2.08)
  sun.position.set(-29, 30, -32)
  sun.castShadow = true
  Object.assign(sun.shadow.camera, { left: -36, right: 36, top: 36, bottom: -36, near: 1, far: 105 })
  sun.shadow.mapSize.set(2048, 2048)
  sun.shadow.bias = -0.00028
  sun.shadow.normalBias = 0.04
  scene.add(
    sun,
    new T.HemisphereLight(night ? 0x9898ff : 0xfff3ff, night ? 0x664166 : 0xe9a4a2, night ? 0.8 : 1.72),
  )
  const all = [[], [], []]
  function cube(x, y, z, a, b, c, color, group = 0, spin = 0) {
    const obj = new T.Object3D()
    obj.scale.set(a, b, c)
    obj.rotation.y = spin
    obj.position.set(x, y + b / 2, z)
    obj.updateMatrix()
    all[group].push([obj.matrix, new T.Color(color).multiplyScalar(0.84 + r() * 0.29)])
  }
  const pick = (a) => a[Math.floor(r() * a.length)]
  function pine(x, y, z, size) {
    const s = size / 8
    cube(x, y, z, s * 0.76, size * 0.85, s * 0.76, 0x523037)
    for (let k = 0; k < 6; k++) {
      const l = (2.18 - k * 0.3) * s
      for (let j = 0; j < 3; j++) {
        const a = 2 * l * (j === 0 ? 0.45 : 1),
          b = 2 * l * (j === 1 ? 0.4 : j === 2 ? 0.76 : 1)
        cube(
          x,
          y + (2 + k) * s + r() * 0.28,
          z,
          a * jScale(j),
          1.45 * s,
          b,
          [0x174351, 0x184847, 0x24605c, 0x387a63, 0x448b68, 0x61a966][k],
        )
      }
    }
  }
  function jScale(j) {
    return j === 2 ? 0.82 : 1
  }
  function oak(x, y, z, size, flower = false) {
    const s = size / 7
    cube(x, y, z, s, size * 0.7, s, 0x60373a)
    for (let j = -1; j < 2; j += 2) {
      cube(x + j * s, y + 2.7 * s, z, 2 * s, 0.7 * s, s * 0.78, 0x63373c)
      cube(x + j * 1.7 * s, y + 2.7 * s, z, 0.6 * s, 2 * s, 0.74 * s, 0x583330)
    }
    for (let k = 0; k < 48; k++) {
      const u = (r() - 0.5) * 6,
        v = (r() - 0.5) * 5,
        b = 5.9 - (u * u + v * v) * 0.21 + r() * 0.92
      const c = flower
        ? b > 5
          ? 0xffb4ac
          : b > 4
            ? 0xf27d87
            : 0xca5e70
        : b > 5
          ? 0xabc640
          : b > 4
            ? 0x82b134
            : 0x468541
      cube(x + u * s, y + b * s, z + v * s, (1 + r()) * s, (1 + r()) * s, 1.6 * s, c)
    }
  }
  for (let layer = 0; layer < 3; layer++) {
    const z = -113 + layer * 28
    for (let i = -68; i <= 68; i++) {
      const x = i * 2
      const h = Math.round(
        7 +
          Math.sin(i * 0.27 + layer * 3) * 4 +
          Math.cos(i * 0.38) * 3 +
          Math.sin(i * 0.73) * 1.3 +
          Math.sin(i * 0.13) * 5 +
          (2 - layer) * 2.8 +
          Math.min(11, Math.abs(i - 10) * 0.6),
      )
      const H = Math.max(2, h - 2 - Math.max(0, 12 - Math.abs(i - 10) * 1.1))
      cube(x, -3, z, 2, H + 3, 17, [0xa895ae, 0x727d99, 0x426777][layer])
      if (H > 18) cube(x, H, z, 2, 1.7, 17, 0xffeee1)
      if (layer === 2)
        for (let k = 0; k < 3; k++) cube(x + r() * 2, H - 1, z + 2, 1, 1 + r() * 3, 1, 0x366467)
    }
  }
  for (let i = 0; i < 43; i++) {
    const x = r() * 290 - 145,
      y = 11 + r() * 48
    if (x > 6 && x < 50 && y < 40) continue
    const w = r() * 14 + 5
    for (let j = -4; j <= 4; j++) {
      const l = Math.max(1, (1 - Math.abs(j) * 0.24) * w * (0.35 + r() * 0.36))
      cube(x + j * w * 0.24, y, -128, w * 0.39, l, w * 0.84, night ? 0x363362 : 0xffede5, 2)
      cube(x + j * w * 0.24, y - 1.6, -126, w * 0.35, l * 0.22, w * 0.8, night ? 0x2a305b : 0xf9bca1, 2)
    }
  }
  function bank(z) {
    return 3 + Math.sin(z * 0.26) * 2.1 + (z > 6 ? (z - 6) * 0.3 : 0)
  }
  const moss = [0x87c73f, 0xa8d649, 0x93d23c, 0x7ab637]
  const petal = [0xffbb33, 0xfff8d4, 0xff7767, 0xf482ae, 0xffee8e]
  for (let z = -49; z < 21; z++)
    for (let x = -62; x < 63; x++) {
      if (Math.abs(x) > 1.08 * (25 - z)) continue
      const right = x > bank(z),
        left = x < -9 - 4 * Math.sin(z * 0.19) - Math.max(0, -z - 7) * 0.4
      const behind = z < -28 && Math.abs(x + z * 0.19) > 6
      const front = z >= 14 + Math.sin(x * 0.31) * 1.8
      if (!right && !left && !behind && !front && !(x <= -9 && z >= 8)) continue
      const lawn = x >= 4 && x < 19 && z < 4 && z > -13
      const rise = Math.max(0, Math.abs(x - 6) - 12) * 0.17 + Math.max(0, -z - 19) * 0.22
      const ridge = Math.max(0, Math.sin(0.19 * x + z * 0.13) + Math.cos(z * 0.27)) * rise * 0.42
      const y = front
        ? Math.max(0.5, Math.round((z - 12 + Math.sin(x * 0.33)) * 0.63) * 0.5)
        : lawn
          ? 1.5
          : Math.floor(1.3 + rise * 0.68 + ridge) * 0.5 + 0.5
      const trail = right && z >= -1 && z < 9 && Math.abs(x - (10 - z * 0.76)) < 1.6 && !front
      cube(x, -3, z, 1, y + 2.58, 1, pick([0x795141, 0x66505a, 0x7d625b]))
      cube(x, y - 0.42, z, 1, 0.42, 1, trail ? 0xdfb66c : pick(moss))
      if (z < -11 && r() < 0.15) pine(x, y, z, 4 + r() * 6)
      if (z < -9 || trail || (lawn && z < 1 && x > 6)) continue
      if (!front && left && r() < 0.085) pine(x, y, z, 4 + r() * 8)
      for (let j = 0; j < (front ? 15 : 4); j++) {
        const u = x + r() - 0.5,
          v = z + r() - 0.5,
          size = 0.08 + r() * 0.34
        cube(u, y, v, 0.047, size, 0.055, pick([0xa3d13b, 0x6a9c2c, 0x659646, 0xcae85b]))
        if (r() < 0.14) {
          cube(u, y + size, v, 0.14, 0.12, 0.14, pick(petal), night ? 1 : 0)
          cube(u, y + size + 0.11, v, 0.06, 0.045, 0.06, 0xffd77c)
        }
      }
    }
  for (let i = 0; i < 46; i++) {
    const x = -r() * 22 + 3,
      z = -9 - r() * 21
    if (x < -8) pine(x, 0, z, 4 + r() * 8)
  }
  for (let i = 0; i < 19; i++) {
    const x = 7 + r() * 23
    pine(x, 1, -14 - r() * 5, 4 + r() * 8)
  }
  for (const p of [
    [17, 1.5, -4, 12],
    [3, 1, -11, 6.7],
    [20, 1, -2, 14],
    [-10, 1, 4, 9],
    [16, 1, 7, 10],
  ])
    pine(...p)
  oak(5, 1.5, -3, 6, true)
  oak(14.2, 1.5, 10, 9)
  oak(-11, 1, 10, 10, true)
  // Timber-framed cabin
  const wall = 0xe6b27a,
    beam = 0x663431,
    shingle = 0xac422f,
    glow = 0xffd276
  cube(10, 1.5, -4, 7, 4.2, 6, wall)
  for (let x = 6.5; x <= 13.5; x += 1.75) cube(x, 1.48, -0.9, 0.26, 4.36, 0.3, beam)
  for (let z = -7; z <= -1; z += 2) cube(6.5, 1.5, z, 0.28, 4.2, 0.27, beam)
  for (let j = 0; j <= 1; j++) {
    cube(10, 1.5 + j * 3.75, -4, 7.36, 0.34, 6.32, beam)
  }
  cube(10, 1.51, -0.82, 1.52, 2.77, 0.24, 0x693736)
  for (let k = 0; k < 6; k++) cube(9.4 + k * 0.24, 1.55, -0.66, 0.214, 2.56, 0.12, 0x934736)
  cube(10.47, 2.68, -0.52, 0.12, 0.12, 0.12, glow, 1)
  function windowAt(x, y, z, width) {
    cube(x, y, z, width + 0.3, 1.69, 0.2, beam)
    cube(x, y + 0.13, z + 0.09, width, 1.37, 0.1, glow, 1)
    cube(x, y + 0.09, z + 0.16, 0.085, 1.5, 0.1, beam)
    cube(x, y + 0.78, z + 0.17, width, 0.1, 0.1, beam)
    cube(x, y - 0.1, z + 0.1, width + 0.52, 0.16, 0.44, 0x6c3835)
  }
  for (const x of [7.54, 12.41]) windowAt(x, 2.57, -0.72, 1.2)
  for (let i = 0; i < 10; i++) {
    const wide = 8.67 - 0.78 * i
    if (i < 9) cube(10, 5.56 + i * 0.41, -4, wide - 0.7, 0.45, 6, wall)
    for (const d of [-1, 1]) {
      const x = 10 + d * wide * 0.5
      cube(x, 5.46 + i * 0.41, -4, 0.71, 0.46, 7.95, beam)
      for (let z = 0; z < 8; z++)
        cube(x, 5.82 + i * 0.41, -7.5 + z, 0.74, 0.18, 0.99, pick([shingle, 0xc35332, 0xc35e37, 0x963c32]))
    }
  }
  windowAt(10, 6.04, -0.96, 1.27)
  cube(10, 9.54, -4, 0.67, 0.34, 8.15, 0x7b3534)
  cube(12.32, 6.94, -4.75, 0.9, 2.85, 1.1, 0x764944)
  cube(12.32, 9.65, -4.75, 1.23, 0.33, 1.36, 0x493640)
  for (let i = 0; i < 6; i++)
    cube(
      12.32 + i * 0.33,
      10.22 + i * 0.68,
      -4.75,
      0.41 + i * 0.14,
      0.55,
      0.57,
      night ? 0x8886b8 : 0xffded8,
      2,
    )
  for (const x of [7, 13]) {
    cube(x, 1.5, 0.85, 0.23, 3.38, 0.26, beam)
    cube(x, 4.14, 0.91, 0.35, 0.42, 0.35, glow, 1)
  }
  cube(10, 4.7, 0.14, 7, 0.34, 2.15, 0x8c3d30)
  for (let k = 0; k < 9; k++) {
    const x = 5 + k * 1.39,
      z = 4 + Math.cos(k * 0.52)
    if (k === 1 || k === 2) continue
    cube(x, 1, z, 0.17, 1.1, 0.17, 0x955734)
    if (k !== 0 && k !== 3) cube(x - 0.695, 1.84, z, 1.39, 0.14, 0.15, 0xb67a44)
  }
  for (let j = 0; j < 17; j++) cube(6 - j * 0.45, 1.24, 6.1 + Math.sin(j * 0.17), 0.42, 0.19, 1.7, 0xc48554)
  for (let j = 0; j < 5; j++)
    for (const dz of [-1, 1])
      cube(5.8 - j * 1.78, -1, 6.1 + Math.sin(j * 0.68) + dz * 0.73, 0.26, 2.75, 0.26, 0x71463d)
  for (const [x, y, z] of [
    [7.5, 3.4, 0.4],
    [12.35, 3.4, 0.4],
    [10, 7, 0],
    [7, 4, 1.3],
    [13, 4, 1.3],
  ]) {
    const l = new T.PointLight(0xff9a32, night ? 8 : 2, 5)
    l.position.set(x, y, z)
    scene.add(l)
  }
  for (let j = 0; j < 3; j++)
    for (const x of [7.6, 12.4]) {
      cube(x, 2.25, -0.53, 1.6, 0.24, 0.46, 0x71412e)
      cube(x - 0.55 + j * 0.53, 2.48, -0.45, 0.42, 0.2, 0.4, 0x689933)
      cube(x - 0.55 + j * 0.53, 2.64, -0.43, 0.2, 0.19, 0.2, j === 1 ? 0xffbe55 : 0xfc647b)
    }
  for (let i = 0; i < 190; i++) cube(r() * 34 - 17, r() * 9, r() * 25 - 12, 0.045, 0.045, 0.045, 0xfff9aa, 1)
  for (const [j, boxes] of all.entries()) {
    const m = new T.InstancedMesh(
      new T.BoxGeometry(),
      j ? new T.MeshBasicMaterial({ fog: j === 1 }) : new T.MeshLambertMaterial(),
      boxes.length,
    )
    m.receiveShadow = m.castShadow = j === 0
    boxes.forEach(([mat, c], i) => {
      m.setMatrixAt(i, mat)
      m.setColorAt(i, c)
    })
    scene.add(m)
  }
  const mirror = new T.WebGLRenderTarget(w, h)
  const reflected = camera.clone()
  reflected.position.y *= -1
  reflected.lookAt(0, -6.1, -8)
  renderer.clippingPlanes = [new T.Plane(new T.Vector3(0, 1, 0), 0)]
  renderer.setRenderTarget(mirror)
  renderer.render(scene, reflected)
  renderer.clippingPlanes = []
  renderer.setRenderTarget(null)
  const water = new T.Mesh(
    new T.PlaneGeometry(260, 260),
    new T.ShaderMaterial({
      uniforms: {
        tex: { value: mirror.texture },
        sz: { value: new T.Vector2(w, h) },
        base: { value: new T.Color(night ? 0x202e62 : 0x3fcacc) },
      },
      vertexShader:
        'varying vec3 v;void main(){v=(modelMatrix*vec4(position,1.)).xyz;gl_Position=projectionMatrix*viewMatrix*vec4(v,1.);}',
      fragmentShader:
        'varying vec3 v;uniform vec3 base; uniform vec2 sz; uniform sampler2D tex; void main(){vec2 uv=gl_FragCoord.xy/sz; float wave=sin(v.z*21.+sin(v.x*1.3+v.z)*2.)*.5+sin(v.z*4.3+v.x*.95)*.45; vec2 p=vec2(uv.x+.003*wave,1.-uv.y+wave*.009); vec3 c=texture2D(tex,p).rgb; c=mix(c,base,clamp(.65-uv.y,.18,.51));c+=pow(max(0.,wave),17.)*vec3(.55,.65,.59); gl_FragColor=vec4(c,1.);\n#include <colorspace_fragment>\n}',
    }),
  )
  water.rotation.x = -Math.PI / 2
  scene.add(water)
  renderer.render(scene, camera)
  const url = renderer.domElement.toDataURL('image/webp', 0.94)
  renderer.dispose()
  return url
}
