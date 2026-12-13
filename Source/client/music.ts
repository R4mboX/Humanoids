// Each score has a key, tempo, chord progression and melody in scale degrees.
// Realise only the next measure, with slow envelopes and space between phrases.
type Score = [string, number, number, string, string]
export const scores: Record<string, Score[]> = {
  menu: [
    ['Lichttal', 50, 64, '05231430', '024765420 2541 0'],
    ['Fensterlicht', 48, 57, '30245010', '7540 23542 010  '],
  ],
  dawn: [
    ['Tau', 53, 71, '31042560', '0257 642 345247 '],
    ['Amsel', 52, 69, '05130420', '4367 7542135421 '],
    ['Aprilmorgen', 55, 76, '40312540', '140 325 642 207 '],
  ],
  day: [
    ['Wiesenduft', 48, 74, '05143040', '024 5124 672 40 '],
    ['Fernsicht', 55, 67, '30401520', '4 235427 654324 '],
    ['Wolkensee', 50, 78, '02534010', '042 753 2145240 '],
    ['Stromauf', 53, 70, '12305430', '2134 267574 20  '],
    ['Schmetterlinge', 51, 82, '50430140', '4257 864352 102 '],
    ['Hangwind', 46, 61, '30405210', '7 6402 312452 0 '],
  ],
  dusk: [
    ['Glut', 50, 60, '05326040', '720 642 3452370 '],
    ['Weit weg', 48, 66, '32503460', '4 370 563 4210  '],
    ['Nachbild', 45, 57, '60135240', '2 314 5647  520 '],
  ],
  night: [
    ['Blauer Rand', 45, 52, '06142030', '0  4 21   56 2  '],
    ['Halbschlaf', 46, 55, '30651024', ' 4 625  3  1 0  '],
    ['Spuren', 41, 60, '01360320', '01  4  6 2 53   '],
    ['Im Spiegel', 43, 56, '05310260', '  7  614  2 30  '],
    ['Mondpfad', 47, 50, '02416030', ' 235  4 0  1  7 '],
  ],
  rain: [
    ['Am Fenster', 48, 67, '03512060', '042 315  61 203 '],
    ['Tropfen', 52, 72, '31425060', '7531 642 523 10 '],
    ['Unter Blättern', 45, 63, '04263010', '0 42 13 54  710 '],
  ],
  storm: [
    ['Gewitterwand', 38, 49, '00150361', '0    31  6   1  '],
    ['Vor dem Donner', 40, 55, '06420310', ' 1  46   02   5 '],
  ],
  winter: [
    ['Raureif', 55, 63, '05142030', '7  2 57 42 6 40 '],
    ['Eiskristalle', 53, 69, '30140520', '42 71  374  130 '],
    ['Erster Schnee', 50, 56, '02435010', '02 4 76 1 52 0  '],
  ],
  cave: [
    ['Unter der Erde', 36, 49, '06140231', '0   1    4  6   '],
    ['Tiefer See', 39, 54, '00362016', '  2    41  6  0 '],
    ['Echo', 37, 51, '01306041', '6  2  0    1  4 '],
  ],
}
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
