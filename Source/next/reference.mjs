import { mkdir, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { freshWorld, sandbox } from './local.mjs'
import { column, index, key } from '../dist/shared/world.js'
import { automatic, region } from '../dist/shared/climate.js'

export const reference = join(sandbox, 'reference')
const time = Date.parse('2026-07-14T10:00:00Z')
const weather = { ...automatic, mode: 1, epoch: time, speed: 0 }
const { env } = await freshWorld()
// Server modules open SQLite on import. Always select the disposable world first.
Object.assign(process.env, env)
const { Game } = await import('../dist/server/game.js')
const { accounts } = await import('../dist/server/data.js')
const game = new Game()
try {
  const world = { ...game.world, id: 'reference', created: time, anchor: time - 14400000, seasonShift: 0 }
  function view(name, x, z, yaw, pitch, y = column(world, x, z).y + 1) {
    const p = { x: x + 0.5, y, z: z + 0.5, yaw, pitch, ground: true, vy: 0 }
    return { name, p, weather: region(world, p.x, p.z, weather, time) }
  }
  const shots = [
    view('Einstieg', 35, 46, -0.3, -0.16),
    view('Flussufer', 48, 8, -0.65, -0.29),
    view('Fernblick', 80, 100, 0.6, -0.28),
    view('Wald', -22, 100, -0.3, -0.15),
    view('Höhle', 37, 44, 0, -0.1, 24),
  ]
  const chunks = {}
  for (const { p } of shots) {
    const [cx, cz] = key(p.x, p.z).split(',').map(Number)
    for (let x = -6; x <= 6; x++)
      for (let z = -6; z <= 6; z++) {
        if (Math.hypot(x, z) > 6.65) continue
        const k = [cx + x, cz + z].join(',')
        if (chunks[k]) continue
        game.chunks.get((cx + x) * 16, 0, (cz + z) * 16)
        chunks[k] = { ...game.chunks.packet(k, game.chunks.cache.get(k)), trees: game.grove.load(k) }
      }
    const a = game.chunks.cache.get(key(p.x, p.z)).a
    if (a[index(p.x, p.y, p.z)] || a[index(p.x, p.y + 1, p.z)]) throw Error('Kamera im Boden')
  }
  await mkdir(reference, { recursive: true })
  const data = JSON.stringify({ world, time, weather, shots, chunks })
  await writeFile(join(reference, 'route.json'), data)
  console.log(reference, Object.keys(chunks).length, 'Chunks')
} finally {
  game.chunks.close()
  game.db.close()
  accounts.close()
}
