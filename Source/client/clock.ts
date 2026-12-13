const steps = (n: number, f: (i: number) => string) => Array.from({ length: n }, (_, k) => f(k)).join('')
const rotate = (angle: number, shape: string) => '<g transform="rotate(' + angle + ')">' + shape + '</g>'
const star = (x: number, y: number, r: number, c: string) =>
  '<path fill="' +
  c +
  '" transform="translate(' +
  x +
  ' ' +
  y +
  ') scale(' +
  r +
  ')" d="M0 -1Q.1 -.13 .85 0Q.1 .13 0 1Q-.1 .13 -.85 0Q-.1 -.13 0 -1Z"/>'
const line = (x: number, y: number, X: number, Y: number, w: number, c: string) =>
  '<path stroke="' +
  c +
  '" stroke-width="' +
  w +
  '" stroke-linecap="round" d="M' +
  x +
  ' ' +
  y +
  ' L' +
  X +
  ' ' +
  Y +
  '"/>'
const circle = (r: number, fill: string, stroke = 'none', w = 1) =>
  '<circle r="' + r + '" fill="' + fill + '" stroke="' + stroke + '" stroke-width="' + w + '"/>'
const grad = (id: string, colors: string[]) =>
  '<linearGradient id="' +
  id +
  '" x1="0%" y1="0%" x2="22%" y2="100%">' +
  colors.map((c, i) => '<stop offset="' + i / (colors.length - 1) + '" stop-color="' + c + '"/>').join('') +
  '</linearGradient>'
const label = (x: number, y: number, size: number, color: string) =>
  '<text class="day" x="' + x + '" y="' + y + '" font-size="' + size + '" fill="' + color + '"></text>'
const hands = (hour: string, min: string, center: string) =>
  '<g class="hour">' + hour + '</g><g class="min">' + min + '</g>' + center
function sky(id: number) {
  const flurry = id === 10,
    wind = id === 9 || flurry,
    snow = flurry || id === 7
  if (id === 8)
    return steps(
      5,
      (i) =>
        `<ellipse cy="${i * 12 - 18}" cx="${Math.sin(i) * 28}" rx="67" ry="7" fill="#e1edff" opacity=".36"/>`,
    )
  const clouds = steps(
    id === 2 ? 2 : 6,
    (i) =>
      `<g transform="translate(${(i % 3) * 34 - 35} ${Math.floor(i / 3) * 17 - 32}) scale(${wind ? 1.7 : 1} ${wind ? 0.65 : 1})"><path d="M-25 8 Q-29 -2 -14 -3 C-11 -22 14 -17 14 -5 Q30 -4 24 8Z" fill="${id === 6 ? '#36204d' : wind ? '#737aa1' : '#c3c6e2'}" opacity=".92"/></g>`,
  )
  const n = [0, 0, 0, 0, 15, 37, 35, 26, 0, 29, 60][id]
  return (
    clouds +
    steps(n, (i) => {
      const x = ((i * 37) % 99) - 47,
        y = ((i * 13) % 67) - 22
      if (snow && !wind) return `<circle cx="${x}" cy="${y}" r="1.25" fill="#fff"/>`
      const length = id === 4 ? 3 : wind ? 11 : 7
      const drift = flurry ? length : length * (wind ? 0.2 : 0.1)
      return line(
        x,
        y,
        x - drift,
        y + (flurry ? 4 : length),
        snow ? 1.9 : id === 4 ? 0.65 : 1,
        snow ? '#fff' : '#c5deff',
      )
    })
  )
}
const weather =
  '<defs><clipPath id="dial-clip"><circle r="48"/></clipPath></defs><g clip-path="url(#dial-clip)">' +
  steps(9, (i) => `<g data-weather="${i + 2}" opacity="0">${sky(i + 2)}</g>`) +
  '</g>'
