import { gearCells, showPortrait } from './portrait.js'
import { craftList, resultName } from './craft-list.js'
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
const slotTarget = (e: Event) => (e.target as HTMLElement).closest<HTMLButtonElement>('[data-i],[data-gear]')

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
    private equipment: () => { gear: Bag; armor: number },
    private keyName: (name: string) => string,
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
      const item = this.inv[Number(this.drag?.dataset.i)]
      if (item && item.id >= 88 && item.id <= 91)
        root.querySelector('[data-gear="' + (item.id - 88) + '"]')?.classList.add('target')
    }
    root.onmouseup = (e) => {
      const src = this.drag,
        dst = slotTarget(e)
      this.cancelDrag()
      if (src && dst && src !== dst && src.isConnected && e.button === 0) {
        if (src.dataset.gear !== undefined || dst.dataset.gear !== undefined) {
          if (src.dataset.gear !== undefined && dst.dataset.gear !== undefined) return
          const remove = src.dataset.gear !== undefined
          return this.equip(
            Number((remove ? src : dst).dataset.gear),
            Number((remove ? dst : src).dataset.i),
            remove,
          )
        }
        this.choose(src, false, false)
        if (this.hand) this.choose(dst, false, false)
      }
    }
    root.oncontextmenu = (e) => {
      e.preventDefault()
      const target = slotTarget(e)
      if (target?.dataset.i !== undefined) this.choose(target, true, false)
    }
    root.onclick = (e) => {
      const el = (e.target as HTMLElement).closest('button')
      if (!el) return
      if (el.id === 'toggle') return this.equip('all', 0, this.equipment().gear.some(Boolean))
      if (el.dataset.gear !== undefined) {
        const i = Number(el.dataset.gear)
        const remove = !!this.equipment().gear[i]
        return this.equip(
          i,
          this.inv.findIndex((s) => (remove ? !s : s?.id === 88 + i)),
          remove,
        )
      }
      const place = Number(el.dataset.i),
        id = this.inv[place]?.id
      if (!this.hand && !e.shiftKey && id && id >= 88 && id <= 91) return this.equip(id - 88, place, false)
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
      resultName(job.out, job.n) + ' · ' + (left ? Math.ceil(left / 1000) + ' s' : 'Wartet auf freien Platz')
    if (label.textContent !== text) label.textContent = text
  }
  otherTab() {
    return this.crafting || this.skills
  }
  private equip(gear: number | 'all', place: number, remove: boolean) {
    if (this.pending) return
    if (place < 0)
      return this.notify(remove ? 'Kein freier Platz im Inventar.' : 'Kein passendes Teil im Inventar.')
    this.hand = undefined
    this.pending = crypto.randomUUID()
    this.send('move', { uid: this.pending, gear, place, remove })
  }
  cancelDrag() {
    this.root.querySelector('#gear .target')?.classList.remove('target')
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
    const free = stock.filter((s) => !s).length
    const { gear, armor } = this.equipment()
    const { xp, level } = this.logging()
    const heading = this.skills ? 'Fertigkeiten' : this.crafting ? 'Crafting' : 'Inventar'
    const stars = Array.from(
      { length: 34 },
      (_, i) => `<i style="top:${((i * 37) % 91) + 4}%;left:${((i * 53) % 93) + 3}%"></i>`,
    ).join('')
    const content = this.skills
      ? `<section class="craft">
        <div class="spread"><h3>Holzfällen</h3><b>Level ${level}</b></div>
        <progress value="${xp}" max="20"></progress>
        <span>${xp}/20 EP ${level ? '· Vorläufiges Maximum' : ''}</span></section>`
      : this.crafting
        ? craftList(this.queue()!, this.inv, this.player, this.now(), level)
        : `<div id="slots">${slots(stock)}</div>`
    this.root.innerHTML = `<header>
<h1><svg viewBox="0 0 24 24"><path d="M5 8a4 4 0 0 1 4-4h6a4 4 0 0 1 4 4v11a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2zM9 4V3a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v1M5 11H2v7h3m14-7h3v7h-3M8 21v-7h8v7M9 9h6"/></svg>${this.station ? 'Werkbank' : 'Rucksack'}</h1>
<nav><button data-view="inventory" aria-pressed="${!this.otherTab()}">Inventar <kbd>${this.keyName('inv')}</kbd></button><button data-view="craft" aria-pressed="${this.crafting}">Crafting <kbd>${this.keyName('craft')}</kbd></button><button data-view="skills" aria-pressed="${this.skills}">Fertigkeiten <kbd>${this.keyName('skills')}</kbd></button></nav>
<button id="close" data-act="back" title="Schließen (Esc)" aria-label="Schließen"><svg viewBox="0 0 24 24"><path d="m6 6 12 12M6 18 18 6"/></svg></button>
</header>
<div id="content">
<section id="left"><div class="spread"><h2>Ausrüstung</h2><div id="stat" aria-live="polite"><svg viewBox="0 0 24 24"><path d="M3 5 12 2 21 5v6q0 7-9 11Q3 18 3 11Z"/></svg>Rüstung <b id="total">${armor}</b></div></div>
<div id="stage"><div id="stars">${stars}</div><div id="gear">${gearCells(gear)}</div>
<button id="expand" title="Ansicht vergrößern" aria-label="Ansicht vergrößern"><svg viewBox="0 0 24 24"><path d="M3 9V3h6m6 0h6v6m0 6v6h-6m-6 0H3v-6"/></svg></button>
<button id="turn" title="Charakter drehen" aria-label="Charakter drehen"><svg viewBox="0 0 24 24"><path d="M7 6C-1 7 0 16 11 16m6-10c8 2 7 9-1 10m-9-4 5 4-5 4"/></svg></button>
</div></section>
<section id="right"><div class="spread"><h2 id="heading">${heading}</h2><span class="muted" id="counter">${free} von 45 frei</span></div>
${content}</section>
</div>
<footer><span id="info" role="status">${detail}</span><button class="action" id="toggle">${gear.some(Boolean) ? 'Alles ablegen' : 'Alles anlegen'}</button></footer>
${cursor ? `<div class="carried" aria-hidden="true">${stackArt(cursor)}</div>` : ''}`
    showPortrait(this.root, gear)
    this.tick()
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
