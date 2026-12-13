export const $ = <T extends HTMLElement = HTMLElement>(s: string) => document.querySelector<T>(s)!
export const escape = (s: string) =>
  s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;')
const icons = {
  heart: 'M12 21 3 12C-2 5 7 0 12 6C17 0 26 5 21 12Z',
  food: 'M12 8C5 3 1 11 6 19Q8 23 12 20Q16 23 18 19C23 11 19 3 12 8ZM12 8Q11 2 18 2Q17 7 12 8Z',
  air: 'M13 15a5 5 0 1 1-10 0 5 5 0 1 1 10 0ZM21 7a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z',
  moon: 'M21 13A9 9 0 0 1 11 3a9 9 0 1 0 10 10Z',
  sun: 'M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0ZM12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1',
  mute: 'M3 9h4l5-4v14l-5-4H3ZM17 10l5 5m-5 0 5-5',
  loud: 'M2 9h4l5-4v14l-5-4H2ZM15 8q4 4 0 8m3-11q7 7 0 14',
  lock: 'M5 10h14v11H5zM8 10V7a4 4 0 1 1 8 0v3M12 14v3',
  eye: 'M2 12S6 5 12 5s10 7 10 7-4 7-10 7-10-7-10-7ZM15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z',
  hidden: 'M3 3l18 18M10 5q7-1 12 7l-2 3M5 8l-3 4Q8 21 16 18',
  arrow: 'M4 12h16m-7-7 7 7-7 7',
  person: 'M16 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0ZM4 21a8 7 0 1 1 16 0Z',
  close: 'M6 6l12 12m0-12L6 18',
  gear: 'M3 6h4m4 0h10M3 12h11m4 0h3M3 18h6m4 0h8M7 4h4v4H7zM14 10h4v4h-4zM9 16h4v4H9z',
}
export const icon = (k: keyof typeof icons) =>
  '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + icons[k] + '"/></svg>'
export function guide() {
  const d = $<HTMLDialogElement>('#guide')
  d.innerHTML =
    '<div class="spread"><h2>Steuerung</h2><button class="square" aria-label="Schließen">' +
    icon('close') +
    '</button></div><div class="guide">' +
    [
      ['W A S D', 'Bewegen'],
      ['Maus', 'Umsehen'],
      ['Leertaste', 'Springen / auftauchen'],
      ['Umschalt / Strg', 'Sprinten / schleichen'],
      ['Linksklick halten', 'Abbauen oder fortlaufend essen'],
      ['Rechtsklick', 'Bauen / Werkbank öffnen / pflanzen / ein Stück essen'],
      ['R', 'Werkbank drehen'],
      ['F', 'Aufheben / ernten'],
      ['M', 'Weltkarte öffnen / schließen'],
      ['E / C / K', 'Inventar / Crafting / Fertigkeiten'],
      ['Linksklick im Inventar', 'Stapel nehmen oder ablegen'],
      ['Rechtsklick im Inventar', 'Halbieren oder einzeln ablegen'],
      ['Umschalt-Klick', 'Stapel schnell verschieben'],
      ['1–9 / 0 / Mausrad', 'Gegenstand wählen · 0 für leere Hände'],
      ['Q', 'Ablegen'],
      ['Enter', 'Chat öffnen / senden'],
      ['Tab', 'Chat schließen / Menü öffnen'],
      ['Esc', 'Maus lösen / Chat verwerfen'],
      ['F3', 'Messwerte und Koordinaten'],
    ]
      .map(([k, v]) => '<b>' + k + '</b><span>' + v + '</span>')
      .join('') +
    '</div>'
  d.querySelector('button')!.onclick = () => d.close()
  d.showModal()
}
