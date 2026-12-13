import * as T from 'three'
import { random } from './botany.js'
export function flash(id, offset = 0) {
  const r = random([160, 932, 318][id] + offset * 103)
  const W = 1280,
    H = W / 2,
    units = W / 2.5
  function canvas(width = W, height = H) {
    let c = document.createElement('canvas')
    c.width = width
    c.height = height
    return c.getContext('2d')
  }
  const g = canvas()
  g.fillStyle = 'black'
  g.fillRect(0, 0, W, H)
  g.lineCap = 'round'
  g.lineJoin = 'round'
  const paths = []
  function span(a, b, out, chaos) {
    const dx = b[0] - a[0],
      dy = b[1] - a[1],
      l = Math.hypot(dx, dy)
    if (l < 0.0033) {
      out.push(b)
      return
    }
    let along = 0.41 + 0.18 * r(),
      f = (r() - 0.5) * chaos
    const p = [a[0] + dx * along - dy * f, a[1] + dy * along + dx * f]
    span(a, p, out, chaos * 0.952)
    span(p, b, out, chaos * 0.952)
  }
  function arc(points, w, gain, forks, depth = 0) {
    const line = [points[0]]
    for (let i = 1; i < points.length; i++) span(points[i - 1], points[i], line, depth ? 0.55 : 0.37)
    paths.push({ line, w, gain, depth })
    const length = line.reduce(
      (s, p, i) => (i ? s + Math.hypot(p[0] - line[i - 1][0], p[1] - line[i - 1][1]) : 0),
      0,
    )
    for (let i = 0; i < forks; i++) {
      let t = 0.042 + ((i + r() * 0.94) / forks) * 0.86,
        n = Math.floor(t * line.length)
      const start = line[n],
        end = line[Math.min(line.length - 1, n + Math.max(4, Math.floor(line.length * 0.08)))]
      const drift = Math.atan2(end[1] - start[1], end[0] - start[0])
      let a = drift + (i % 2 ? 1 : -1) * (0.46 + r() * 0.98)
      let len = Math.min(0.31, length * (0.049 + r() ** 2 * 0.31)) * (1 - 0.35 * t)
      if (len < 0.013) continue
      let x = start[0],
        y = start[1],
        path = [start]
      for (let j = 0; j < 4; j++) {
        a += (r() - 0.5) * 0.9
        x += Math.cos(a) * len * 0.25
        y += Math.sin(a) * len * 0.25
        if (id !== 1) y -= len * 0.065
        if (id === 2 && x * start[0] < 0) break
        path.push([x, y])
      }
      if (path.length > 1)
        arc(
          path,
          w * (0.26 + 0.26 * r()),
          gain * (0.55 + r() * 0.41),
          depth === 0 ? Math.floor(len * 29) : 0,
          depth + 1,
        )
    }
  }
  if (id === 0) {
    arc(
      [
        [-0.12, 0.808],
        [-0.086, 0.648],
        [-0.119, 0.533],
        [-0.04, 0.413],
        [-0.06, 0.361],
        [0.035, 0.312],
        [0.004, 0.244],
        [0.069, 0.148],
        [0.081, 0.04],
        [0.073, -0.03],
        [0.061, -0.125],
        [0.072, -0.23],
      ],
      3.82,
      1,
      16,
    )
    arc(
      [
        [-0.119, 0.533],
        [-0.243, 0.466],
        [-0.298, 0.363],
        [-0.467, 0.276],
      ],
      1.62,
      0.8,
      8,
      1,
    )
    arc(
      [
        [-0.04, 0.413],
        [0.077, 0.416],
        [0.144, 0.337],
        [0.248, 0.313],
        [0.319, 0.219],
      ],
      1.75,
      0.91,
      9,
      1,
    )
  } else if (id === 1) {
    arc(
      [
        [-0.03, 0.728],
        [-0.063, 0.577],
        [-0.231, 0.479],
        [-0.375, 0.467],
        [-0.494, 0.327],
        [-0.695, 0.307],
        [-0.878, 0.222],
      ],
      3.04,
      1,
      19,
    )
    arc(
      [
        [-0.063, 0.577],
        [0.052, 0.473],
        [0.137, 0.522],
        [0.234, 0.441],
        [0.38, 0.428],
        [0.541, 0.301],
        [0.701, 0.294],
        [0.804, 0.16],
      ],
      3.32,
      1,
      21,
    )
    arc(
      [
        [0.234, 0.441],
        [0.362, 0.582],
        [0.544, 0.575],
        [0.674, 0.642],
        [0.859, 0.6],
      ],
      1.94,
      0.97,
      14,
      1,
    )
    arc(
      [
        [-0.231, 0.479],
        [-0.213, 0.338],
        [-0.302, 0.237],
        [-0.392, 0.18],
      ],
      1.78,
      0.82,
      8,
      1,
    )
    arc(
      [
        [0.137, 0.522],
        [0.117, 0.337],
        [0.198, 0.25],
        [0.156, 0.128],
      ],
      1.97,
      0.94,
      9,
      1,
    )
  } else {
    arc(
      [
        [-0.39, 0.818],
        [-0.33, 0.638],
        [-0.254, 0.559],
        [-0.302, 0.489],
        [-0.191, 0.323],
        [-0.214, 0.238],
        [-0.136, 0.129],
        [-0.128, -0.032],
        [-0.145, -0.113],
        [-0.129, -0.23],
      ],
      3.49,
      1,
      14,
    )
    arc(
      [
        [0.39, 0.795],
        [0.345, 0.628],
        [0.38, 0.53],
        [0.273, 0.421],
        [0.31, 0.332],
        [0.202, 0.27],
        [0.155, 0.177],
        [0.174, -0.034],
        [0.186, -0.138],
        [0.174, -0.23],
      ],
      3.86,
      1,
      17,
    )
    arc(
      [
        [0.38, 0.53],
        [0.52, 0.411],
        [0.582, 0.253],
        [0.644, 0.2],
      ],
      1.85,
      0.86,
      6,
      1,
    )
    arc(
      [
        [-0.302, 0.489],
        [-0.465, 0.381],
        [-0.611, 0.335],
        [-0.69, 0.211],
      ],
      1.19,
      0.8,
      9,
      1,
    )
  }
  function trace(ctx, scale, color, weight, opacity) {
    ctx.lineJoin = 'round'
    ctx.lineCap = 'round'
    ctx.strokeStyle = color
    for (const { line, w, gain, depth } of paths) {
      let n = line.length - 1
      const parts = depth ? Math.min(7, n) : 1
      for (let k = 0; k < parts; k++) {
        const taper = depth ? 1 - (0.87 * k) / parts : 1
        ctx.lineWidth = Math.max(0.65, w * weight * taper * scale * 0.72)
        ctx.globalAlpha = Math.min(1, gain * opacity * (depth ? taper : 1))
        ctx.beginPath()
        for (let i = Math.floor((n * k) / parts); i <= Math.floor((n * (k + 1)) / parts); i++)
          ctx.lineTo((line[i][0] + 1.25) * units * scale, (1 - line[i][1]) * units * scale)
        ctx.stroke()
      }
    }
    ctx.globalAlpha = 1
  }
  g.globalCompositeOperation = 'lighter'
  for (let [color, s, blur, width, intensity] of [
    ['blue', 0.25, 8, 8.6, 0.68],
    ['blue', 0.25, 23, 17, 0.47],
    ['lime', 0.5, 2.4, 2.1, 0.84],
    ['lime', 0.5, 6.6, 3, 0.51],
  ]) {
    let tmp = canvas(W * s, H * s)
    trace(tmp, s, color, width, intensity)
    g.filter = 'blur(' + blur + 'px)'
    g.drawImage(tmp.canvas, 0, 0, W, H)
    g.filter = 'none'
  }
  trace(g, 1, 'red', 1, 1)
  const tex = new T.CanvasTexture(g.canvas)
  tex.minFilter = T.LinearMipmapLinearFilter
  tex.anisotropy = 2
  return tex
}
