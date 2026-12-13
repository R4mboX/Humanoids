import * as T from 'three'
import { hash } from '../shared/world.js'

// Red stores when a branch reaches this texel, green its depth. Reuse this
// map on the original mesh, including sloping roofs and inset surfaces.
export function fractureMap() {
  const size = 128
  const pixels = new Uint8Array(size * size * 4)
  let seed = 1
  const rand = () => hash(seed++, 11, 29)
  function branch(x: number, y: number, angle: number, length: number, start: number, main: boolean) {
    let turn = angle
    for (let i = 0; i < length; i++) {
      if (i % 5 === 0) turn = angle + (rand() - 0.5) * 1.6
      x += Math.cos(turn)
      y += Math.sin(turn)
      const phase = start + (i / length) * (1 - start)
      if (main && i > 8 && i % 13 === 0)
        branch(x, y, turn + (rand() > 0.5 ? 1 : -1) * (0.58 + rand() * 0.84), 13 + rand() * 19, phase, false)
      const width = (main ? 1.95 : 1.04) * (1 - 0.59 * phase)
      for (let j = Math.floor(y) - 2; j <= y + 2; j++)
        for (let k = Math.floor(x) - 2; k <= x + 2; k++) {
          if (j < 0 || j >= size || k < 0 || k >= size) continue
          const dist = Math.hypot(j - y, k - x)
          if (dist > width + 0.9) continue
          const idx = 4 * (k + j * size)
          const depth = dist < width ? 255 : 78
          if (depth <= pixels[idx + 1]) continue
          pixels[idx] = Math.round(phase * 242)
          pixels[idx + 1] = depth
        }
    }
  }
  for (let i = 0; i < 9; i++)
    branch(63, 66, i * 0.698 + rand() * 0.34, 61 + rand() * 43, (i % 3) * 0.075, true)
  const texture = new T.DataTexture(pixels, size, size)
  texture.needsUpdate = true
  return texture
}
