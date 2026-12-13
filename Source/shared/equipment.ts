import { type Bag } from './items.js'
export const protection = [1, 2, 2, 1]
export const armor = (gear: Bag) =>
  gear.reduce((sum, s, i) => sum + (s?.id === 88 + i ? protection[i] : 0), 0)
export function equip(inv: Bag, gear: Bag, slot: number, place: number, remove: boolean) {
  if (
    !Number.isInteger(slot) ||
    slot < 0 ||
    slot >= 4 ||
    !Number.isInteger(place) ||
    place < 0 ||
    place >= inv.length
  )
    return false
  if (remove) {
    if (!gear[slot] || inv[place]) return false
  } else if (inv[place]?.id !== 88 + slot || inv[place]?.n !== 1 || gear[slot]) return false
  const item = gear[slot]
  gear[slot] = inv[place]
  inv[place] = item
  return true
}
export function equipAll(inv: Bag, gear: Bag, remove: boolean) {
  let changed = false
  for (let i = 0; i < 4; i++) {
    const j = inv.findIndex((s) => (remove ? !s : s?.id === 88 + i))
    if (equip(inv, gear, i, j, remove)) changed = true
  }
  return changed
}
