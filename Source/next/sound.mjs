// Rebuild the small shared sample bank using Node. The raw stereo recording
// stays in the archive client. The loop joins equal-power over 350 ms.
import { readFile, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'

const rate = 22050
const out = fileURLToPath(new URL('../godot/audio/', import.meta.url))
const tau = Math.PI * 2
let seed = 913
const noise = () => ((seed = Math.imul(seed, 1664525) + 1013904223 >>> 0) / 2147483648) - 1
const sine = (hz, t) => Math.sin(tau * hz * t)
const envelope = (t, rise, decay) => t < 0 ? 0 : Math.min(1, t / rise) * Math.exp(-t / decay)
const filter = hz => {
  let prev = 0
  const factor = 1 - Math.exp(-tau * hz / rate)
  return value => prev += (value - prev) * factor
}

async function make(name, length, sample, tail = 0) {
  const count = Math.round(length * rate)
  const pcm = new Float32Array(count)
  let peak = 0
  for (let i = 0; i < count; ++i) {
    const t = i / rate
    let x = sample(t, i)
    // Fixed early reflections are part of the audio on every target.
    if (tail) for (const delay of [731, 1137, 1737, 2927, 5333]) {
      if (i >= delay) x += pcm[i - delay] * tail
    }
    pcm[i] = x * Math.min(1, i / 56, (count - i - 1) / 476)
    peak = Math.max(peak, Math.abs(pcm[i]))
  }
  const wav = Buffer.alloc(44 + count * 2)
  wav.write('RIFF', 0)
  wav.writeUInt32LE(wav.length - 8, 4)
  wav.write('WAVEfmt ', 8)
  wav.writeUInt32LE(16, 16)
  wav.writeUInt16LE(1, 20)
  wav.writeUInt16LE(1, 22)
  wav.writeUInt32LE(rate, 24)
  wav.writeUInt32LE(2 * rate, 28)
  wav.writeUInt16LE(2, 32)
  wav.writeUInt16LE(16, 34)
  wav.write('data', 36)
  wav.writeUInt32LE(count * 2, 40)
  for (let i = 0; i < count; i++) wav.writeInt16LE(Math.round(27200 * pcm[i] / Math.max(peak, 0.1)), 44 + 2 * i)
  await writeFile(out + name + '.wav', wav)
}

const rain = await readFile(new URL('../client/talregen.wav', import.meta.url))
const frames = (rain.length - 44) / 4
const fade = 16800
const read = i => (rain.readInt16LE(44 + i * 4) + rain.readInt16LE(46 + i * 4)) / 65536
const rainFilter = filter(8300)
await make('rain', (frames - fade) / 48000, (_, i) => {
  const j = fade + Math.floor(i * 48000 / rate)
  const k = j - frames + fade
  if (k < 0) return rainFilter(read(j))
  const a = k / fade * tau / 4
  return rainFilter(read(j) * Math.cos(a) + read(k) * Math.sin(a))
})

for (const [name, hz, span] of [['wind', 285, 6], ['brook', 980, 4], ['rustle', 2400, 3.5]]) {
  const low = filter(hz), sub = filter(hz * 0.41)
  await make(name, span, t => {
    const raw = low(noise())
    return (raw - sub(raw)) * (0.73 + 0.14 * sine(0.55, t) + 0.085 * sine(1.7, t))
  })
}
for (const [name, hz, pitch, span] of [
  ['stone', 2600, 425, 0.21], ['earth', 460, 82, 0.23], ['sand', 1740, 67, 0.32],
  ['snow', 4160, 107, 0.31], ['wood', 840, 172, 0.27], ['grass', 2980, 68, 0.25],
  ['splash', 980, 220, 0.61], ['bite', 3390, 188, 0.38], ['swish', 1550, 50, 0.29],
]) {
  const low = filter(hz)
  await make(name, span, t => {
    const detail = name === 'swish' ? 0.09 : 0.004
    const env = envelope(t, detail, span * 0.19)
    let signal = (low(noise()) + 0.18 * sine(pitch, t)) * env
    if (name === 'stone') signal += 0.09 * sine(862, t) * envelope(t - 0.018, 0.004, 0.043)
    if (name === 'bite' || name === 'grass') signal += noise() * 0.38 * envelope(t - 0.091, 0.01, 0.03)
    if (name === 'splash') signal += 0.3 * sine(238 + t * 420, t) * envelope(t - 0.13, 0.018, 0.105)
    return signal
  }, 0.041)
}
await make('blackbird', 1.65, t => {
  let v = 0
  for (const [start, hz, glide] of [[0, 1980, -1840], [0.26, 1550, 1450], [0.49, 2370, -1680], [0.63, 2030, -750]]) {
    const u = t - start
    v += sine(hz + glide * u + 16 * sine(8, u), u) * envelope(u, 0.06, 0.062)
  }
  return v
}, 0.1)
await make('owl', 3.9, t => {
  const call = u => sine(385 + 12 * sine(1, u), u) * envelope(u, 0.26, 0.26)
  return call(t) + call(t - 1.07) * 0.58
}, 0.163)
await make('echo', 4.65, t => {
  let v = 0
  for (const [ratio, delay] of [[1, 0], [0.83, 0.38], [1.507, 0.64]]) {
    v += sine(202 * ratio, t) * envelope(t - delay, 0.41, 0.56)
  }
  return v
}, 0.158)
// Original frequency ratios. Pitch, rhythm, register, panning and the
// long attack of each pad are controlled by the score at playback.
for (const [name, base, ratios] of [
  ['pad', 130.8128, [1, 1.004, 2]], ['felt', 440, [1, 2.002, 3.006]], ['bell', 440, [1, 2.01, 3.98, 5.43]],
]) {
  const pad = name === 'pad'
  const weights = pad ? [1, 0.54, 0.16] : [1, 0.26, 0.092, 0.057]
  await make(name, pad ? 8 : 4.7, t => {
    let v = 0
    for (let j = 0; j < ratios.length; ++j) {
      const e = pad ? Math.min(1, t * 5) : envelope(t, 0.013, 0.55 * (1 - 0.13 * j))
      v += e * weights[j] * sine(base * ratios[j], t)
    }
    return v
  }, pad ? 0.04 : 0.093)
}

// A small cavity collapses as the float dips, followed by short, scattered droplets.
seed = 7188
const mist = filter(7100), body = filter(1000)
const spray = Array.from({length: 115}, () => {
  const size = (noise() + 1) / 2
  return {at: 0.014 + 0.43 * ((noise() + 1) / 2) ** 2, hz: 670 + 3300 * size ** 2, size}
})
await make('bobber', 0.61, t => {
  const raw = mist(noise())
  let water = (raw - body(raw)) * (envelope(t, 0.006, 0.048) + 0.42 * envelope(t - 0.03, 0.026, 0.092))
  water += 0.56 * sine(380 + t * 2900, t) * envelope(t, 0.003, 0.027)
  for (const drop of spray) {
    const dt = t - drop.at
    if (dt < 0 || dt > 0.085) continue
    water += 0.31 * (1 - 0.6 * drop.size) * (1 - drop.at * 1.65) *
      sine(drop.hz * (1 + dt * 6), dt) * envelope(dt, 0.001, 0.013 - drop.size * 0.007)
  }
  return water
}, 0.036)
