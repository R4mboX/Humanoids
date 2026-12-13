import { craftList } from './craft-list.js'
import type { Queue } from '../shared/crafting.js'
import { items, type Bag, type Stack } from '../shared/items.js'
import { glyph } from './glyph.js'

export function cell(s: Stack | null, i: number, selected = false) {
  const name = s ? items[s.id].name : 'Leer'
  return (
    '<button data-i="' +
    i +
    '" class="cell' +
    (selected ? ' selected' : '') +
    '" title="' +
    name +
    '" aria-label="' +
    name +
    '">' +
    (i < 9 ? '<span class="num">' + (i + 1) + '</span>' : '') +
    (s ? glyph(s.id) + (s.n > 1 ? '<small>' + s.n + '</small>' : '') : '') +
    '</button>'
  )
}

const stackArt = (s: Stack | null) => (s ? glyph(s.id) + (s.n > 1 ? `<small>${s.n}</small>` : '') : '')
const slots = (stock: Bag) => stock.map((s, i) => cell(s, i)).join('')
const slotTarget = (e: Event) => (e.target as HTMLElement).closest<HTMLButtonElement>('[data-i]')

export class Inventory {
  private hand?: { from: number; stack: Stack }
  private skills = false
  private pending?: string
  private x = 0
  private y = 0
  private drag?: HTMLButtonElement

