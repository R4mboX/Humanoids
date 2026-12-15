import * as T from 'three'
import { mergeGeometries, mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js'
import { model } from './base.js'

// Negative Z is forward in the game. Build the costume facing the viewer and rotate back on export.
const dark = 0x472722,
  leather = 0x754028,
  tan = 0xa8582d,
  honey = 0xc37a38,
  pale = 0xffc167,
  amber = 0xe99546,
  teal = 0x207574,
  ink = 0x103c42,
  mint = 0x61d0b1,
  warm = 0xffd48d,
  hair = 0x70383a
export function outfit() {
  let seed = 9034
  const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647
  let parts = []
  const mat = new T.MeshStandardMaterial({ roughness: 0.88, vertexColors: true })
  function pack(name) {
    const g = mergeVertices(mergeGeometries(parts), 0.00001)
    g.rotateY(Math.PI)
    const m = new T.Mesh(g, mat)
    m.name = name
    parts = []
    return m
  }
  function add(g, c, x, y, z, rz = 0, ry = 0, rx = 0) {
    const p = g.attributes.position
    const colors = new Float32Array(p.count * 3)
    for (let i = 0; i < p.count; i += 6) {
      const col = new T.Color(c).multiplyScalar(0.95 + rand() * 0.1)
      for (let j = i; j < Math.min(p.count, i + 6); j++) col.toArray(colors, 3 * j)
    }
    g.setAttribute('color', new T.BufferAttribute(colors, 3))
    g.deleteAttribute('uv')
    g.rotateX(rx).rotateY(ry).rotateZ(rz).translate(x, y, z)
    parts.push(g)
  }
  function box(c, x, y, z, w, h, d, ...angle) {
    add(new T.BoxGeometry(w, h, d).toNonIndexed(), c, x, y, z, ...angle)
  }
  function plate(c, x, y, z, pts, d, b = 0.004, angle = 0) {
    const shape = new T.Shape(pts.map((p) => new T.Vector2(...p)))
    const g = new T.ExtrudeGeometry(shape, {
      depth: d,
      bevelEnabled: !!b,
      bevelThickness: b,
      bevelSize: b,
      bevelSegments: 1,
    }).translate(0, 0, -d / 2)
    add(g, c, x, y, z, angle)
  }
  // Chamfered wooden bands. Each band can match the width of the limb.
  function band(c, x, y, z, w, h, d, r = 0.02) {
    const a = w / 2,
      b = d / 2
    const shape = new T.Shape(
      [
        [-a + r, b],
        [a - r, b],
        [a, b - r],
        [a, -b + r],
        [a - r, -b],
        [-a + r, -b],
        [-a, -b + r],
        [-a, b - r],
      ].map((p) => new T.Vector2(...p)),
    )
    add(
      new T.ExtrudeGeometry(shape, { depth: h, bevelEnabled: false }).translate(0, 0, -h / 2),
      c,
      x,
      y,
      z,
      0,
      0,
      Math.PI / 2,
    )
  }
  function emblem(x, y, z, w) {
    for (const [i, col] of [dark, pale, ink, mint].entries())
      box(
        col,
        x,
        y,
        z + i * 0.007,
        w * [1, 0.88, 0.62, 0.31][i],
        w * [1, 0.88, 0.62, 0.31][i],
        0.012,
        Math.PI / 4,
      )
  }
  function grain(x, y, z, w, h, angle = 0) {
    for (let k = 0; k < 4; k++) {
      const dir = k % 2 ? -1 : 1,
        len = (0.09 + 0.18 * rand()) * w
      const dx = dir * w * (0.23 + rand() * 0.08),
        dy = (rand() - 0.5) * h * 0.65
      plate(
        k % 3 ? 0xffbe6c : 0x864220,
        x + dx * Math.cos(angle) - dy * Math.sin(angle),
        y + dx * Math.sin(angle) + dy * Math.cos(angle),
        z,
        [
          [0, 0],
          [len / 2, 0.003],
          [-len / 2, 0.005],
          [-len * 0.37, 0],
        ],
        0.001,
        0,
        angle,
      )
    }
  }
  const player = model({ id: '0b1' }).group
  player.name = 'Charakter'
  player.children.forEach((m, i) => {
    m.material = new T.MeshStandardMaterial({
      color: [0x287a7a, 0xefad72, hair, 0xffbb61][i] ?? m.material.color,
      roughness: 0.93,
    })
    if (i === 2) m.visible = false
    if (i === 6 || i === 10) m.material.color.setHex(0x398d8d)
  })
  // Preserve the original player's proportions, eyes and scarf. Add individual locks and cuffs.
  box(hair, 0, 1.773, -0.032, 0.605, 0.183, 0.572)
  box(0x542a2a, 0, 1.589, -0.248, 0.57, 0.352, 0.073)
  const extras = []
  for (const s of [-1, 1]) {
    box(hair, s * 0.273, 1.631, -0.018, 0.048, 0.215, 0.5)
    box(0xeea169, s * 0.278, 1.476, -0.02, 0.051, 0.097, 0.083)
    box(0x492531, s * 0.122, 1.584, 0.26, 0.092, 0.017, 0.024, s * 0.06)
    box(0xffe6c6, s * 0.122 - 0.013, 1.526, 0.258, 0.019, 0.018, 0.004)
    box(0xe28b61, s * 0.168, 1.432, 0.252, 0.071, 0.023, 0.009)
    const saved = parts
    parts = []
    box(ink, s * 0.37, 0.737, 0, 0.183, 0.058, 0.222)
    box(teal, s * 0.37, 0.776, 0, 0.186, 0.035, 0.224)
    box(pale, s * 0.37, 0.755, 0, 0.19, 0.012, 0.229)
    box(0xf8b37a, s * 0.303, 0.619, 0.13, 0.06, 0.085, 0.055)
    extras.push(pack('Manschette'))
    box(0x192c40, s * 0.146, 0.071, 0.026, 0.246, 0.142, 0.368)
    box(0x403037, s * 0.146, 0.118, 0.016, 0.248, 0.041, 0.358)
    extras.push(pack('Schuh'))
    parts = saved
  }
  for (let j = 0; j < 7; j++) {
    const h = [0.172, 0.145, 0.114, 0.092, 0.121, 0.137, 0.2][j]
    box(
      [0x71322c, 0x874238, 0x783933][j % 3],
      (j - 3) * 0.08,
      1.806 - h / 2,
      0.253,
      0.083,
      h,
      0.058,
      (j - 3) * 0.022,
    )
  }
  box(0x9b5146, 0, 1.392, 0.252, 0.061, 0.014, 0.006)
  const face = pack('Haare und Gesicht')
  box(0xe09139, 0.11, 1.132, 0.189, 0.132, 0.169, 0.034, 0.17)
  band(ink, 0, 0.687, 0, 0.566, 0.078, 0.379)
  box(pale, 0, 0.688, 0.199, 0.102, 0.069, 0.023)
  box(leather, 0, 0.688, 0.213, 0.063, 0.036, 0.009)
  const details = pack('Kleidung')
  player.add(details, ...extras, face)
  player.remove(player.children[2])

  // Helmet, with layered wooden lames, bound rim, cheek pieces and two leaves.
  band(leather, 0, 1.76, -0.019, 0.666, 0.203, 0.629, 0.069)
  for (let i = -3; i <= 3; i++) {
    const h = 0.139 - 0.008 * i * i
    box(i % 2 ? amber : honey, i * 0.092, 1.771 + h * 0.5, -0.016, 0.091, h, 0.64)
    box(i % 2 ? honey : tan, i * 0.092, 1.771 + h * 0.5, 0.306, 0.086, h, 0.014)
    box(pale, i * 0.092, 1.766 + h, 0.304, 0.085, 0.01, 0.024)
  }
  band(ink, 0, 1.712, -0.005, 0.701, 0.108, 0.657, 0.049)
  band(teal, 0, 1.717, -0.004, 0.709, 0.068, 0.663, 0.049)
  band(pale, 0, 1.756, -0.005, 0.707, 0.015, 0.669, 0.049)
  band(tan, 0, 1.654, 0.012, 0.731, 0.04, 0.706, 0.066)
  band(amber, 0, 1.666, 0.017, 0.736, 0.023, 0.709, 0.065)
  for (const s of [-1, 1]) {
    box(amber, s * 0.313, 1.522, -0.011, 0.092, 0.286, 0.528)
    box(tan, s * 0.343, 1.516, -0.012, 0.041, 0.25, 0.446)
    box(leather, s * 0.292, 1.52, 0.265, 0.101, 0.267, 0.059, -s * 0.057)
    box(honey, s * 0.292, 1.535, 0.299, 0.086, 0.238, 0.024, -s * 0.057)
    box(pale, s * 0.292, 1.478, 0.314, 0.03, 0.03, 0.01, Math.PI / 4)
    box(warm, s * 0.21, 1.709, 0.332, 0.022, 0.022, 0.01, Math.PI / 4)
    for (const z of [-0.174, 0, 0.174]) box(pale, s * 0.366, 1.538, z, 0.012, 0.023, 0.023)
  }
  box(0x90542b, 0, 1.486, -0.297, 0.56, 0.295, 0.052)
  for (const y of [1.435, 1.545]) box(honey, 0, y, -0.327, 0.566, 0.087, 0.033)
  emblem(0, 1.74, 0.371, 0.126)
  plate(
    0x226554,
    -0.264,
    1.78,
    0.185,
    [
      [-0.008, -0.034],
      [-0.117, 0.02],
      [-0.162, 0.125],
      [-0.065, 0.097],
    ],
    0.033,
  )
  plate(
    0x52af83,
    -0.264,
    1.78,
    0.204,
    [
      [-0.008, -0.034],
      [-0.06, 0.124],
      [0.001, 0.212],
      [0.042, 0.105],
    ],
    0.03,
  )
  box(0xb4dc81, -0.271, 1.864, 0.225, 0.009, 0.15, 0.008, -0.08)
  const helmet = pack('Helm (Holz)')

  // Cuirass. Shoulder pieces are separate to allow attachment to arm joints.
  band(leather, 0, 0.944, 0, 0.584, 0.459, 0.425, 0.046)
  for (const s of [-1, 1]) {
    box(dark, s * 0.194, 1.17, 0, 0.103, 0.114, 0.553)
    box(tan, s * 0.194, 1.17, 0, 0.081, 0.114, 0.565)
    box(pale, s * 0.194, 1.19, 0.288, 0.03, 0.03, 0.008)
    box(ink, s * 0.21, 1.067, -0.223, 0.066, 0.288, 0.03, s * 0.06)
  }
  for (let i = 0; i < 4; i++) {
    const y = 0.794 + i * 0.106,
      w = 0.235 + i * 0.008,
      z = 0.238 + i * 0.012
    for (const s of [-1, 1]) {
      const x = s * (w / 2 + 0.006)
      box([tan, honey, 0xb16432, amber][i], x, y, z, w, 0.104, 0.047, s * 0.176)
      box(i % 2 ? 0xf8b960 : 0xda924d, x, y + 0.042, z + 0.025, w, 0.012, 0.008, s * 0.176)
      grain(x, y, z + 0.025, w, 0.092, s * 0.176)
      box(pale, s * (w - 0.036), y + 0.015, z + 0.03, 0.02, 0.02, 0.012)
    }
    box(i % 2 ? tan : honey, 0, y, -0.22, 0.5, 0.097, 0.025)
  }

  for (const s of [-1, 1]) box(dark, s * 0.012, 0.962, -0.256 + s * 0.004, 0.063, 0.512, 0.025, s * 0.67)
  band(ink, 0, 0.703, 0, 0.6, 0.073, 0.465)
  band(teal, 0, 0.707, 0, 0.602, 0.044, 0.47)
  box(pale, 0, 0.703, 0.244, 0.114, 0.07, 0.02)
  box(leather, 0, 0.703, 0.256, 0.068, 0.036, 0.008)
  plate(
    ink,
    0,
    1.034,
    0.305,
    [
      [-0.099, 0.123],
      [0.099, 0.123],
      [0.091, -0.042],
      [0, -0.153],
      [-0.091, -0.042],
    ],
    0.015,
  )
  emblem(0, 1.045, 0.324, 0.132)
  box(pale, 0, 0.962, -0.28, 0.071, 0.071, 0.015, Math.PI / 4)
  box(ink, 0, 0.962, -0.292, 0.04, 0.04, 0.011, Math.PI / 4)
  const chest = pack('Brustplatte')
  const shoulders = []
  for (const s of [-1, 1]) {
    for (let i = 0; i < 3; i++) {
      const x = s * (0.405 - i * 0.022),
        y = 1.054 + i * 0.075
      band(i === 0 ? leather : i === 1 ? tan : honey, x, y, 0, 0.229, 0.074, 0.407 - i * 0.022, 0.042)
      band(i === 2 ? pale : amber, x, y + 0.032, 0, 0.23, 0.012, 0.413 - i * 0.022, 0.042)
      box(pale, x, y, 0.208 - i * 0.011, 0.022, 0.022, 0.009)
    }
    shoulders.push(pack(s < 0 ? 'Schulter rechts' : 'Schulter links'))
  }
  const body = new T.Group()
  body.name = 'Rüstung (Holz)'
  body.add(chest, ...shoulders)
  const legs = new T.Group(),
    boots = new T.Group()
  legs.name = 'Beinschienen (Holz)'
  boots.name = 'Stiefel (Holz)'
  for (const s of [-1, 1]) {
    const x = s * 0.146
    band(ink, x, 0.475, 0, 0.269, 0.295, 0.354)
    for (let j = 0; j < 3; j++) {
      const y = 0.43 + j * 0.084
      band(j % 2 ? honey : tan, x, y, 0, 0.272, 0.076, 0.374, 0.027)
      band(j % 2 ? pale : amber, x, y + 0.029, 0, 0.275, 0.015, 0.378, 0.024)
      grain(x, y, 0.19, 0.242, 0.067)
    }
    band(leather, x, 0.315, 0.005, 0.264, 0.141, 0.35)
    plate(
      0x824227,
      x,
      0.335,
      0.207,
      [
        [-0.104, 0.065],
        [0.104, 0.065],
        [0.099, -0.043],
        [0, -0.086],
        [-0.099, -0.043],
      ],
      0.061,
      0.009,
    )
    emblem(x, 0.341, 0.245, 0.076)
    legs.add(pack(s < 0 ? 'Beinschiene rechts' : 'Beinschiene links'))
    band(dark, x, 0.028, 0.052, 0.281, 0.056, 0.465, 0.038)
    band(tan, x, 0.102, 0.054, 0.277, 0.107, 0.462, 0.035)
    band(0xd58a4a, x, 0.143, 0.058, 0.276, 0.042, 0.456, 0.034)
    band(leather, x, 0.191, -0.012, 0.276, 0.094, 0.344, 0.031)
    band(teal, x, 0.213, -0.012, 0.28, 0.044, 0.359)
    band(pale, x, 0.242, -0.012, 0.282, 0.018, 0.363)
    for (const d of [-1, 1]) box(honey, x + 0.068 * d, 0.133, 0.175, 0.016, 0.081, 0.223)
    grain(x, 0.093, 0.287, 0.25, 0.065)
    boots.add(pack(s < 0 ? 'Stiefel rechts' : 'Stiefel links'))
  }
  return [player, helmet, body, legs, boots]
}
