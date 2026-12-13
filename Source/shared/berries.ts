export const regrowMs = 3600000
export const seedChance = { tree: 0.25, shrub: 0.25 }
export const crops = [
  { kind: 4, fruit: 92, seed: 94, name: 'Brombeere', yield: 5, food: 2 },
  { kind: 5, fruit: 93, seed: 95, name: 'Walderdbeere', yield: 2, food: 4 },
]
export const crop = (kind: number) => crops[kind - 4]
