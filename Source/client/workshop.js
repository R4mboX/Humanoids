import * as T from 'three'
import { mergeGeometries, mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js'
const V = (a) => new T.Vector3(...a),
  up = V([0, 1, 0])
const honey = 0xc67a3b,
  bark = 0x66371f,
  light = 0xf5bd6f,
  oak = 0x8e4828,
  dark = 0x49271e,
  flax = 0xebb364,
  teal = 0x238884,
  ink = 0x124349,
  mint = 0x56bfa5
const standard = new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.88 })
export function workshop() {
  let seed = 1057,
    parts = []
  const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647
  function add(g, color, variance = 0.14) {
    const pos = g.attributes.position
    const colors = new Float32Array(pos.count * 3)
    const c = new T.Color(color)
    for (let i = 0; i < pos.count; i += 6) {
      const f = c.clone().multiplyScalar(1 + variance * (rnd() - 0.5))
      for (let j = 0; j < 6 && i + j < pos.count; j++) f.toArray(colors, 3 * (i + j))
    }
    g.setAttribute('color', new T.BufferAttribute(colors, 3))
    g.deleteAttribute('uv')
    parts.push(g)
    return g
  }
  function finish(name) {
    const mesh = new T.Mesh(mergeVertices(mergeGeometries(parts), 0.000001), standard)
    mesh.geometry.computeBoundingBox()
    mesh.geometry.translate(0, -mesh.geometry.boundingBox.min.y, 0)
    parts = []
    mesh.name = name
    mesh.castShadow = mesh.receiveShadow = true
    return mesh
  }
  function block(p, d, c, rot = [0, 0, 0]) {
    return add(
      new T.BoxGeometry(...d)
        .toNonIndexed()
        .applyQuaternion(new T.Quaternion().setFromEuler(new T.Euler(...rot)))
        .translate(...p),
      c,
    )
  }
  function rod(a, b, r, c, t = r, n = 8) {
    const dir = V(b).sub(V(a)),
      mid = V(a).lerp(V(b), 0.5)
    const g = new T.CylinderGeometry(t, r, dir.length(), n).toNonIndexed()
    g.applyQuaternion(new T.Quaternion().setFromUnitVectors(up, dir.normalize())).translate(...mid.toArray())
    return add(g, c, 0.28)
  }
  function bundle(a, b, r, count = 3, colors = [flax, 0xd18d45, 0xf5c580]) {
    const at = (t) => V(a).lerp(V(b), t).toArray()
    rod(a, b, r * 0.97, bark)
    for (let i = 0; i < count; i++)
      rod(
        at((i + 0.04) / count),
        at((i + 0.96) / count),
        r * (1 + rnd() * 0.04),
        colors[i % colors.length],
        r,
        10,
      )
  }
  function log(a, b, r, c = bark, t = r) {
    rod(a, b, r, c, t, 9)
    for (const [p, q, d] of [
      [a, b, r],
      [b, a, t],
    ]) {
      const at = (f) =>
        V(q)
          .sub(V(p))
          .normalize()
          .multiplyScalar(-d * f)
          .add(V(p))
          .toArray()
      ;[0.82, 0.57, 0.45, 0.2].forEach((size, i) =>
        rod(at(0.01 * i), at(0.01 * (i + 1)), size * d, [light, honey, 0xe6a45c, oak][i], size * d, 9),
      )
    }
  }
  function cut(points, thickness, c, bevel = 0.008, z = 0) {
    const shape = new T.Shape(points.map((p) => new T.Vector2(...p)))
    const g = new T.ExtrudeGeometry(shape, {
      depth: thickness,
      bevelEnabled: bevel > 0,
      bevelThickness: bevel,
      bevelSize: bevel,
      bevelSegments: 1,
      curveSegments: 2,
    })
    return add(g.translate(0, 0, z - thickness / 2), c, 0.09)
  }
  function local(pos, rotation, fn) {
    const start = parts.length
    fn()
    const q = new T.Quaternion().setFromEuler(new T.Euler(...rotation))
    for (let i = start; i < parts.length; i++) parts[i].applyQuaternion(q).translate(...pos)
  }
  function diamond(x, y, z, w, c) {
    block([x, y, z], [w, w, 0.008], c, [0, 0, Math.PI / 4])
  }
  // Four splayed saplings, a pair of trestles and a braced rear frame.
  for (const s of [-1, 1]) {
    const x = s * 0.743
    for (const f of [-1, 1]) {
      const at = (y) => [x + s * (0.071 - y * 0.09), y, f * (0.34 - y * 0.092) - 0.033]
      log(at(0.014), at(0.894), 0.091, s * f > 0 ? 0x713925 : 0x814228, 0.079)
      bundle(at(0.182), at(0.247), 0.097)
      bundle(at(0.696), at(0.79), 0.093, 4)
      const tip = V(at(0.48))
        .add(V([s * 0.133, 0.088, f * 0.01]))
        .toArray()
      log(at(0.46), tip, 0.043, bark, 0.03)
      rod([s * 0.78, 0.22, f * 0.3 - 0.033], [s * 0.33, 0.78, f * 0.234 - 0.033], 0.042, oak, 0.049)
      for (let j = 0; j < 4; j++) {
        const p = V(at(0.705 + j * 0.023))
        p.z += f * 0.086
        rod(
          p
            .clone()
            .add(V([-0.025, 0, 0]))
            .toArray(),
          p
            .clone()
            .add(V([0.025, 0.016, 0]))
            .toArray(),
          0.006,
          light,
        )
      }
    }
    log([x, 0.813, -0.466], [x, 0.813, 0.4], 0.092, oak)
    log([s * 0.79, 0.213, -0.408], [s * 0.79, 0.213, 0.345], 0.052, oak)
    log([s * 0.73, 0.24, -0.31], [s * 0.726, 0.765, 0.237], 0.044, 0x874325)
    log([s * 0.79, 0.238, 0.243], [s * 0.765, 0.78, -0.31], 0.033, bark)
  }
  for (const z of [-0.305, 0.24]) log([-0.88, 0.759, z], [0.88, 0.759, z], 0.072, 0x68351e)
  log([-0.73, 0.227, -0.304], [0.73, 0.79, -0.303], 0.04, bark)
  for (let i = 0; i < 6; i++)
    log(
      [-0.86 + rnd() * 0.04, 0.261, -0.29 + i * 0.1],
      [0.846 + rnd() * 0.03, 0.261, -0.29 + i * 0.1],
      0.047,
      i % 2 ? honey : oak,
      0.051,
    )
  // Cut branches for the next job.
  for (const [y, z, r, offset] of [
    [0.395, 0.11, 0.087, 0.02],
    [0.397, -0.07, 0.091, -0.04],
    [0.382, -0.218, 0.069, 0],
    [0.534, 0.021, 0.081, -0.07],
    [0.524, -0.14, 0.072, 0.02],
  ]) {
    log([-0.696 + offset, y, z], [0.148 + offset, y + 0.018, z + 0.025], r, 0x6a3721, r * 0.91)
  }
  bundle([-0.31, 0.462, -0.023], [-0.24, 0.462, -0.023], 0.236, 3)
  for (let i = 0; i < 4; i++)
    log([0.285 + i * 0.096, 0.349, -0.28], [0.28 + i * 0.1, 0.362, 0.206 + rnd() * 0.06], 0.043, oak)
  // Each board has its own outline, chips, grain and knots.
  for (let i = 0; i < 4; i++) {
    const h = 0.961 + (i % 2 ? 0.005 : 0),
      z = -0.368 + i * 0.218,
      L = -0.964 + rnd() * 0.034,
      R = 0.958 - rnd() * 0.046
    local([0, h - 0.054, z], [-Math.PI / 2, 0, 0], () => {
      cut(
        [
          [L, -0.066],
          [L + 0.015, -0.09],
          [-0.31, -0.094],
          [0.213, -0.092],
          [0.244, -0.075],
          [0.26, -0.092],
          [R - 0.028, -0.091],
          [R, -0.059],
          [R, 0.078],
          [R - 0.037, 0.093],
          [0.264, 0.09],
          [-0.514, 0.094],
          [L, 0.085],
          [L - 0.004, 0.024],
          [L + 0.091, 0.007],
          [L, -0.003],
        ],
        0.084,
        [0xd38747, 0xe19951, 0xc7793b, 0xd78d48][i],
        0.012,
      )
      for (let j = 0; j < 15; j++) {
        const x = -0.91 + rnd() * 1.42,
          y = -0.077 + rnd() * 0.153,
          l = 0.038 + rnd() * 0.374
        cut(
          [
            [x, y],
            [x + l * 0.6, y - 0.004 - rnd() * 0.004],
            [x + l, y + 0.004],
            [x + l * 0.46, y + 0.002],
          ],
          0.001,
          j % 3 ? 0xeeaa61 : 0xaa5c30,
          0,
          0.0544,
        )
      }
      for (const x of [-0.74, 0.74]) {
        rod([x, 0, 0.052], [x, 0, 0.059], 0.026, bark)
        rod([x, 0, 0.059], [x, 0, 0.061], 0.017, oak)
      }
      const x = [-0.35, 0.4, -0.54, -0.22][i]
      for (let j = 0; j < 3; j++)
        block(
          [x, 0.02, 0.0555 + j * 0.0006],
          [0.103 - j * 0.034, 0.024 - j * 0.006, 0.0007],
          [0xb96a33, 0xea9b4e, oak][j],
          [0, 0, -0.09],
        )
      for (const s of [-1, 1])
        for (let j = -1; j < 2; j++)
          block(
            [s < 0 ? L - 0.012 : R + 0.012, 0, j * 0.021],
            [0.003, 0.1 + rnd() * 0.038, 0.006],
            0xb36734,
            [0.08, 0, 0],
          )
    })
  }
  // Lashings loop across the end boards.
  for (const s of [-1, 1]) {
    for (let k = 0; k < 3; k++) {
      const x = s * (0.807 + 0.023 * k)
      for (const [y, z, Y, Z] of [
        [0.976, -0.459, 0.976, 0.368],
        [0.977, 0.365, 0.946, 0.393],
        [0.946, 0.393, 0.803, 0.39],
        [0.803, 0.39, 0.713, 0.293],
        [0.976, -0.459, 0.933, -0.483],
        [0.94, -0.483, 0.791, -0.46],
        [0.791, -0.46, 0.717, 0.292],
      ]) {
        rod([x, y, z], [x, Y, Z], 0.0125, k === 1 ? 0xe29d4b : 0xffcb7b)
      }
    }
  }
  // Small front vise with a hardwood spindle and toggle.
  block([0.46, 0.812, 0.322], [0.38, 0.171, 0.124], bark)
  block([0.46, 0.847, 0.417], [0.364, 0.177, 0.084], oak)
  block([0.46, 0.926, 0.419], [0.38, 0.045, 0.089], honey)
  rod([0.46, 0.823, 0.447], [0.46, 0.823, 0.488], 0.064, dark)
  rod([0.46, 0.823, 0.472], [0.46, 0.823, 0.497], 0.047, light)
  for (const x of [0.33, 0.59]) rod([x, 0.825, 0.453], [x, 0.825, 0.467], 0.02, light)
  rod([0.366, 0.678, 0.472], [0.554, 0.967, 0.472], 0.0145, honey)
  for (const [x, y] of [
    [0.366, 0.678],
    [0.554, 0.967],
  ])
    rod([x - 0.01, y - 0.015, 0.472], [x + 0.01, y + 0.015, 0.472], 0.026, oak)
  // A folded linen apron, a carved insignia, mallet and a few shavings.
  block([-0.525, 0.975, 0.22], [0.256, 0.012, 0.348], teal)
  block([-0.525, 0.819, 0.393], [0.256, 0.324, 0.016], teal)
  for (const x of [-0.63, -0.42]) {
    block([x, 0.982, 0.221], [0.009, 0.003, 0.344], mint)
    block([x, 0.817, 0.402], [0.009, 0.32, 0.003], mint)
  }
  for (const y of [0.68, 0.696]) block([-0.525, y, 0.403], [0.255, 0.008, 0.003], light)
  diamond(-0.525, 0.832, 0.403, 0.094, light)
  diamond(-0.525, 0.832, 0.408, 0.057, ink)
  diamond(-0.525, 0.832, 0.413, 0.023, light)
  local([-0.454, 1.052, -0.15], [0, -0.62, 0], () => {
    log([-0.142, 0, 0], [0.16, 0, 0], 0.088, honey)
    rod([0, 0, -0.109], [0, -0.064, 0.481], 0.026, oak, 0.032)
    bundle([0, -0.039, 0.332], [0, -0.052, 0.45], 0.034, 5, [ink, teal, teal, teal, ink])
    for (const x of [-0.093, 0.102]) bundle([x, 0, 0], [x + 0.032, 0, 0], 0.093, 2)
  })
  local([0.46, 0.987, -0.174], [0, 0.31, 0], () => {
    block([0, 0, 0], [0.434, 0.036, 0.096], light)
    block([-0.076, 0.036, 0.077], [0.402, 0.045, 0.091], honey, [0, 0.24, 0])
  })
  for (let i = 0; i < 14; i++)
    block(
      [0.018 + rnd() * 0.282, 0.974 + rnd() * 0.006, 0.028 + rnd() * 0.204],
      [0.018 + rnd() * 0.057, 0.007, 0.012],
      i % 3 ? light : oak,
      [rnd() * 0.18, rnd() * 4, 0],
    )
  const bench = finish('Werkbank')
  function grip(start, end, r = 0.046) {
    const at = (y) => [0, y, 0]
    rod(at(start), at(end), r * 0.79, oak, r * 0.9)
    rod(at(start), at(start + 0.035), r * 1.17, honey, r * 1.42)
    bundle(at(start + 0.036), at(start + 0.255), r * 1.14, 9, [
      ink,
      teal,
      teal,
      0x29716b,
      teal,
      teal,
      0x29716b,
      teal,
      ink,
    ])
    for (const y of [start + 0.03, start + 0.254]) rod(at(y), at(y + 0.016), r * 1.25, light)
    if (end > start + 0.31)
      for (const side of [-1, 1])
        rod([0, start + 0.272, side * r * 0.79], [0, end, side * r * 0.86], 0.006, honey, 0.003)
  }
  function badge(y, z = 0.078) {
    for (const s of [-1, 1]) {
      diamond(0, y, s * z, 0.064, ink)
      diamond(0, y, s * (z + 0.006), 0.044, light)
      diamond(0, y, s * (z + 0.012), 0.019, oak)
    }
  }
  function faces(fn) {
    fn()
    local([0, 0, 0], [0, Math.PI, 0], fn)
  }
  grip(0, 0.881)
  cut(
    [
      [-0.128, 0.72],
      [-0.131, 0.837],
      [0.08, 0.852],
      [0.29, 0.919],
      [0.339, 0.856],
      [0.358, 0.726],
      [0.335, 0.611],
      [0.273, 0.528],
      [0.195, 0.632],
      [0.094, 0.684],
    ],
    0.09,
    honey,
    0.021,
  )
  for (let s of [-1, 1]) {
    cut(
      [
        [0.222, 0.893],
        [0.29, 0.919],
        [0.339, 0.856],
        [0.358, 0.726],
        [0.335, 0.611],
        [0.273, 0.528],
        [0.218, 0.609],
        [0.272, 0.69],
        [0.282, 0.788],
      ],
      0.007,
      light,
      0.004,
      s * 0.066,
    )
    cut(
      [
        [0.097, 0.741],
        [0.231, 0.706],
        [0.186, 0.749],
        [0.245, 0.78],
        [0.12, 0.776],
      ],
      0.005,
      oak,
      0,
      s * 0.068,
    )
  }
  bundle([0, 0.676, 0], [0, 0.88, 0], 0.084, 7, [bark, flax, teal, teal, teal, flax, bark])
  badge(0.78, 0.087)
  const axe = finish('Axt (Holz)')
  grip(0.046, 0.76, 0.04)
  for (const s of [-1, 1]) {
    rod([0, 0.733, 0], [s * 0.101, 0.891, 0], 0.034, honey, 0.028)
  }
  rod([-0.117, 0.907, 0], [0.117, 0.907, 0], 0.035, oak)
  bundle([-0.077, 0.907, 0], [0.077, 0.907, 0], 0.038, 6, [teal, 0x28726b])
  cut(
    [
      [-0.153, 0.29],
      [-0.158, 0.144],
      [-0.118, 0.064],
      [0, 0],
      [0.118, 0.064],
      [0.158, 0.144],
      [0.153, 0.29],
    ],
    0.049,
    honey,
    0.016,
  )
  faces(() => {
    cut(
      [
        [-0.153, 0.159],
        [-0.104, 0.094],
        [0, 0.053],
        [0.104, 0.094],
        [0.153, 0.159],
        [0.118, 0.064],
        [0, 0],
        [-0.118, 0.064],
      ],
      0.009,
      light,
      0.003,
      0.042,
    )
    cut(
      [
        [-0.022, 0.298],
        [-0.012, 0.108],
        [0, 0.085],
        [0.012, 0.108],
        [0.022, 0.298],
      ],
      0.024,
      oak,
      0.008,
      0.049,
    )
    for (const s of [-1, 1])
      cut(
        [
          [s * 0.075, 0.283],
          [s * 0.088, 0.139],
          [s * 0.094, 0.237],
        ],
        0.005,
        0xe69d55,
        0,
        0.043,
      )
  })
  bundle([0, 0.265, 0], [0, 0.371, 0], 0.058, 4, [ink, teal, teal, flax])
  badge(0.309, 0.066)
  const shovel = finish('Schaufel (Holz)')
  grip(0, 0.907)
  cut(
    [
      [-0.369, 0.601],
      [-0.293, 0.739],
      [-0.164, 0.832],
      [0, 0.86],
      [0.164, 0.832],
      [0.293, 0.739],
      [0.369, 0.601],
      [0.242, 0.694],
      [0.134, 0.73],
      [0, 0.726],
      [-0.134, 0.73],
      [-0.242, 0.694],
    ],
    0.075,
    honey,
    0.012,
  )
  faces(() => {
    for (const s of [-1, 1]) {
      cut(
        [
          [s * 0.369, 0.601],
          [s * 0.293, 0.739],
          [s * 0.22, 0.79],
          [s * 0.19, 0.762],
          [s * 0.245, 0.698],
        ],
        0.004,
        light,
        0.002,
        0.05,
      )
      cut(
        [
          [s * 0.045, 0.765],
          [s * 0.22, 0.761],
          [s * 0.143, 0.788],
          [s * 0.045, 0.798],
        ],
        0.005,
        oak,
        0,
        0.05,
      )
    }
  })
  bundle([0, 0.7, 0], [0, 0.888, 0], 0.078, 7, [bark, flax, teal, teal, teal, flax, bark])
  badge(0.793, 0.079)
  const pick = finish('Spitzhacke (Holz)')
  grip(0.018, 0.335)
  cut(
    [
      [-0.078, 0.298],
      [-0.061, 0.79],
      [-0.075, 0.869],
      [0, 1.017],
      [0.075, 0.869],
      [0.061, 0.79],
      [0.078, 0.298],
    ],
    0.042,
    light,
    0.012,
  )
  faces(() => {
    cut(
      [
        [-0.049, 0.318],
        [-0.038, 0.8],
        [-0.05, 0.859],
        [0, 0.968],
        [0.05, 0.859],
        [0.038, 0.8],
        [0.049, 0.318],
      ],
      0.018,
      honey,
      0.003,
      0.037,
    )
    cut(
      [
        [0, 0.35],
        [-0.023, 0.829],
        [0, 0.916],
        [0.009, 0.863],
      ],
      0.005,
      0xde914c,
      0,
      0.05,
    )
    diamond(0, 0.426, 0.052, 0.044, oak)
    diamond(0, 0.426, 0.058, 0.022, light)
  })
  cut(
    [
      [-0.197, 0.358],
      [-0.176, 0.287],
      [-0.061, 0.283],
      [0, 0.24],
      [0.061, 0.283],
      [0.176, 0.287],
      [0.197, 0.358],
      [0.075, 0.33],
      [0, 0.376],
      [-0.075, 0.33],
    ],
    0.099,
    oak,
    0.011,
  )
  faces(() => {
    for (const s of [-1, 1]) diamond(s * 0.147, 0.319, 0.063, 0.029, light)
    diamond(0, 0.316, 0.065, 0.104, light)
    diamond(0, 0.316, 0.071, 0.074, ink)
    diamond(0, 0.316, 0.078, 0.046, mint)
  })
  rod([0, 0, 0], [0, 0.056, 0], 0.049, honey, 0.074)
  const sword = finish('Schwert (Holz)')
  return [bench, axe, shovel, pick, sword]
}
