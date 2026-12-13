import { B, items } from '../shared/items.js'

// Flat 16 × 16 material swatches mapped to the three visible faces of a block.
// Each item is drawn once and reused by every inventory view.
const cache = new Map<number, string>()
const paint = (color: string, d: string) => '<path fill="' + color + '" d="' + d + '"/>'
const square = (c: string) => paint(c, 'M0 0H16V16H0Z')
function cube(top: string, side: string, front = side, depth = 1) {
  const face = (matrix: string, svg: string) => '<g transform="matrix(' + matrix + ')">' + svg + '</g>'
  const y = 10 + (1 - depth) * 18
  const h = depth * 1.25
  return (
    face('1.125 .5 0 ' + h + ' 2 ' + y, front) +
    face('1.125 -.5 0 ' + h + ' 20 ' + (y + 8), side + square('#150f3740')) +
    face('1.125 .5 -1.125 .5 20 ' + (y - 8), top + square('#fff7cb24'))
  )
}
const soil =
  square('#945132') +
  paint('#6e392b', 'M1 4h4v3H1zM9 0h3v3H9zM8 9h6v3h-2v2H8zM0 12h3v3H0z') +
  paint('#c8814c', 'M0 0h4v2H0zM5 8h3v3H5zM13 4h3v3h-3zM4 13h3v2H4z') +
  paint('#efbd7c', 'M6 3h2v2H6zM1 9h2v2H1zM10 7h3v1.5h-3zM14 13h2v2h-2z')
const greens =
  square('#85b843') +
  paint('#55903d', 'M2 3h4v2H2zM9 6h4v4H9zM5 11h2v4H5zM12 1h3v2h-3z') +
  paint('#ccde5b', 'M7 2h3v2H7zM1 9h4v2H1zM11 12h4v2h-4z')
const stone =
  square('#898896') +
  paint('#646578', 'M0 5h6v3H0zM6 2h3v3H6zM11 9h5v4h-5zM4 14h7v2H4z') +
  paint('#b6bdc2', 'M0 1h5v2H0zM7 7h5v2H7zM3 10h5v2H3zM12 0h4v5h-2V2h-2z')
const gravel =
  square('#837668') +
  paint('#cdbdac', 'M1 1h4v3H1zM8 0h4v4H8zM11 6h4v4h-4zM5 9h3v4H5zM0 12h3v3H0z') +
  paint('#564f5a', 'M1 6h3v3H1zM6 4h3v3H6zM10 12h4v3h-4zM13 1h3v3h-3z') +
  paint('#eee1c5', 'M5 0h2v2H5zM13 5h2v2h-2zM1 10h2v2H1zM8 13h2v2H8z')
const sand =
  square('#efc36a') +
  paint('#ffeaac', 'M1 3h5v2H1zM8 7h7v2H8zM3 12h4v2H3zM11 1h2v2h-2z') +
  paint('#cd903f', 'M2 8h2v1H2zM12 12h2v2h-2zM7 1h1v2H7z')
const clay =
  square('#bd5d48') +
  paint('#ed9976', 'M0 2h6v2h10v2H4V4H0zM0 10h10V8h6v3h-5v2H0z') +
  paint('#994638', 'M0 6h5v2H0zM7 14h9v2H7z')
function material(n: number) {
  const color = items[n].color
  switch (n) {
    case 92:
    case 93:
    case 94:
    case 95: {
      const berry = n % 2 === 0
      const leaf = paint('#8eca58', 'M20 13L9 10 5 4 17 6 20 9 23 3 35 4 28 11Z')
      const fruit = berry
        ? Array.from(
            { length: 11 },
            (_, i) =>
              `<circle cx="${i === 10 ? 20 : 11 + (i % 3) * 9 + (i >= 9 ? 5 : 0)}" cy="${13 + Math.floor(i / 3) * 6}" r="5.6" fill="${['#66428d', '#432957', '#8a61b2'][i % 3]}" stroke="#291739"/>`,
          ).join('')
        : paint('#ec3847', 'M5 15Q7 6 20 9Q36 5 35 18L24 35Q20 39 15 34Z') +
          paint('#ffe188', 'M11 16h3v3h-3zM22 15h3v3h-3zM16 22h3v3h-3zM25 21h3v3h-3zM20 28h3v3h-3z')
      return n <= 93
        ? fruit + leaf
        : `<g transform="translate(16 0) scale(.57)">${fruit + leaf}</g>` +
            paint(
              '#e9bb78',
              'M4 23Q12 11 15 15Q17 25 6 28ZM13 33Q17 22 24 24Q24 35 15 36ZM26 30Q30 19 36 22Q36 32 28 35Z',
            )
    }
    case 80:
      return '<g transform="rotate(-32 20 20)"><rect x="4" y="12" width="32" height="8" rx="3" fill="#ecb977"/><rect x="4" y="20" width="32" height="8" rx="3" fill="#ae6a36"/><path stroke="#854526" d="M7 17h17m-12 7h20"/></g>'
    case 81:
      return '<rect x="8" y="10" width="24" height="21" rx="5" fill="#998676"/><ellipse cx="20" cy="10" rx="12" ry="6" fill="#f3c894"/><ellipse cx="20" cy="10" rx="6" ry="3" fill="none" stroke="#a16943"/>'
    case 82:
      return '<path d="M20 3Q35 20 30 30L21 36 10 29Q6 21 20 3" fill="#b36230"/><path fill="#f9bf77" d="M20 4L15 25 21 35Z"/><path fill="#683420" d="M10 28L21 32 31 27 23 37 15 36Z"/>'
    case B.Soil:
      return cube(soil, soil)
    case B.Grass:
      return cube(
        greens,
        soil + paint('#74a935', 'M0 0h16v5h-4v3H9V5H5v2H2V5H0z') + paint('#b6d84a', 'M0 0h16v2H0z'),
      )
    case B.Sand:
      return cube(sand, sand)
    case B.Gravel:
      return cube(gravel, gravel)
    case B.Rock:
      return cube(stone, stone)
    case B.Clay:
      return cube(clay, clay)
    case B.Water:
      return cube(square('#76cfe6') + paint('#c4faf6', 'M0 4h9v1H0zM6 10h10v1H6z'), square('#4ea4cf'))
    case B.Snow:
      return cube(square('#fff'), square('#bcd5ef'))
    case B.Base:
      return cube(square('#484453') + paint('#69687c', 'M1 1h7v4H1zM9 10h6v4H9z'), square('#373644'))
    default:
      return cube(square(color), square(color))
  }
}
export function glyph(n: number) {
  if (n === 96 || (n >= 83 && n <= 91))
    return `<img class="item" src="/item-${n}.webp" alt="" draggable="false">`
  let svg = cache.get(n)
  if (!svg) {
    svg =
      '<svg class="item" viewBox="0 0 40 40" style="stroke:none" aria-hidden="true">' + material(n) + '</svg>'
    cache.set(n, svg)
  }
  return svg
}
