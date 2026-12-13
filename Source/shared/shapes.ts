import type { Pos } from './world.js'
export function touches(p: Pos, q: Pos) {
  return (
    Math.abs(p.x - q.x - 0.5) < 0.795 && Math.abs(p.z - q.z - 0.5) < 0.795 && p.y < q.y + 1 && p.y + 1.8 > q.y
  )
}
export function inReach(o: Pos, q: Pos, limit: number) {
  return (
    Math.hypot(
      Math.max(0, Math.abs(o.x - q.x - 0.5) - 0.5),
      Math.max(0, Math.abs(o.y - q.y - 0.5) - 0.5),
      Math.max(0, Math.abs(o.z - q.z - 0.5) - 0.5),
    ) <= limit
  )
}
