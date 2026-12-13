import { crops } from './berries.js'
// IDs are part of the save format. Never recycle them.
export const B = {
  Air: 0,
  Rock: 1,
  Soil: 2,
  Grass: 3,
  Sand: 4,
  Water: 5,
  Gravel: 6,
  Clay: 7,
  Snow: 17,
  Base: 18,
} as const
export const id = (block: number) => block & 127
export const eatMs = 1000
export type Def = {
  food?: number
  name: string
  color: string
  time: number
  stack: number
  worldBlock: boolean
  place: boolean
  info: string
  drop?: number
}
export const items: Record<number, Def> = {}
function block(n: number, name: string, color: string, time = 0.55, more: Partial<Def> = {}) {
  items[n] = {
    name,
    color: '#' + color,
    time,
    stack: 48,
    worldBlock: true,
    place: true,
    info: 'In der Landschaft',
    ...more,
  }
}
block(0, 'Luft', 'afffff', 0, { place: false })
block(1, 'Fels', '949598', 2.4, { info: 'Festes Gestein' })
block(2, 'Erde', '986342', 0.65)
block(3, 'Grass-Block', '93bc54', 0.65, { drop: 2 })
block(4, 'Sand', 'f4d594', 0.6, { info: 'Am Meeresstrand' })
block(5, 'Wasser', '2eacbe', 0, { place: false })
block(6, 'Kies', 'b5a896', 0.73)
block(7, 'Lehm', 'cc805a', 0.82, { info: 'In feuchten Flussauen' })
block(17, 'Firn', 'ebf7ff', 0.68)
block(18, 'Grundgestein', '454656', 0, { place: false })
for (const [id, name, color, time] of [
  [80, 'Holz', 'bc8450', 0.95],
  [81, 'Baumstamm', '866046', 2.45],
  [82, 'Buchecker', 'cf7134', 0],
] as const)
  block(id, name, color, time, {
    place: false,
    worldBlock: false,
    info:
      id === 82
        ? 'Auf Grass-Blöcken einpflanzen'
        : id === 80
          ? 'Aus Totholz oder Baumstämmen'
          : 'Werkbank · ergibt 4 Holz',
  })
export const wet = (n: number) => n === B.Water
export const solid = (n: number) => !!n && !wet(n)
export const breakTime = (n: number) => items[n]?.time ?? 0
export type Stack = { id: number; n: number }
export type Bag = (Stack | null)[]
export const inventorySize = 5 * 9
export const bag = (count = inventorySize): Bag => Array(count).fill(null)
export function give(bag: Bag, i: number, n = 1) {
  const d = items[i]
  if (!d || (!d.place && d.worldBlock) || n <= 0) return false
  if (bag.reduce((sum, s) => sum + (!s ? d.stack : s.id === i ? d.stack - s.n : 0), 0) < n) return false
  for (const s of bag)
    if (s?.id === i && s.n < d.stack) {
      const m = Math.min(n, d.stack - s.n)
      s.n += m
      n -= m
      if (!n) return true
    }
  while (n > 0) {
    const qty = Math.min(n, d.stack)
    bag[bag.indexOf(null)] = { id: i, n: qty }
    n -= qty
  }
  return true
}

export const benchId = 85,
  shovel = 86,
  sword = 87
function equipment(id: number, name: string) {
  block(id, name, 'bc8450', id === benchId ? 1.5 : 0, {
    place: false,
    worldBlock: false,
    stack: 1,
    info:
      id >= 88
        ? 'Holzrüstung'
        : id === benchId
          ? 'R dreht die Vorschau · Rechtsklick platziert oder öffnet'
          : 'Holzwerkzeug',
  })
}
equipment(83, 'Axt (Holz)')
equipment(84, 'Spitzhacke (Holz)')
equipment(benchId, 'Werkbank')
equipment(shovel, 'Schaufel (Holz)')
equipment(sword, 'Schwert (Holz)')

equipment(88, 'Helm (Holz)')
equipment(89, 'Rüstung (Holz)')
equipment(90, 'Beinschienen (Holz)')
equipment(91, 'Stiefel (Holz)')
for (const c of crops) {
  block(c.fruit, c.name, c.kind === 4 ? '744585' : 'db3a3f', 0, {
    worldBlock: false,
    place: false,
    food: c.food,
    info: 'Links halten oder rechts einzeln essen · +' + c.food + ' Nahrung',
  })
  block(c.seed, c.name + 'nsamen', 'd8a565', 0, {
    worldBlock: false,
    place: false,
    info: 'Auf Gras pflanzen',
  })
}
export const rubble = 96
block(rubble, 'Bruchstein', '93939e', 0, {
  worldBlock: false,
  place: false,
  info: 'Einzelner aufgelesener Stein',
})
