import * as T from 'three'
const V = (x, y, z) => new T.Vector3(x, y, z)
export const variants = [
  { name: 'Kompakt', width: 0.312, height: 0.184, depth: 0.238, seed: 2306 },
  { name: 'Flach', width: 0.335, height: 0.123, depth: 0.246, seed: 214 },
  { name: 'Keilförmig', width: 0.302, height: 0.213, depth: 0.223, seed: 348 },
]
export function stone(i) {
  const cfg = variants[i],
    verts = [],
    colors = []
  let seed = cfg.seed
  const r = () => (seed = (seed * 16807) % 2147483647) / 2147483647
  function triangle(a, b, c, shade) {
    const color = new T.Color(shade)
    for (const p of [a, b, c]) {
      verts.push(p.x, p.y, p.z)
      colors.push(color.r, color.g, color.b)
    }
  }
  function polygon(poly, color) {
    for (let k = 1; k + 1 < poly.length; k++) triangle(poly[0], poly[k], poly[k + 1], color)
  }
  function face(a, b, c, light) {
    const col = new T.Color(0x969190).multiplyScalar(light * (0.9 + 0.2 * r()))
    triangle(a, b, c, col)
    if (r() < 0.46 && a.y + b.y + c.y > 0.15) {
      const dx = b.clone().sub(a),
        dz = c.clone().sub(a),
        n = dx.clone().cross(dz).normalize()
      const count = 4
      for (let j = 0; j < count; j++) {
        const u = 0.12 + r() * 0.45,
          v = 0.09 + r() * (0.75 - u),
          f = 0.025 + r() * 0.064
        const p = a.clone().addScaledVector(dx, u).addScaledVector(dz, v).addScaledVector(n, 0.00013)
        const p2 = p.clone().addScaledVector(dx, f * 1.6),
          p3 = p2.clone().addScaledVector(dz, f),
          p4 = p.clone().addScaledVector(dz, f)
        polygon([p, p2, p3, p4], col.clone().multiplyScalar(r() < 0.48 ? 0.51 : 1.55))
      }
    }
  }
  const shape = [
    [
      [-0.78, 0.52],
      [-0.1, 1],
      [0.6, 0.81],
      [1, 0.27],
      [0.78, -0.63],
      [0.15, -1],
      [-0.67, -0.79],
      [-1, -0.19],
    ],
    [
      [-0.94, 0.27],
      [-0.61, 0.87],
      [0.31, 1],
      [0.93, 0.44],
      [1, -0.23],
      [0.5, -0.83],
      [-0.42, -0.96],
      [-0.87, -0.57],
    ],
    [
      [-1, 0.37],
      [-0.48, 0.86],
      [0.54, 1],
      [0.94, 0.37],
      [0.85, -0.57],
      [0.31, -0.92],
      [-0.5, -0.69],
    ],
  ][i]
  const rings = [
    [
      [0.83, 0, 0],
      [1, 0.26, 0],
      [0.77, 0.68, -0.06],
      [0.49, 0.94, -0.25],
    ],
    [
      [0.84, 0, 0],
      [1, 0.32, 0],
      [0.91, 0.73, -0.04],
      [0.735, 0.97, -0.048],
    ],
    [
      [0.87, 0, 0],
      [1, 0.22, 0],
      [0.65, 0.55, 0.275],
      [0.275, 0.914, 0.499],
    ],
  ][i]
  let last,
    all = []
  for (const [j, [size, h, offset]] of rings.entries()) {
    const ring = shape.map(([x, z], k) => {
      const jitter = [0.26, 0.115, 0.152][i]
      const y = j
        ? h + (r() - 0.5) * jitter - [x * 0.124 + z * 0.051, x * 0.084 + z * 0.122, -x * 0.126 + z * 0.085][i]
        : 0
      return V(x * size + offset + (r() - 0.5) * jitter, y, z * size + (r() - 0.5) * jitter)
    })
    all.push(ring)
  }
  const pts = all.flat(),
    bounds = new T.Box3().setFromPoints(pts),
    dims = bounds.getSize(new T.Vector3()),
    center = bounds.getCenter(new T.Vector3())
  for (const p of pts)
    p.set(
      ((p.x - center.x) * cfg.width) / dims.x,
      (p.y * cfg.height) / dims.y,
      ((p.z - center.z) * cfg.depth) / dims.z,
    )
  const n = shape.length
  for (const [j, ring] of all.entries()) {
    for (let k = 0; k < n; k++) {
      const a = ring[k],
        b = ring[(k + 1) % n]
      if (!last) {
        triangle(V(0, 0, 0), b, a, 0x444653)
        continue
      }
      const d = last[k],
        c = last[(k + 1) % n],
        m = j === 1 ? 0.52 : j === 2 ? 0.82 : 1
      face(d, c, b, m)
      face(d, b, a, m)
    }
    last = ring
  }
  const peak = last.reduce((a, b) => a.add(b), V(0, 0, 0)).divideScalar(n)
  peak.y = cfg.height
  for (let k = 0; k < n; k++) face(last[k], last[(k + 1) % n], peak, 1.05)
  const geometry = new T.BufferGeometry()
  geometry.setAttribute('position', new T.Float32BufferAttribute(verts, 3))
  geometry.setAttribute('color', new T.Float32BufferAttribute(colors, 3))
  geometry.computeVertexNormals()
  const mesh = new T.Mesh(geometry, new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.92 }))
  mesh.name = ['Bruchstein', 'Bruchstein-Flach', 'Bruchstein-Keil'][i]
  mesh.castShadow = mesh.receiveShadow = true
  return mesh
}
