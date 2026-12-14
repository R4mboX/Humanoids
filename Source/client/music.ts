// Each score has a key, tempo, chord progression and melody in scale degrees.
// Realise only the next measure, with slow envelopes and space between phrases.
type Score = [string, number, number, string, string]
import book from "../godot/audio/scores.json" with { type: "json" }
export const scores = book as unknown as Record<string, Score[]>
export class Soundtrack {
  private channel: GainNode
  private due = 0
  private previous = ''
  private nextBar = 0
  private bar = 0
  private score?: Score
  private bus?: GainNode
  private delay?: DelayNode
  private current = ''
  private scene = 'menu'
  constructor(
    private ctx: AudioContext,
    output: AudioNode,
  ) {
    this.channel = ctx.createGain()
    this.channel.connect(output)
    this.volume(0.65)
    setInterval(() => this.schedule(), 250)
  }
  volume(v: number) {
    this.channel.gain.setTargetAtTime(v, this.ctx.currentTime, 0.12)
  }
  mood(
    night: boolean,
    dusk: number,
    hour: number,
    rain: number,
    storm: boolean,
    winter: boolean,
    cave: boolean,
  ) {
    this.scene = cave
      ? 'cave'
      : storm
        ? 'storm'
        : rain > 0.16
          ? 'rain'
          : winter
            ? 'winter'
            : dusk > 0.45
              ? hour < 12
                ? 'dawn'
                : 'dusk'
              : night
                ? 'night'
                : 'day'
  }
  private start(t: number) {
    const c = this.ctx
    this.current = this.scene
    const choices = scores[this.scene].filter((s) => s[0] !== this.previous)
    this.score = choices[Math.floor(Math.random() * choices.length)]
    this.previous = this.score[0]
    this.nextBar = t + 0.1
    this.bar = 0
    const bus = (this.bus = c.createGain())
    bus.gain.setValueAtTime(0.0001, t)
    bus.gain.linearRampToValueAtTime(1, t + 5)
    bus.connect(this.channel)
    const delay = (this.delay = c.createDelay(2))
    delay.delayTime.value = this.scene === 'cave' ? 0.84 : 0.432
    const feedback = c.createGain()
    feedback.gain.value = this.scene === 'cave' ? 0.53 : 0.23
    bus.connect(delay).connect(feedback)
    feedback.connect(delay)
    feedback.connect(this.channel)
  }
  private schedule() {
    const c = this.ctx,
      t = c.currentTime
    if (c.state !== 'running' || t < this.due) return
    if (!this.score) this.start(t)
    const [, key, bpm, chords, notes] = this.score!,
      beat = 60 / bpm
    const bus = this.bus!,
      delay = this.delay!
    if ((this.current === 'menu' && this.scene !== 'menu') || (this.bar >= 48 && t >= this.nextBar)) {
      bus.gain.cancelScheduledValues(t)
      bus.gain.setTargetAtTime(0.0001, t, 1.15)
      setTimeout(() => {
        bus.disconnect()
        delay.disconnect()
      }, 9000)
      this.score = undefined
      this.due = t + (this.current === 'menu' && this.scene !== 'menu' ? 6 : 310 + Math.random() * 590)
      return
    }
    if (t + 0.42 < this.nextBar) return
    const when = Math.max(t + 0.025, this.nextBar),
      i = this.bar++,
      part = Math.floor(i / 8)
    this.nextBar = when + 4 * beat
    const dark = ['storm', 'cave', 'night', 'dusk', 'rain'].includes(this.current)
    const scale = dark ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]
    const chord = +chords[i % 8]
    const note = (degree: number, at: number, duration: number, level: number, pad = false) => {
      const hz = 440 * 2 ** ((key + scale[(degree + 70) % 7] + 12 * Math.floor(degree / 7) - 69) / 12)
      const start = when + at * beat
      const bell = this.current === 'winter'
      const pan = c.createStereoPanner()
      pan.pan.value = 0.42 * Math.sin(i + degree)
      pan.connect(bus)
      const harmonics = pad ? [1, 1.004, 2] : bell ? [1, 2.01, 3.98, 5.43] : [1, 2.002, 3.006]
      harmonics.forEach((f, j) => {
        const osc = c.createOscillator(),
          gain = c.createGain()
        osc.frequency.value = hz * f
        gain.gain.setValueAtTime(0.00001, start)
        gain.gain.linearRampToValueAtTime(
          level * (pad ? [1, 0.54, 0.16] : [1, 0.26, 0.092, 0.057])[j],
          start + (pad ? duration * 0.36 : 0.013),
        )
        gain.gain.exponentialRampToValueAtTime(0.00001, start + duration * (pad ? 1 : 1 - 0.13 * j))
        osc.connect(gain).connect(pan)
        osc.start(start)
        osc.stop(start + duration + 0.01)
      })
    }
    note(chord - 7, 0, beat * 7, 0.037, true)
    note(chord + 4, 0.22, beat * 6, 0.018, true)
    if (part !== 0 || this.current === 'dawn') note(chord + 2, 0.5, beat * 5, 0.017, true)
    if (this.current === 'dawn' || this.current === 'rain' || (part === 3 && !dark))
      for (let k = 0; k < 6; k++) note(chord + [0, 2, 4, 7, 4, 2][k], k * 0.5, 2.8, 0.019)
    if ((part === 4 && i % 2) || i === 47) return
    for (let n = 0; n < 4; n++) {
      const digit = notes[((i % 4) * 4 + n + (i % 8 >= 4 ? 8 : 0)) % notes.length]
      if (digit === ' ' || (part === 0 && n % 2)) continue
      note(
        +digit +
          [0, 0, 2, 4, -3, 0][part] +
          (i % 8 >= 4 ? 2 : 0) +
          (['cave', 'storm'].includes(this.current) ? 0 : 7),
        n + 0.04 * Math.sin(i + n) + 0.05,
        beat * (dark ? 5 : 3.3),
        0.043,
        this.current === 'storm',
      )
    }
  }
}
