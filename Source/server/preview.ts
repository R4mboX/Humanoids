import { parentPort, workerData } from 'node:worker_threads'
import { column, spawn, type Config } from '../shared/world.js'

// This worker only receives generator parameters, never a database connection.
const { cfg, exact, x, z }: { cfg: Config; exact: boolean; x: number; z: number } = workerData
try {
  const point = spawn(cfg, x, z, exact)
  const pixels: number[] = []
  if (!exact) {
    for (let dz = -80; dz < 80; dz++)
      for (let dx = -80; dx < 80; dx++) {
        const t = column(cfg, dx * 2, dz * 2)
        pixels.push(t.biome, t.y)
      }
  }
  parentPort!.postMessage({ point, pixels })
} catch (error) {
  parentPort!.postMessage({ error: error instanceof Error ? error.message : 'Vorschau nicht möglich.' })
}
