import { automatic, weatherTime, modes, type Control } from '../shared/climate.js'
import { set, setting } from './data.js'
export class Atmosphere {
  state: Control = JSON.parse(setting('climate', JSON.stringify(automatic)))
  change(v: { cmd: string; offset: number; mode: number; speed: number }) {
    const now = Date.now(),
      epoch = weatherTime(this.state, now)
    const next = { ...this.state }
    if (v.cmd === 'offset') {
      if (!Number.isInteger(v.offset) || Math.abs(v.offset) > 1439) throw Error('Zeitversatz ungültig')
      next.offset = v.offset
    } else {
      if (![0, 1, 5, 20, 60].includes(v.speed) || !Number.isInteger(v.mode) || !modes[v.mode])
        throw Error('Wettermodus ungültig')
      if (this.state.mode !== v.mode) {
        const { since, history = [], mode } = this.state
        next.history = [{ from: since, until: epoch, mode }, ...history]
          .filter((h) => h.until > epoch - 1800000 && h.from < h.until)
          .slice(0, 16)
        next.since = epoch
      }
      Object.assign(next, { at: now, epoch, speed: v.speed, mode: v.mode })
    }
    set('climate', JSON.stringify(next))
    this.state = next
  }
}