const dial =
  '<svg viewBox="-63 -63 126 145"><defs>' +
  grad('aurora', ['#131d42', '#333368', '#705887', '#e3927d']) +
  grad('light', ['#fff4bf', '#ffa856', '#ffdd98', '#ffe9b5']) +
  '</defs>' +
  circle(54, 'url(#aurora)', '#24273e', 2) +
  circle(52, 'none', 'url(#light)', 1.7) +
  circle(48.5, 'none', '#ffdaa982', 0.65) +
  '<path d="M-45 19Q-20 1 1 14T45 19A49 49 0 0 1-45 19" fill="#706199"/>' +
  '<path d="M-43 23Q-23 32 3 19T43 23A49 49 0 0 1-43 23" fill="#3e3a73"/>' +
  '<path d="M-36 32Q-16 20 4 28T36 32A49 49 0 0 1-36 32" fill="#232748"/>' +
  [
    [-18, -26, 2],
    [13, -16, 1.8],
    [29, 7, 2.8],
    [-14, 14, 2],
    [6, -31, 1.6],
    [-30, 8, 1.5],
    [21, 23, 1.5],
  ]
    .map(([x, y, r]) => star(x, y, r, '#ffe9c9'))
    .join('') +
  steps(
    20,
    (i) =>
      '<circle cx="' +
      Math.sin(i * 9.7) * 31 +
      '" cy="' +
      (Math.cos(i * 13.53) * 18 - 9) +
      '" r=".65" fill="#fff3d4"/>',
  ) +
  weather +
  steps(60, (i) =>
    rotate(
      i * 6,
      i % 5
        ? '<circle cy="-45" r=".63" fill="#fff0d6aa"/>'
        : i % 15
          ? line(0, -45, 0, -40, 1.9, '#ffebc5')
          : star(0, -43, 5.3, '#fff1ae'),
    ),
  ) +
  steps(4, (i) => rotate(90 * i, star(0, -54, 7.4, '#ffdb8d'))) +
  '<rect x="-40" y="48" width="80" height="28" rx="14" fill="#1c203d" stroke="#ffdd99" stroke-width="1.4"/>' +
  label(0, 67.6, 16, '#fff1cd') +
  star(-40, 62, 4.7, '#ffdd9c') +
  star(40, 62, 4.7, '#ffdd9c') +
  // Keep opaque, outlined hands above every weather transition and dial detail.
  hands(
    '<path d="M0 4L-3.2 -20L0 -28L3.2 -20Z" fill="#ffe59a" stroke="#241c40" stroke-width="1.6"/>',
    line(0, 5, 0, -36, 4.6, '#241c40') +
      star(0, -33, 5.6, '#241c40') +
      line(0, 5, 0, -36, 2.2, '#fffbea') +
      star(0, -33, 4, '#fff9cd'),
    circle(4, '#ffdc8c', '#241c40', 1.5) + circle(1.7, '#73496b'),
  ) +
  '</svg>'

export function starClock(root: HTMLElement) {
  root.innerHTML = dial
  const hour = root.querySelector('.hour')!,
    minute = root.querySelector('.min')!,
    label = root.querySelector('.day')!
  let last = -1,
    previous = -1
  return (time: number, day: number, id: number, motion: boolean) => {
    if (time !== last) {
      hour.setAttribute('transform', 'rotate(' + time * 30 + ')')
      minute.setAttribute('transform', 'rotate(' + time * 360 + ')')
      last = time
    }
    if (label.textContent !== 'Tag ' + day) {
      label.textContent = 'Tag ' + day
      label.setAttribute('font-size', String(Math.min(16, 101 / label.textContent.length)))
    }
    if (id !== previous) {
      for (const layer of root.querySelectorAll<SVGGElement>('[data-weather]')) {
        layer.style.transition = motion ? 'opacity 1.6s ease' : 'none'
        layer.style.opacity = Number(layer.dataset.weather) === id ? '1' : '0'
      }
      previous = id
    }
  }
}
