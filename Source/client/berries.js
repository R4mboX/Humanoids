import * as T from 'three'
import { mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js'
import { crops } from '../shared/berries.js'
const V = (x = 0, y = 0, z = 0) => new T.Vector3(x, y, z),
  up = V(0, 1, 0),
  tau = Math.PI * 2
const tint = (c, v) => new T.Color(c).multiplyScalar(v)
const sphere = new T.DodecahedronGeometry(1, 0)
const leafy = new T.MeshStandardMaterial({ vertexColors: true, side: T.DoubleSide, roughness: 0.89 })
const glossy = new T.MeshStandardMaterial({ vertexColors: true, side: T.DoubleSide, roughness: 0.41 })
export function plant(type, single = false) {
  let seed = type ? 899 : 2881
  const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647
  let p = [],
    rgb = []
  function finish(name, material = leafy) {
    const g = new T.BufferGeometry()
    g.setAttribute('position', new T.Float32BufferAttribute(p, 3))
    g.setAttribute('color', new T.Float32BufferAttribute(rgb, 3))
    g.computeVertexNormals()
    const mesh = new T.Mesh(mergeVertices(g, 0.00001), material)
    mesh.name = name
    mesh.castShadow = mesh.receiveShadow = true
    p = []
    rgb = []
    return mesh
  }
  function tri(a, b, c, col) {
    p.push(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z)
    const { r, g, b: blue } = new T.Color(col)
    rgb.push(r, g, blue, r, g, blue, r, g, blue)
  }
  function shape(geo, at, scale, color, rot = new T.Quaternion(), variation = 0.08) {
    const pos = geo.attributes.position
    const get = (i) => V().fromBufferAttribute(pos, i).multiply(scale).applyQuaternion(rot).add(at)
    for (let i = 0; i < pos.count; i += 3)
      tri(get(i), get(i + 1), get(i + 2), tint(color, 1 + variation * (rnd() - 0.5)))
  }
  function pebble(a, x, y, z, c) {
    shape(sphere, a, V(x, y, z), c)
  }
  function stem(a, b, r, t, c) {
    const d = b.clone().sub(a)
    const cylinder = new T.CylinderGeometry(t, r, d.length(), 6).toNonIndexed()
    shape(
      cylinder,
      a.clone().lerp(b, 0.5),
      V(1, 1, 1),
      c,
      new T.Quaternion().setFromUnitVectors(up, d.normalize()),
    )
    cylinder.dispose()
  }
  function branch(nodes, r, t, c) {
    const dr = (t - r) / (nodes.length - 1)
    for (let i = 1; i < nodes.length; i++) stem(nodes[i - 1], nodes[i], r + (i - 1) * dr, r + i * dr, c)
  }
  // Folded, toothed leaf with a light central vein. Angles start in the positive Z direction.
  function leaf(base, az, el, len, col, wide = 0.37, sag = 0.27, roll = 0, teeth = true) {
    const f = V(Math.sin(az), 0, Math.cos(az)),
      s = V(Math.cos(az), roll, -Math.sin(az))
    const at = (u, v = 0, lift = 0) =>
      base
        .clone()
        .addScaledVector(f, len * u * Math.cos(el))
        .addScaledVector(s, len * v)
        .addScaledVector(up, len * (u * Math.sin(el) - sag * u * u + lift + 0.18 * Math.abs(v)))
    const contour = teeth
      ? [
          [0, 0],
          [0.21, 0.64],
          [0.38, 0.96],
          [0.42, 0.8],
          [0.59, 1],
          [0.61, 0.83],
          [0.78, 0.79],
          [0.78, 0.57],
          [1, 0],
        ]
      : [
          [0, 0],
          [0.41, 1],
          [1, 0],
        ]
    for (const sign of [-1, 1]) {
      const middle = at(0.49, 0)
      for (let j = 1; j < contour.length; j++) {
        const [u, v] = contour[j - 1],
          [x, y] = contour[j]
        const a = at(u, sign * v * wide),
          b = at(x, sign * y * wide)
        tri(middle, sign > 0 ? b : a, sign > 0 ? a : b, tint(col, (sign > 0 ? 1 : 0.8) * (0.9 + j * 0.03)))
      }
      if (teeth) {
        const c = tint(col, 1.56)
        tri(at(0.02, 0, 0.009), at(0.49, sign * 0.019, 0.009), at(0.93, 0, 0.009), c)
        for (const k of [0.31, 0.53])
          tri(
            at(k, 0, 0.012),
            at(k + 0.24, sign * wide * 0.76, 0.012),
            at(k + 0.043, 0, 0.009),
            tint(col, 1.31),
          )
      }
    }
  }
  function spray(base, a, e, l, bright) {
    for (const j of [-1, 1, 0])
      leaf(
        base,
        a + j * 0.96,
        e - Math.abs(j) * 0.18,
        l * (j === 0 ? 1 : 0.8),
        tint(type ? 0x62ac36 : 0x499949, bright * (0.77 + rnd() * 0.43)),
        type ? 0.46 : 0.39,
        0.19 + rnd() * 0.18,
        (rnd() - 0.5) * 0.8,
      )
  }
  function flower(center, sz) {
    for (let i = 0; i < 5; i++) {
      const a = (tau * i) / 5
      const dir = V(Math.sin(a), Math.cos(a) * 0.86, -Math.cos(a) * 0.5)
      const pos = center.clone().addScaledVector(dir, sz * 0.56)
      pebble(pos, 0.46 * sz, 0.42 * sz, 0.37 * sz, type ? 0xfff9df : 0xffe6f4)
    }
    pebble(center.clone().add(V(0, 0.1 * sz, 0.25 * sz)), sz * 0.395, sz * 0.397, sz * 0.35, 0xffbb27)
  }
  const fruit = []
  if (single) fruit.push(V(0, 0.09, 0))
  else if (!type) {
    const canes = [
      [
        [-0.052, 0, 0.007],
        [-0.18, 0.24, 0.05],
        [-0.316, 0.56, 0.05],
        [-0.473, 0.69, 0.055],
        [-0.487, 0.699, 0.281],
      ],
      [
        [0.035, 0, 0],
        [0.08, 0.32, -0.03],
        [0.26, 0.55, 0.013],
        [0.418, 0.702, 0.136],
        [0.476, 0.69, 0.302],
      ],
      [
        [-0.01, 0, -0.02],
        [-0.04, 0.245, -0.12],
        [0.024, 0.59, -0.18],
        [-0.107, 0.855, -0.081],
        [-0.185, 0.938, 0.045],
        [-0.232, 0.883, 0.26],
      ],
      [
        [0.012, 0, 0.043],
        [0.13, 0.19, 0.136],
        [0.136, 0.508, 0.191],
        [0.032, 0.65, 0.26],
        [0.005, 0.602, 0.413],
      ],
      [
        [0.03, 0, 0],
        [0.197, 0.248, -0.097],
        [0.254, 0.623, -0.21],
        [0.235, 0.837, -0.142],
        [0.276, 0.862, 0.047],
      ],
      [
        [-0.018, 0, 0.04],
        [-0.16, 0.172, 0.177],
        [-0.289, 0.342, 0.249],
        [-0.3, 0.446, 0.357],
        [-0.32, 0.401, 0.451],
      ],
      [
        [0, 0, 0],
        [0.21, 0.188, 0.09],
        [0.38, 0.339, 0.102],
        [0.4, 0.455, 0.299],
        [0.348, 0.437, 0.438],
      ],
    ]
    canes.forEach((coords, i) => {
      const nodes = coords.map((a) => V(...a)),
        end = nodes.at(-1),
        s = i === 0 || i === 2 || i === 5 ? -1 : 1
      branch(nodes, 0.022, 0.006, 0x793d2b)
      for (let k = 1; k < nodes.length - 1; k++) {
        const q = nodes[k],
          a = i * 2.7 + k * 1.35
        const tip = q.clone().add(V(0.102 * Math.sin(a), 0.068, 0.109 * Math.cos(a)))
        stem(q, tip, 0.008, 0.004, 0x7f6931)
        spray(tip, a, 0.26 + rnd() * 0.68, 0.176 + rnd() * 0.088, 0.48 + q.y * 0.77)
        const prickle = q.clone().lerp(nodes[k - 1], 0.38)
        stem(prickle, prickle.clone().add(V(-s * 0.024, 0.011, 0.023)), 0.009, 0, 0xb5774a)
      }
      spray(nodes.at(-2), s * 1.4, 0.6, 0.192, 0.59 + end.y * 0.6)
      if (i === 4 || i === 3) {
        flower(end, 0.052)
        const pos = end.clone().add(V(0.103, -0.012, -0.014))
        stem(nodes.at(-2), pos, 0.006, 0.003, 0x478429)
        flower(pos, 0.038)
      } else fruit.push(end)
    })
    // Secondary fans below the fruiting tips and across the back of the bush.
    for (const [i, nodes] of canes.entries()) {
      for (let j = 1; j < nodes.length - 1; j++) {
        const q = V(...nodes[j])
        const dir = q.x < 0 ? -1 : 1
        const b = q.clone().add(V(0.067 * dir, 0.049, -0.087))
        stem(q, b, 0.006, 0.003, 0x59712a)
        spray(b, dir * 2.52, 0.47, 0.216, 0.56 + q.y * 0.63)
        if (i === 5 || i === 6) continue
        for (const k of [-1, 1]) {
          const a = k * (0.91 + rnd() * 0.57)
          leaf(
            q,
            a,
            0.12 + rnd() * 0.43,
            0.184 + 0.033 * rnd(),
            tint(0x64b23e, 0.45 + q.y * 0.55),
            0.37,
            0.6,
            0.46 * k,
          )
        }
      }
    }
    for (const [x, y, z, az] of [
      [-0.316, 0.56, 0.05, -1.03],
      [0.26, 0.55, 0.013, 0.46],
      [-0.107, 0.855, -0.081, 0.18],
      [0.235, 0.837, -0.142, 0.42],
      [0.136, 0.508, 0.191, -0.41],
      [0.38, 0.339, 0.102, 0.41],
      [-0.16, 0.172, 0.177, -0.42],
      [0.13, 0.19, 0.136, 0.3],
    ]) {
      const q = V(x, y, z),
        tip = q.clone().add(V(0.068 * Math.sin(az), 0.035, 0.052))
      stem(q, tip, 0.007, 0.004, 0x798838)
      for (const k of [-1, 0, 1])
        leaf(tip, az + k * 0.91, 0.15, 0.188, tint(0x6ab545, 0.55 + 0.55 * rnd()), 0.36, 0.63, k * 0.4)
    }
    for (let i = 0; i < 9; i++) {
      const a = i * 2.4,
        t = V(0.25 * Math.sin(a), 0.11 + 0.12 * rnd(), 0.24 * Math.cos(a))
      stem(V(), t, 0.012, 0.005, 0x78462b)
      spray(t, a, 0.39, 0.24, 0.56)
    }
  } else {
    for (const [x, z, r] of [
      [-0.065, 0.022, 1],
      [0.158, -0.03, 0.86],
      [-0.235, -0.093, 0.75],
    ]) {
      const o = V(x, 0, z)
      for (let j = 0; j < 8; j++) {
        const a = (tau * j) / 8 + x * 5,
          b = (0.103 + 0.061 * rnd()) * r,
          h = (0.15 + 0.16 * rnd() - 0.073 * Math.cos(a)) * r
        const end = o.clone().add(V(b * Math.sin(a), h, b * Math.cos(a)))
        branch(
          [
            o,
            o
              .clone()
              .lerp(end, 0.58)
              .add(V(0, 0.029, 0)),
            end,
          ],
          0.008,
          0.004,
          0x659430,
        )
        spray(end, a, 0.28 + 0.55 * rnd(), (0.14 + rnd() * 0.068) * r, 0.56 + 1.6 * h)
      }
    }
    for (const [x, y, z, a] of [
      [-0.22, 0.241, 0.086, -1.19],
      [0.012, 0.194, 0.117, -0.01],
      [0.212, 0.213, 0.04, 1.04],
      [0.143, 0.316, -0.023, 0.21],
      [-0.151, 0.339, -0.146, -0.52],
    ]) {
      const q = V(x, y, z)
      stem(V(x * 0.57, 0, 0), q, 0.007, 0.004, 0x6a8c22)
      for (const k of [-1, 0, 1])
        leaf(q, a + k * 0.9, 0.14, 0.164, tint(0x5ba936, 0.78 + rnd() * 0.48), 0.43, 0.68, k * 0.26)
    }
    for (const [x, y, z] of [
      [-0.207, 0.455, 0.028],
      [0.229, 0.412, -0.065],
      [0.085, 0.349, 0.175],
      [-0.344, 0.298, 0.155],
      [0.346, 0.238, 0.078],
    ]) {
      const q = V(x, y, z)
      branch([V(x * 0.4, 0, 0), V(x * 0.83, y * 0.75, z * 0.38), q], 0.007, 0.004, 0x6da230)
      flower(q, 0.046 + rnd() * 0.022)
    }
    for (const s of [-1, 1]) {
      const tip = V(s < 0 ? -0.159 : 0.219, s < 0 ? 0.287 : 0.251, s < 0 ? 0.34 : 0.32)
      branch(
        [V(s * 0.098, 0, 0), V(s * 0.073, 0.24, 0.077), V(s * 0.14, 0.349, 0.21), tip],
        0.01,
        0.006,
        0x84b43b,
      )
      fruit.push(tip)
      const runner = V(s * 0.345, 0.03, 0.275)
      branch(
        [V(s * 0.08, 0, 0), V(s * 0.228, 0.044, 0.052), V(s * 0.329, 0.022, 0.154), runner],
        0.006,
        0.004,
        0xab5532,
      )
      spray(runner, s * 0.62, 0.58, 0.122, 0.94)
    }
  }
  const body = single ? null : finish(crops[type].name + ' – Pflanze')
  for (const anchor of fruit) {
    if (type) {
      const rings = [
        [0, 0.019],
        [-0.019, 0.063],
        [-0.056, 0.088],
        [-0.101, 0.079],
        [-0.148, 0.053],
        [-0.189, 0.014],
        [-0.192, 0],
      ]
      for (let i = 0; i < rings.length - 1; i++) {
        const [y, r] = rings[i],
          [Y, R] = rings[i + 1]
        const at = (a, h, d) => anchor.clone().add(V(d * Math.sin(a) - h * 0.11, h, Math.cos(a) * d))
        for (let k = 0; k < 12; k++) {
          const a = (tau * k) / 12,
            b = (tau * (k + 1)) / 12
          const c = tint([0xff682c, 0xf73a28, 0xee2423, 0xe21a20, 0xd71622, 0xbb1822][i], 0.85 + 0.22 * rnd())
          tri(at(a, y, r), at(a, Y, R), at(b, Y, R), c)
          if (R > 0) tri(at(a, y, r), at(b, Y, R), at(b, y, r), c)
        }
        if (i > 0 && i < 5)
          for (let k = 0; k < (i === 4 ? 6 : 9); k++) {
            const a = ((k + 0.5 * i) * tau) / (i === 4 ? 6 : 9)
            pebble(at(a, (y + Y) / 2, (r + R) * 0.5), 0.0056, 0.0095, 0.0056, 0xffce68)
          }
      }
    } else {
      for (const [j, n] of [6, 8, 7, 5, 1].entries()) {
        const r = [0.036, 0.051, 0.047, 0.034, 0][j]
        for (let k = 0; k < n; k++) {
          const a = (tau * (k + 0.41 * j)) / n
          const q = anchor
            .clone()
            .add(V(Math.sin(a) * r, -0.025 - 0.033 * j + rnd() * 0.004, Math.cos(a) * r))
          const radius = 0.0275 + rnd() * 0.005
          pebble(
            q,
            radius,
            radius * 0.98,
            radius,
            [0x30204c, 0x5a2868, 0x331c4a, 0x46327a, 0x211638][Math.floor(rnd() * 5)],
          )
          if (k % 2 === 0 && j < 3)
            pebble(
              q.clone().add(V(0.013 * Math.sin(a) - 0.008, 0.022, 0.016 * Math.cos(a))),
              0.007,
              0.004,
              0.006,
              0x9177b4,
            )
        }
      }
    }
    for (let i = 0; i < 7; i++)
      leaf(
        anchor.clone().add(V(0, 0.009, 0)),
        (i * tau) / 7,
        -0.19,
        type ? 0.082 : 0.057,
        0x64932d,
        0.22,
        0.21,
        0,
        false,
      )
  }
  const berries = finish(crops[type].name + ' – Früchte', glossy)
  if (single) return berries
  const group = new T.Group()
  group.name = crops[type].name
  group.add(body, berries)
  return { group, body, berries }
}

const fruitModels = new Map()
export function heldFruit(id) {
  const type = crops.findIndex((c) => c.fruit === id)
  if (type < 0) return
  if (!fruitModels.has(id)) fruitModels.set(id, plant(type, true))
  return fruitModels.get(id).clone()
}

export function bitePose(phase, motion = true) {
  if (phase <= 0 || phase >= 1) return 0
  const lift = T.MathUtils.smoothstep(phase, 0, 0.38) * (1 - T.MathUtils.smoothstep(phase, 0.68, 1))
  if (!motion) return lift * 0.25
  const chew = T.MathUtils.smoothstep(phase, 0.38, 0.68)
  return lift * (1 - 0.085 * Math.sin(2 * Math.PI * chew) ** 2)
}
