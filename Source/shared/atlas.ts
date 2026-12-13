// One bit per horizontal block. Tile coordinates use floor division, also west of zero.
export const TILE = 32,
  WINDOW = 16,
  EXPLORE = 24
export type Marker = { name: string; x: number; z: number }
export type Tile = [number, number, string]
export type MapPacket = { tiles?: Tile[]; markers?: Marker[] }
