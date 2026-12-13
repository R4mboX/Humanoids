import { recipes, enough, type Queue } from '../shared/crafting.js'
import { items, type Bag } from '../shared/items.js'
import { glyph } from './glyph.js'

export function resultName(id: number, n = 1) {
  return (n > 1 ? n + ' × ' : '') + items[id].name
}
export function craftList(q: Queue, inv: Bag, owner: string, now: number, level: number) {
  const at = q.output.length ? 'bench' : 'hand'
  const full = q.jobs.length >= 5
  const list = recipes
    .filter((r) => r[at] !== 0 && level >= r.level)
    .map((r) => {
      const missing = !r[at] || !enough(inv, r)
      const cost = r.cost.map(([id, n]) => n + ' × ' + items[id].name).join(' · ')
      return `<button data-code="${r.code}" ${full || missing ? 'disabled' : ''}>
      ${glyph(r.out)}<b>${resultName(r.out, r.n)}</b>
      <small class="${missing ? 'missing' : ''}">${cost}</small><time>${r[at] ? r[at] + ' s' : '–'}</time></button>`
    })
    .join('')
  const jobs = Array.from({ length: 5 }, (_, i) => {
    const job = q.jobs[i]
    if (!job) return `<span class="cell">${i + 1}</span>`
    const stop = job.owner === owner
    const text = resultName(job.out, job.n) + (stop ? ' · Abbrechen' : '')
    return `<button class="cell" data-cancel="${job.uid}" ${stop ? '' : 'disabled'} title="${text}" aria-label="${text}">
      ${glyph(job.out)}${job.n && job.n > 1 ? `<span class="num">${job.n}</span>` : ''}${stop ? '<small>×</small>' : ''}</button>`
  }).join('')
  const output = q.output
    .map((s, i) =>
      s
        ? `<button class="cell" title="${resultName(s.id, s.n)} nehmen" data-take="${i}" data-item="${s.id}">${glyph(s.id)}${s.n > 1 ? `<small>${s.n}</small>` : ''}</button>`
        : '<span class="cell"></span>',
    )
    .join('')
  const current = q.jobs[0]
  return `<section class="craft">
    <div class="recipes">${list}</div>
    <div class="spread"><b>${full ? 'Warteschlange voll' : 'Aufträge · ' + q.jobs.length + '/5'}</b><span class="small">× zum Abbrechen</span></div>
    <div class="jobs">${jobs}</div>
    ${current ? `<progress max="${current.ms}" value="${current.ms - current.end + now}"></progress><small data-remaining></small>` : ''}
    ${output ? '<b>Ausgabe · zum Entnehmen anklicken</b><div class="slots">' + output + '</div>' : ''}
    </section>`
}
