import { calendar, clamp, column, mix, noise, type World } from './world.js'
export const modes = [
  'Automatisch',
  'Klar',
  'Leicht bewölkt',
  'Bedeckt',
  'Nieselregen',
  'Regen',
  'Gewitter',
  'Schneefall',
  'Nebel',
  'Sturm',
  'Schneesturm',
]
export type Control = {
  at: number
  epoch: number
  speed: number
  mode: number
  offset: number
  history?: { from: number; until: number; mode: number }[]
  since: number
}
export const automatic: Control = { at: 0, epoch: 0, speed: 1, mode: 0, offset: 0, since: 0 }
export function weatherTime(c: Control, now: number) {
  return c.epoch + (now - c.at) * c.speed
}
type Clock = ReturnType<typeof calendar>
function field(w: World, x: number, z: number, ms: number, s: Clock, mode: number) {
  const seasonal = (v: number[]) => mix(v[s.prev], v[s.season], s.blend)
  const t = (ms - w.anchor) / 1000
  const a = w.seed % 12
  const u = x - 0.124 * t - 165 * Math.sin(t / 3400 + a),
    v = z - 0.047 * t - 296 * Math.sin(t / 3800 + a)
  const wave = (r: number, k: number) => noise(u, v, r, w.seed + k)
  const high = wave(2100, 1802),
    low = wave(1020, 1803)
  const front = 0.45 * high + 0.55 * low + 0.54 * wave(542, 1804) + 0.14 * wave(189, 1805)
  const shower = wave(163, 1806),
    cell = wave(228, 1810)
  const cloud = clamp(0.5 + 0.91 * front + seasonal([0.08, -0.13, 0.205, 0.135]))
  const humidity = clamp(0.6 + 0.42 * front + 0.09 * shower)
  const precip = front + shower * 0.14 + seasonal([0.005, -0.13, 0.057, 0.12])
  const rain = clamp((precip - 0.237) * 2.34)
  const charge = clamp((cell + seasonal([-0.06, 0.58, -0.04, -0.49]) - 0.4) * 4) * clamp((rain - 0.17) * 5)
  const base = seasonal([9, 21, 8, -6]) + high * 4 - 4 * low + wave(483, 1820) * 5
  const wind = clamp(
    0.195 +
      0.15 * high +
      0.2 * low +
      0.24 * rain +
      0.34 * charge +
      seasonal([0.05, -0.015, 0.15, 0.06]) +
      0.47 * wave(201, 1821),
  )
  const angle =
    Math.atan2(0.047 + 0.078 * Math.cos(t / 3800 + a), 0.124 + 0.048 * Math.cos(t / 3400 + a)) +
    0.74 * low +
    0.33 * wave(715, 1818)
  const fog = clamp((wave(386, 1819) + seasonal([0.19, -0.2, 0.34, 0.06]) - 0.45) * 3) * (1 - rain)
  const pressure = 1015 - 14 * high - 13 * low
  if (!mode)
    return [
      pressure,
      base,
      humidity,
      Math.cos(angle) * wind,
      Math.sin(angle) * wind,
      cloud,
      rain,
      charge,
      fog,
    ]
  const speed = [0, 0.14, 0.21, 0.23, 0.22, 0.42, 0.81, 0.22, 0.08, 0.91, 0.97][mode]
  return [
    pressure,
    mode === 7 || mode === 10 ? -6 : Math.max(9, base),
    mode >= 4 ? 0.94 : 0.42,
    Math.cos(angle) * speed,
    Math.sin(angle) * speed,
    [0, 0, 0.37, 0.9, 0.68, 0.85, 1, 0.91, 0.63, 0.94, 1][mode],
    [0, 0, 0, 0, 0.12, 0.65, 1, 0.53, 0, 0.49, 1][mode],
    +(mode === 6),
    +(mode === 8),
  ]
}
function local(w: World, x: number, z: number, s: Clock, f: number[], mode: number) {
  const place = column(w, x, z)
  const [pressure, base, humidity, dx, dz, cloud, amount, charge, mist, wet = 0, cover = 0] = f
  const raw = base + (s.sun - 0.15) * 3 + (place.temp - 0.14) * 10 - (place.y - w.sea - 10) * 0.29
  const temp = !mode ? raw : mode === 7 || mode === 10 ? Math.min(-1, raw) : Math.max(1, raw)
  const snow = mode ? mode === 7 || mode === 10 : temp < 0.7
  const strength = Math.hypot(dx, dz)
  const storm = !snow && charge > 0.32 && amount > 0.13
  const valley = clamp((w.sea + 20 - place.y) / 15)
  const fog = mode
    ? mist
    : mist *
      clamp(
        0.26 +
          0.58 * valley +
          place.moist * 0.26 +
          (place.water > place.y ? 0.25 : 0) +
          0.34 * (1 - Math.abs(s.sun)),
      )
  const id = storm
    ? 6
    : strength > 0.78 && (!snow || s.season !== 1 || mode)
      ? snow && amount > 0.19
        ? 10
        : 9
      : amount > 0.04
        ? snow
          ? 7
          : amount < 0.3
            ? 4
            : 5
        : fog > 0.43
          ? 8
          : cloud > 0.623
            ? 3
            : cloud > 0.31
              ? 2
              : 1
  return {
    name: id === 1 && s.day > 0.5 ? 'Sonnig' : modes[id],
    id,
    temp,
    snow,
    storm,
    strength,
    dx,
    dz,
    cloud,
    amount,
    fog,
    pressure,
    humidity,
    wet,
    cover,
    trend: 'gleichbleibend',
  }
}
function cell(w: World, x: number, z: number, c: Control, now: number, s: Clock) {
  const time = weatherTime(c, now)
  const a = field(w, x, z, time, s, c.mode)
  // Reconstruct recent surface conditions from weather time, including on first visit.
  let wet = 0,
    cover = 0
  const h = column(w, x, z)
  for (let i = 11; i >= 0; i--) {
    const past = time - i * 150000
    const active =
      past >= c.since ? c.mode : (c.history?.find((h) => h.from <= past && past < h.until)?.mode ?? 0)
    const f = i ? field(w, x, z, past, s, active) : a
    const cold = active
      ? active === 7 || active === 10
      : f[1] + (s.sun - 0.15) * 3 + (h.temp - 0.14) * 10 - (h.y - w.sea - 10) * 0.29 < 0.7
    const dt = i === 0 && c.since ? clamp((time - c.since) / 150000) : 1
    wet = clamp(wet * (1 - 0.28 * dt) + (cold ? 0 : f[6] * 0.83 * dt))
    cover = clamp(cover + (cold ? f[6] * 0.23 : -0.16) * dt)
  }
  return [...a, wet, cover].map((v) => Math.round(v * 1000) / 1000)
}
export function region(w: World, x: number, z: number, c: Control, now: number) {
  const left = Math.round(x / 64) * 64 - 64,
    top = Math.round(z / 64) * 64 - 64
  const frames = [now, now + 6000].map((t) => {
    const s = calendar(w.anchor, t, c.offset, w.seasonShift)
    return Array.from({ length: 9 }, (_, i) =>
      cell(w, left + (i % 3) * 64, top + Math.floor(i / 3) * 64, c, t, s),
    )
  })
  const s = calendar(w.anchor, now, c.offset, w.seasonShift)
  const horizon = Array.from({ length: 8 }, (_, i) => {
    const a = (i * Math.PI) / 4
    const f = field(w, x + Math.cos(a) * 415, z + Math.sin(a) * 415, weatherTime(c, now), s, c.mode)
    return Math.round((f[6] + f[7]) * 100) / 100
  })
  return { left, top, frames, now, horizon, c }
}
export type Region = ReturnType<typeof region>
export function sample(w: World, x: number, z: number, now: number, r: Region) {
  const a = clamp((x - r.left) / 64, 0, 2),
    b = clamp((z - r.top) / 64, 0, 2)
  const i = Math.min(1, Math.floor(a)),
    j = Math.min(1, Math.floor(b)),
    k = j * 3 + i
  const [v, u] = r.frames.map((f) =>
    f[k].map((n, l) => mix(mix(n, f[k + 1][l], a - i), mix(f[k + 3][l], f[k + 4][l], a - i), b - j)),
  )
  const s = calendar(w.anchor, now, r.c.offset, w.seasonShift)
  const data = local(
    w,
    x,
    z,
    s,
    v.map((n, l) => mix(n, u[l], clamp((now - r.now) / 6000))),
    r.c.mode,
  )
  data.trend = u[6] > v[6] ? 'zunehmend' : u[6] < v[6] ? 'abnehmend' : 'gleichbleibend'
  return data
}
export function report(w: World, x: number, z: number, c: Control, now: number) {
  return sample(w, x, z, now, region(w, x, z, c, now))
}
export function chart(w: World, x: number, z: number, c: Control, now: number) {
  const s = calendar(w.anchor, now, c.offset, w.seasonShift),
    t = weatherTime(c, now)
  const cells = Array.from({ length: 41 ** 2 }, (_, i) => {
    const X = x + ((i % 41) - 20) * 64,
      Z = z + (Math.floor(i / 41) - 20) * 64
    const v = local(w, X, Z, s, field(w, X, Z, t, s, c.mode), c.mode)
    return [
      v.id,
      Math.round(v.temp),
      Math.round(100 * v.dx),
      Math.round(100 * v.dz),
      Math.round(100 * v.amount),
    ]
  })
  return {
    x,
    z,
    cells,
    c,
    forecast: [0, 15, 30, 60, 120].map((min) => ({ ...report(w, x, z, c, now + 60000 * min), min })),
  }
}
