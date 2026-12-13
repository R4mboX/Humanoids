export let volume = 0
import { Soundtrack } from './music.js'
import { clamp } from '../shared/world.js'
let ctx: AudioContext,
  master: GainNode,
  effects: GainNode,
  ambient: GainNode,
  filter: BiquadFilterNode,
  wind: GainNode,
  rain: GainNode,
  river: GainNode
let waterPan: StereoPannerNode
let music: Soundtrack | undefined
let levels = { music: 0.65, effects: 1, ambient: 1 }
const samples = new Map<string, AudioBuffer>()
let lastPlopp = -1
export function effect(key: 'plopp' | 'tss') {
  const clip = samples.get(key)
  if (!ctx || !volume || !clip) return
  const src = ctx.createBufferSource(),
    g = ctx.createGain()
  src.buffer = clip
  if (key === 'plopp') {
    src.playbackRate.value = 0.965 + Math.random() * 0.07
    g.gain.value = ctx.currentTime - lastPlopp < 0.06 ? 0.57 : 1
    lastPlopp = ctx.currentTime
  }
  src.connect(g).connect(effects)
  src.start()
}
export function mixVolumes({ music: m, effects: e, ambient: a }: typeof levels) {
  levels = { music: m, effects: e, ambient: a }
  if (!ctx) return
  music?.volume(m)
  effects.gain.setTargetAtTime(e, ctx.currentTime, 0.015)
  ambient.gain.setTargetAtTime(a, ctx.currentTime, 0.015)
}
function noise(hz: number, pan: number) {
  const src = ctx.createBufferSource(),
    a = ctx.createBuffer(1, ctx.sampleRate * 3, ctx.sampleRate)
  const data = a.getChannelData(0)
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1
  const f = ctx.createBiquadFilter(),
    gain = ctx.createGain(),
    p = ctx.createStereoPanner()
  if (hz === 960) waterPan = p
  f.type = 'bandpass'
  f.frequency.value = hz
  p.pan.value = pan
  gain.gain.value = 0
  src.buffer = a
  src.loop = true
  src.connect(f).connect(p).connect(gain).connect(ambient)
  src.start()
  return gain
}
export function audio(v: number) {
  volume = clamp(v)
  if (!ctx && volume) {
    ctx = new AudioContext()
    master = ctx.createGain()
    master.connect(ctx.destination)
    filter = ctx.createBiquadFilter()
    filter.frequency.value = 14500
    filter.connect(master)
    effects = ctx.createGain()
    effects.gain.value = levels.effects
    effects.connect(filter)
    ambient = ctx.createGain()
    ambient.gain.value = levels.ambient
    ambient.connect(filter)
    wind = noise(300, -0.12)
    rain = ctx.createGain()
    rain.gain.value = 0
    rain.connect(ambient)
    river = noise(960, 0.52)
    wind.gain.value = 0.12
    music = new Soundtrack(ctx, filter)
    music.volume(levels.music)
    for (const name of ['talregen', 'tss', 'plopp']) {
      fetch('/' + name + '.wav')
        .then((r) => r.arrayBuffer())
        .then((raw) => ctx.decodeAudioData(raw))
        .then((buffer) => {
          if (name !== 'talregen') {
            samples.set(name, buffer)
            return
          }
          const fade = Math.floor(buffer.sampleRate * 0.35)
          for (let ch = 0; ch < buffer.numberOfChannels; ch++) {
            const a = buffer.getChannelData(ch)
            for (let i = 0; i < fade; i++) {
              const t = ((i / fade) * Math.PI) / 2
              a[a.length - fade + i] = a[a.length - fade + i] * Math.cos(t) + a[i] * Math.sin(t)
            }
          }
          const src = ctx.createBufferSource()
          src.buffer = buffer
          src.loop = true
          src.loopStart = fade / buffer.sampleRate
          src.connect(rain)
          src.start()
        })
        .catch(() => console.warn('Ton konnte nicht geladen werden', name))
    }
  }
  if (ctx) {
    void ctx.resume()
    master.gain.setTargetAtTime(volume, ctx.currentTime, 0.05)
  }
}
export function tone(
  hz: number,
  level = 0.12,
  len = 0.16,
  type: OscillatorType = 'triangle',
  delay = 0,
  pan = 0,
  channel: 'effects' | 'ambient' = 'effects',
) {
  if (!ctx || !volume) return
  const osc = ctx.createOscillator(),
    gain = ctx.createGain(),
    p = ctx.createStereoPanner(),
    t = ctx.currentTime + delay
  osc.type = type
  p.pan.value = clamp(pan, -1, 1)
  osc.frequency.value = hz
  gain.gain.setValueAtTime(0.0001, t)
  gain.gain.exponentialRampToValueAtTime(level, t + Math.min(len / 5, 0.16))
  gain.gain.exponentialRampToValueAtTime(0.0001, t + len)
  osc.connect(gain).connect(p).connect(channel === 'ambient' ? ambient : effects)
  osc.start(t)
  osc.stop(t + len)
}
export function ambience(
  night: boolean,
  amount = 0,
  water = 0,
  inside = false,
  dive = false,
  cave = false,
  pan = 0,
  mood?: { hour: number; dusk: number; storm: boolean; season: number; strength: number },
) {
  if (mood) music?.mood(night, mood.dusk, mood.hour, amount, mood.storm, mood.season === 3, cave)
  if (!ctx) return
  const t = ctx.currentTime
  filter.frequency.setTargetAtTime(dive ? 450 : inside ? 3200 : 14500, t, 0.34)
  wind.gain.setTargetAtTime(inside ? 0.025 : (night ? 0.05 : 0.12) + (mood?.strength || 0) * 0.62, t, 0.65)
  waterPan.pan.setTargetAtTime(pan, t, 0.33)
  river.gain.setTargetAtTime(water * 0.093, t, 0.6)
  rain.gain.setTargetAtTime(amount * (inside ? 0.29 : 0.88) * (0.91 + 0.14 * (mood?.strength || 0)), t, 0.7)
  filter.Q.setTargetAtTime(cave ? 6 : 0.3, t, 0.4)
}

export function contact(sound: 'stone' | 'earth') {
  if (!ctx || !volume) return
  const [cutoff, pitch, length] = {
    stone: [2600, 425, 0.085],
    earth: [460, 82, 0.12],
  }[sound]
  const source = ctx.createBufferSource(),
    buffer = ctx.createBuffer(1, Math.ceil(length * ctx.sampleRate), ctx.sampleRate)
  const data = buffer.getChannelData(0)
  for (let i = 0; i < data.length; i++) {
    const u = i / data.length
    data[i] = (Math.random() * 2 - 1) * (1 - u) ** 3
  }
  const f = ctx.createBiquadFilter(),
    gain = ctx.createGain()
  source.buffer = buffer
  f.type = 'lowpass'
  f.frequency.value = cutoff
  gain.gain.value = 0.73
  source.connect(f).connect(gain).connect(effects)
  source.start()
  tone(pitch, 0.09, length, 'triangle')
  if (sound === 'stone') tone(862, 0.036, 0.13, 'sine', 0.018)
}
