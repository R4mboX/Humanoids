import * as T from 'three'
import { clamp, hash, mix } from '../shared/world.js'

// Periodic noise, baked once. R stores density, G a broader layer and BA the
// gradients used to light the billows without marching through a volume.
export function cloudMap() {
  const size = 512,
    field = new Float32Array(size * size),
    data = new Uint8Array(size * size * 4)
  const ease = (t: number) => t * t * (3 - 2 * t)
  for (let octave = 0; octave < 7; octave++) {
    const n = 6 << octave,
      weight = 0.43 * Math.pow(0.6, octave)
    const grid = Float32Array.from({ length: n * n }, (_, i) => hash(i % n, Math.floor(i / n), 337 + octave))
    for (let y = 0; y < size; y++) {
      const v = (y * n) / size,
        b = Math.floor(v),
        t = ease(v - b),
        lo = b * n,
        hi = ((b + 1) % n) * n
      for (let x = 0; x < size; x++) {
        const u = (x * n) / size,
          a = Math.floor(u),
          r = (a + 1) % n,
          h = ease(u - a),
          j = y * size + x
        field[j] +=
          weight * (mix(mix(grid[lo + a], grid[lo + r], h), mix(grid[hi + a], grid[hi + r], h), t) - 0.5)
        if (octave === 1) data[j * 4 + 1] = 255 * clamp(0.5 + field[j])
      }
    }
  }
  const at = (x: number, y: number) => field[(x & 511) + (y & 511) * size]
  for (let y = 0; y < size; y++)
    for (let x = 0; x < size; x++) {
      const k = (y * size + x) * 4
      data[k] = 255 * clamp(0.5 + at(x, y))
      data[k + 2] = 255 * clamp(0.5 + 4 * (at(x + 3, y) - at(x - 3, y)))
      data[k + 3] = 255 * clamp(0.5 + 4 * (at(x, y + 3) - at(x, y - 3)))
    }
  const map = new T.DataTexture(data, size, size)
  map.wrapS = map.wrapT = T.RepeatWrapping
  map.generateMipmaps = true
  map.minFilter = T.LinearMipmapNearestFilter
  map.magFilter = T.LinearFilter
  map.needsUpdate = true
  return map
}
