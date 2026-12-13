import * as T from 'three'
const cube = new T.BoxGeometry()
const colors = new Map<string | number, T.MeshBasicMaterial>()
function part(
  group: T.Group,
  c: string | number,
  x: number,
  y: number,
  z: number,
  w: number,
  h: number,
  d: number,
) {
  if (!colors.has(c)) colors.set(c, new T.MeshBasicMaterial({ color: c }))
  const b = new T.Mesh(cube, colors.get(c))
  b.position.set(x, y, z)
  b.scale.set(w, h, d)
  group.add(b)
  return b
}
export function model(m: any) {
  const group = new T.Group(),
    feet: T.Mesh[] = []
  const c = new T.Color().setHSL((parseInt(m.id.substring(0, 3), 16) % 360) / 360, 0.47, 0.49).getHex()
  const skin = 0xefad72
  part(group, c, 0, 0.91, 0, 0.55, 0.69, 0.36)
  part(group, skin, 0, 1.51, 0, 0.54, 0.51, 0.5)
  part(group, 0x70383a, 0, 1.76, 0.04, 0.62, 0.22, 0.59)
  part(group, 0xffbd63, 0, 1.23, -0.025, 0.63, 0.14, 0.49)
  for (const a of [-1, 1]) {
    part(group, 0x26263b, 0.122 * a, 1.51, -0.283, 0.078, 0.073, 0.035)
    feet.push(part(group, 0x2b2c45, 0.146 * a, 0.31, 0, 0.235, 0.62, 0.29))
    feet.push(part(group, c, 0.37 * a, 0.96, 0, 0.168, 0.52, 0.21))
    part(group, skin, 0.37 * a, 0.61, -0.04, 0.17, 0.2, 0.2)
  }
  return { group }
}
