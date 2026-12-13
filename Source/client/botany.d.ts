import type { Group, Vector2, Vector3 } from 'three'
export function tree(style: number, seed: number, detail: number): { group: Group }
export function juvenile(sapling: boolean): { group: Group }
export function deadwood(id: number): { group: Group }
export const uniforms: {
  time: { value: number }
  range: { value: number }
  light: { value: number }
  snow: { value: number }
  breeze: { value: Vector2 }
  season: { value: Vector3 }
  fog: { value: Vector3 }
}
