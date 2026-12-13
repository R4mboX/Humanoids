import { free, move, still, tick, type Body, type Input } from './move.js'
import type { Read } from './world.js'

// Each packet closes the interval during which the *previous* keys were down.
// Both ends split long intervals identically, including after a slow render.
type Slice = { input: Input; seconds: number }
const limit = 0.2
// Absorb an ordered 450 ms burst plus sampling and tick phase. Reserve
// another frame interval on the client for the return acknowledgement.
const backlog = 0.6
const forecastMs = (backlog + 2 * tick) * 1000
function advance(p: Body, get: Read, { input, seconds }: Slice) {
  let landing = 0
  while (seconds > 0.000001) {
    const dt = Math.min(tick, seconds)
    landing = Math.max(landing, move(p, input, get, dt))
    seconds -= dt
  }
  return landing
}

// The server owns position, collision and time. Jitter can bunch up several
// packets, but the client cannot buy extra movement by sending more of them.
export class MovementClock {
  private due: (Slice & { seq: number })[] = []
  private last = 0
  private credit = 0
  private queued = 0
  private interrupted = false
  confirmed = 0
  discarded = 0
  record(input: Input, ms: number, seq = 0) {
    const seconds = Math.min(limit, ms / 1000)
    this.queued += seconds
    this.due.push({ input, seconds, seq })
    // Explicitly retire stale input after a long interruption. Never replay
    // seconds of walking when a suspended tab or blocked socket wakes up.
    if (this.interrupted || this.queued > backlog + 1e-6 || this.due.length > 64) {
      this.due.length = 0
      this.queued = 0
      this.discarded = this.confirmed = seq
      this.interrupted = true
    }
  }
  reset(seq = 0) {
    this.due = []
    this.queued = this.credit = this.last = 0
    this.confirmed = seq
    this.discarded = 0
    this.interrupted = false
  }
  step(p: Body, get: Read, now: number) {
    const { yaw, pitch } = p
    const elapsed = this.last ? Math.max(0, now - this.last) / 1000 : tick * 2
    this.credit = Math.min(backlog + tick, this.credit + elapsed)
    this.last = now
    let speed = 0
    // Consume whole samples. The client can then replay the unconfirmed tail
    // exactly, even when the server tick arrives a few milliseconds early.
    while (this.due.length) {
      const slice = this.due[0]
      if (slice.seconds > this.credit + 1e-6) break
      this.due.shift()
      this.queued -= slice.seconds
      this.credit -= slice.seconds
      speed = Math.max(speed, advance(p, get, slice))
      this.confirmed = slice.seq
    }
    // Spend idle time on gravity. Discarded inputs cannot leave a stock
    // of movement time behind when a blocked connection wakes up.
    if (this.interrupted || this.credit > backlog) {
      const seconds = Math.max(0, this.credit - tick * 2)
      speed = Math.max(speed, advance(p, get, { input: { ...still, yaw, pitch }, seconds }))
      this.credit -= seconds
    }
    this.interrupted = false
    p.yaw = yaw
    p.pitch = pitch
    return speed
  }
}

export class Prediction {
  private pending: (Slice & { seq: number; end: number })[] = []
  private confirmed = -1
  private horizon = Infinity
  private keys = still
  private last = 0
  private position: Body
  private offset = { x: 0, z: 0 }
  private discarded = 0
  constructor(
    p: Body,
    private get: Read,
  ) {
    this.position = { ...p }
  }
  sample(seq: number, input: Input, time: number) {
    const ms = this.last ? Math.min(limit * 1000, Math.max(0, time - this.last)) : 0
    if (ms) {
      const entry = { seq, end: time, input: this.keys, seconds: ms / 1000 }
      this.pending.push(entry)
      if (this.pending.length > 100) this.pending.shift()
      if (time <= this.horizon) advance(this.position, this.get, entry)
    }
    this.last = time
    this.keys = input
    if (!input.x && !input.z) this.offset.x = this.offset.z = 0
    return ms
  }
  acknowledge(p: Body, seq: number, discarded = 0) {
    // Bound speculative travel only when acknowledgements stop advancing.
    // A stable high RTT still allows normal movement.
    if (seq > this.confirmed && this.last) {
      this.confirmed = seq
      this.horizon = this.last + forecastMs
    }
    const previous = this.position
    while (this.pending.length && this.pending[0].seq <= seq) this.pending.shift()
    this.position = { ...p }
    for (const s of this.pending) if (s.end <= this.horizon) advance(this.position, this.get, s)
    const correction = Math.hypot(
      previous.x - this.position.x,
      previous.y - this.position.y,
      previous.z - this.position.z,
    )
    const x = this.offset.x + previous.x - this.position.x
    const z = this.offset.z + previous.z - this.position.z
    if (
      discarded !== this.discarded ||
      correction > 0.32 ||
      Math.hypot(x, z) > 0.32 ||
      (!this.keys.x && !this.keys.z) ||
      !this.position.ground ||
      Math.abs(previous.y - this.position.y) > 0.001
    ) {
      this.offset.x = this.offset.z = 0
    } else {
      this.offset.x = x
      this.offset.z = z
    }
    this.discarded = discarded
    return correction
  }
  // Rendering only. Keep aiming, collision, and replay on the real body.
  camera(p: Body, dt: number) {
    const o = this.offset
    if (Math.abs(o.x) + Math.abs(o.z) < 0.0001) return p
    const view = { ...p, x: p.x + o.x, z: p.z + o.z }
    if (!p.ground || !free(view, this.get) || !free({ ...p, x: p.x + o.x / 2, z: p.z + o.z / 2 }, this.get)) {
      o.x = o.z = 0
      return p
    }
    const decay = Math.exp(-dt / 0.035)
    o.x *= decay
    o.z *= decay
    return view
  }
  draw(p: Body, time: number) {
    const next = { ...this.position }
    if (this.last)
      advance(next, this.get, {
        input: this.keys,
        seconds: Math.max(0, Math.min(limit, (Math.min(time, this.horizon) - this.last) / 1000)),
      })
    Object.assign(p, next, { yaw: p.yaw, pitch: p.pitch })
    p.landed = next.landed
    p.shore = next.shore
  }
}
