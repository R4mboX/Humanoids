import { writeFileSync } from 'node:fs'
// Humanoids, one pixel grid for the website and the Godot title.
const chars = [
  ['10001', '10001', '10001', '11111', '10001', '10001', '10001'],
  ['00000', '00000', '10001', '10001', '10001', '10001', '01111'],
  ['0000000', '0000000', '1110110', '1001001', '1001001', '1001001', '1001001'],
  ['00000', '00000', '01110', '00001', '01111', '10001', '01111'],
  ['00000', '00000', '11110', '10001', '10001', '10001', '10001'],
  ['00000', '00000', '01110', '10001', '10001', '10001', '01110'],
  ['1', '0', '1', '1', '1', '1', '1'],
  ['00001', '00001', '01111', '10001', '10001', '10001', '01111'],
  ['00000', '00000', '01111', '10000', '01110', '00001', '11110'],
]
let x = 2,
  body = ''
for (const [k, glyph] of chars.entries()) {
  let path = '',
    edges = ''
  for (const [y, row] of glyph.entries())
    for (let j = 0; j < row.length; j++)
      if (row[j] === '1') {
        path += 'M' + (x + j * 2) + ' ' + (y * 2 + 2) + 'h2v2h-2Z'
        if (glyph[y - 1]?.[j] !== '1') edges += 'M' + (x + j * 2) + ' ' + (y * 2 + 2) + 'h2v.36h-2Z'
      }
  body +=
    '<g><path d="' +
    path +
    '" stroke="#232034" stroke-width="2.1" transform="translate(0 1.15)"/><path d="' +
    path +
    '" stroke="#232034" stroke-width="2.1"/><path d="' +
    path +
    '" stroke="' +
    (k === 0 ? '#b96131' : '#a18ba0') +
    '" fill="' +
    (k === 0 ? '#b96131' : '#a18ba0') +
    '" stroke-width=".28" transform="translate(0 1.1)"/><path d="' +
    path +
    '" fill="' +
    (k === 0 ? '#ffd36a' : '#fff9e8') +
    '" stroke="' +
    (k === 0 ? '#ffd36a' : '#fff9e8') +
    '" stroke-width=".1"/><path d="' +
    edges +
    '" fill="white" opacity=".56"/></g>'
  x += glyph[0].length * 2 + 2
}
writeFileSync(
  'godot/ui/art/title.svg',
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + x + ' 19">' + body + '</svg>',
)