  constructor(
    private root: HTMLElement,
    private inv: Bag,
    private crafting: boolean,
    private send: (t: string, data: object) => void,
    private notify: (text: string) => void,
    private player: string,
    private now: () => number,
    private logging: () => { xp: number; level: number },
    private queue: () => Queue | undefined,
    public station?: string,
  ) {
    root.onmousemove = (e) => {
      this.x = e.clientX
      this.y = e.clientY
      this.follow()
    }
    root.onmousedown = (e) => {
      this.drag = e.button === 0 && !this.hand ? (slotTarget(e) ?? undefined) : undefined
    }
    root.onmouseup = (e) => {
      const src = this.drag,
        dst = slotTarget(e)
      this.drag = undefined
      if (src && dst && src !== dst && src.isConnected && e.button === 0) {
        this.choose(src, false, false)
        if (this.hand) this.choose(dst, false, false)
      }
    }
    root.oncontextmenu = (e) => {
      e.preventDefault()
      const target = slotTarget(e)
      if (target) this.choose(target, true, false)
    }
    root.onclick = (e) => {
      const el = (e.target as HTMLElement).closest('button')
      if (!el) return
      if (el.matches('[data-i]')) return this.choose(el, false, e.shiftKey)
      if (el.matches('[data-code],[data-take],[data-cancel]')) {
        if (this.pending) return
        const { code, take, cancel, item } = el.dataset
        this.pending = crypto.randomUUID()
        this.send('craft', {
          uid: this.pending,
          station: this.station,
          code: Number(code),
          take: take === undefined ? undefined : Number(take),
          cancel,
          item: Number(item),
        })
        return
      }
      if (el.dataset.view) this.switchTab(el.dataset.view === 'craft', el.dataset.view === 'skills')
    }
    this.render()
  }
  tick() {
    if (!this.crafting) return
    const job = this.queue()?.jobs[0]
    const bar = this.root.querySelector('progress')
    if (!job || !bar) return
    const left = Math.max(0, job.end - this.now())
    bar.value = Math.max(0, job.ms - left)
    const label = this.root.querySelector('[data-remaining]')!
    const text =
      items[job.out].name + ' · ' + (left ? Math.ceil(left / 1000) + ' s' : 'Wartet auf freien Platz')
    if (label.textContent !== text) label.textContent = text
  }
  cancelDrag() {
    this.drag = undefined
  }
  switchTab(crafting = !this.crafting, skills = false) {
    this.skills = skills
    this.crafting = crafting
    this.render()
  }
  update(inv: Bag, uid?: string) {
    if (uid === this.pending) this.pending = undefined
    if (this.hand) {
      const current = inv[this.hand.from]
      if (!current || current.id !== this.hand.stack.id || current.n < this.hand.stack.n)
        this.hand = undefined
    }
    this.inv = inv
    this.render()
  }
  private move(i: number, j: number, count: number) {
    this.pending = crypto.randomUUID()
    this.send('move', { uid: this.pending, i, j, count })
  }
  private choose(button: HTMLButtonElement, right: boolean, quick: boolean) {
    if (this.pending) return
    const i = Number(button.dataset.i)
    const target = this.inv[i]
    if (!this.hand) {
      if (!target) return
      if (quick) {
        const j = this.inv.findIndex((a, k) => !a && i < 9 !== k < 9)
        if (j >= 0) this.move(i, j, target.n)
        else this.notify('Kein freier Platz zum Verschieben.')
        return
      }
      this.hand = { from: i, stack: { ...target, n: right ? Math.ceil(target.n / 2) : target.n } }
    } else {
      const { from, stack } = this.hand
      let count = right ? 1 : stack.n
      if (from !== i) {
        if (target?.id === stack.id && items[stack.id].stack > 1) {
          count = Math.min(count, items[stack.id].stack - target.n)
          if (!count) return
        } else if (target && count !== this.inv[from]?.n) {
          this.notify('Wähle einen freien Platz oder den ursprünglichen Stapel.')
          return
        }
        this.move(from, i, count)
      }
      stack.n -= count
      if (!stack.n) this.hand = undefined
    }
    this.render()
  }
  private follow() {
    const cursor = this.root.querySelector<HTMLElement>('.carried')
    if (cursor) cursor.style.transform = `translate(${this.x + 10}px,${this.y + 10}px)`
  }
  private render() {
    const stock = this.inv.slice()
    const cursor = this.hand?.stack
    if (this.hand) {
      const { from, stack } = this.hand
      const source = stock[from]!
      stock[from] = source.n === stack.n ? null : { ...source, n: source.n - stack.n }
    }
    const detail = cursor
      ? `${cursor.n} × ${items[cursor.id].name} · Linksklick legt den Stapel ab · Rechtsklick legt ein Stück ab`
      : 'Linksklick nimmt einen Stapel · Rechtsklick halbiert · Umschalt-Klick verschiebt schnell'
    const tabs = `<nav class="bag-tabs" aria-label="Rucksack">
      <button data-view="inventory" aria-pressed="${!this.crafting && !this.skills}">Inventar</button>
      <button data-view="craft" aria-pressed="${this.crafting}">Crafting</button>
      <button data-view="skills" aria-pressed="${this.skills}">Fertigkeiten</button>
      </nav>`
    const free = this.inv.filter((s) => !s).length
    const storage = `<div class="supplies">
      <section class="storage"><div class="spread"><h3>Inventar</h3><span class="small">${free} von ${stock.length} frei</span></div>
        <div class="slots">${slots(stock)}</div>
      </section>
      </div>
      <div class="small" id="info">${detail}</div>
      ${cursor ? `<div class="carried" aria-hidden="true">${stackArt(cursor)}</div>` : ''}`
    const { xp, level } = this.logging()
    if (this.skills) {
      this.root.innerHTML =
        tabs +
        `<section class="craft">
        <div class="spread"><h3>Holzfällen</h3><b>Level ${level}</b></div>
        <progress value="${xp}" max="20"></progress>
        <span>${xp}/20 EP ${level ? '· Vorläufiges Maximum' : ''}</span></section>`
      return
    }
    if (this.crafting) {
      const q = this.queue()
      if (q) this.root.innerHTML = tabs + craftList(q, this.inv, this.player, this.now(), level)
      this.tick()
      return
    }
    this.root.innerHTML = tabs + `<div class="bag-content">${storage}</div>`
    this.follow()
    const info = this.root.querySelector<HTMLElement>('#info')!
    this.root.querySelectorAll<HTMLButtonElement>('[data-i]').forEach((button) => {
      const stack = stock[Number(button.dataset.i)]
      if (!stack || cursor) return
      const d = items[stack.id]
      button.onmouseenter = () => {
        info.textContent = d.name + (d.stack > 1 ? ` · ${stack.n}/${d.stack}` : '') + ' · ' + d.info
      }
      button.onmouseleave = () => {
        info.textContent = detail
      }
    })
  }
}
