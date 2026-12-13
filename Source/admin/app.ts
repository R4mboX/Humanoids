import { modes } from '../shared/climate.js'
import { items } from '../shared/items.js'
import { recipes, research } from '../shared/crafting.js'
import { glyph } from '../client/glyph.js'
import { biomes, terrainColors, seasons } from '../shared/world.js'
const $ = <T extends HTMLElement = HTMLElement>(s: string) => document.querySelector<T>(s)!
const input = (id: string) => $<HTMLInputElement>('#' + id)
const value = (id: string) => input(id).value
let data: any,
  first = true,
  busy = false,
  point: any,
  map: any,
  timer = 0
function notice(text: string) {
  $('#notice').textContent = text
  clearTimeout(timer)
  timer = window.setTimeout(() => ($('#notice').textContent = ''), 5700)
}
async function request(cmd: string, args = {}) {
  const res = await fetch('/manage', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-R4': '1' },
    body: JSON.stringify({ cmd, ...args }),
  })
  const v = await res.json()
  if (!res.ok) throw Error(v.error || 'Nicht verfügbar')
  return v
}
const stamp = (time: number) => new Date(time).toLocaleString('de-DE', { timeZone: 'Europe/Berlin' })
const size = (n: number) =>
  n >= 2 ** 30 ? (n / 2 ** 30).toFixed(1) + ' GB' : (n / 2 ** 20).toFixed(1) + ' MB'
function node(p: HTMLElement, tag: string, text = '', cls = '') {
  const e = document.createElement(tag)
  e.className = cls
  e.textContent = text
  p.append(e)
  return e
}
function pane(q: string) {
  const p = $(q)
  p.replaceChildren()
  return p
}
function action(p: HTMLElement, k: string, title: string, id: string) {
  const e = node(p, 'button', title)
  e.dataset.cmd = k
  e.dataset.id = id
}
function list(q: string, values: any[], empty: string, render: (e: HTMLElement, v: any) => void) {
  const p = pane(q)
  if (!values.length) node(p, 'p', empty)
  for (const x of values) render(node(p, 'div', '', 'entry'), x)
}
// Build the catalog from the same definitions as the game, even when the world is offline.
function catalogs() {
  const blocks = Object.entries(items).filter(([, def]) => def.worldBlock)
  function showBlocks() {
    const filter = value('filter').trim().toLowerCase().replace(/^#/, '')
    const visible = blocks.filter(
      ([id, def]) => id.includes(filter) || def.name.toLowerCase().includes(filter),
    )
    $('#count').textContent = String(visible.length)
    const grid = pane('#block-list')
    if (!visible.length) node(grid, 'p', 'Keine passenden Blöcke.')
    for (const [id, def] of visible) {
      const tile = node(grid, 'div', '', 'block')
      tile.innerHTML = glyph(Number(id))
      const text = node(tile, 'div')
      node(text, 'b', def.name)
      node(text, 'small', '#' + id)
    }
  }
  input('filter').oninput = showBlocks
  showBlocks()
  list('#recipe-list', recipes, 'Noch keine Craftingrezepte vorhanden', (e, r: (typeof recipes)[number]) => {
    node(
      e,
      'p',
      [r.hand && 'Rucksack · ' + r.hand + ' s', r.bench && 'Werkbank · ' + r.bench + ' s']
        .filter(Boolean)
        .join(' / '),
    )
    if (r.level) node(e, 'p', 'Werkbank · Holzfällen ab Level ' + r.level)
    node(e, 'b', r.n + ' × ' + items[r.out].name)
    node(e, 'p', r.cost.map(([id, n]) => n + ' × ' + items[id].name).join(' · '))
  })
  list('#research-list', research, 'Noch keine Forschungen vorhanden', (e, r) => node(e, 'b', r.name))
}
catalogs()

async function refresh() {
  try {
    const a = await request('overview')
    data = a
    const w = data.world,
      s = data.stats,
      players = s?.players || []
    $('#state').textContent =
      a.pending === 'start'
        ? 'Startet …'
        : a.pending === 'stop'
          ? 'Stoppt …'
          : a.pending === 'restart'
            ? 'Neustart …'
            : a.pending
              ? 'In Arbeit …'
              : a.state
    $('#state').className = a.state === 'Online' ? 'up' : ''
    $('#name').textContent = w?.name || 'Keine Welt'
    const delta = s?.climate.offset || 0
    const v =
      (delta < 0 ? '−' : '+') +
      String(Math.floor(Math.abs(delta) / 60)).padStart(2, '0') +
      ':' +
      String(Math.abs(delta) % 60).padStart(2, '0')
    $('#clock').textContent = s
      ? 'Server ' + s.serverTime + ' · ' + v + ' · Welt ' + s.sky.time
      : 'Zeitsteuerung offline'
    if (first || !input('delta').value) input('delta').placeholder = v
    if (!$('#weather').hidden) void paintWeather()
    const metrics = pane('#metrics')
    for (const [name, v, detail] of [
      ['Spieler', String(players.length), 'aktuell verbunden'],
      [
        'Weltzeit',
        s ? s.sky.time.slice(0, 5) + ' · ' + seasons[s.sky.season] : '—',
        s
          ? s.weather.name +
            ' · ' +
            s.weather.trend +
            ' · Wechsel in ' +
            Math.ceil(s.sky.next / 3600000) +
            ' h'
          : 'Serverzeit',
      ],
      [
        'Simulation',
        s ? s.tick.toFixed(1) + ' ms' : '—',
        s ? 'Spitze ' + s.peak.toFixed(1) + ' ms · ' + s.cache + ' Gebiete' : 'je Schritt',
      ],
      [
        'Freier Speicher',
        size(a.free),
        s ? size(s.memory) + ' RAM · Last ' + Math.round(a.load * 100) + ' %' : 'Datenträger',
      ],
    ]) {
      const b = node(metrics, 'div')
      node(b, 'p', name)
      node(b, 'strong', v)
      node(b, 'small', detail)
    }
    if (first) {
      input('motd').value = a.motd
      first = false
    }
    const rec = $<HTMLSelectElement>('#recipient')
    if (
      JSON.stringify([...rec.options].slice(1).map((o) => o.value)) !==
      JSON.stringify(players.map((u: any) => u.id))
    ) {
      const old = rec.value
      rec.replaceChildren(new Option('Alle Spieler', ''))
      for (const u of players) rec.add(new Option(u.name, u.id))
      if (old) rec.value = old
    }
    list('#online', players, 'Zurzeit ist niemand in der Welt.', (e, u) => {
      node(e, 'b', u.name)
      node(
        e,
        'p',
        Math.floor((Date.now() - u.joined) / 60000) +
          ' min · ' +
          u.latency +
          ' ms · ' +
          Math.ceil(u.hp) +
          ' Leben',
      )
      node(e, 'p', 'Position ' + [u.p.x, u.p.y, u.p.z].map(Math.floor).join(' / '))
      const r = node(e, 'div', '', 'row')
      for (const [k, t] of [
        ['rescue', 'Zurückholen'],
        ['kick', 'Trennen'],
        ['ban', 'Sperren'],
      ])
        action(r, k, t, u.id)
    })
    list('#bans', a.bans, 'Keine aktiven Sperren.', (e, b) => {
      node(e, 'b', b.name)
      node(e, 'p', 'Bis ' + stamp(b.until) + ' · ' + b.reason)
      action(e, 'unban', 'Freigeben', b.id)
    })
    const previous = w && a.backups.find((b: any) => b.worldId === w.id)
    const growth = previous
      ? ' · ' +
        (w.bytes >= previous.size ? '+' : '') +
        ((w.bytes - previous.size) / 1048576).toFixed(2) +
        ' MiB inkl. Journal seit ' +
        stamp(previous.ts)
      : ''
    $('#details').textContent = w
      ? 'Seed ' +
        w.seed +
        ' · Generator ' +
        w.gen +
        ' · ' +
        size(w.bytes) +
        growth +
        '\n' +
        w.id +
        '\nEinstieg ' +
        [w.spawn.x, w.spawn.y, w.spawn.z].join(' / ') +
        '\nErster Start ' +
        (w.anchor ? stamp(w.anchor) : 'ausstehend') +
        (w.created ? '\nErstellt ' + stamp(w.created) : '') +
        (w.anchor ? ' · ' + Math.floor((Date.now() - (w.created || w.anchor)) / 3600000) + ' h alt' : '') +
        '\nLetzte Sicherung ' +
        (previous ? stamp(previous.ts) : 'ausstehend')
      : 'Erstelle eine Welt oder wähle eine Sicherung.'
    list('#saves', a.backups, 'Noch keine Sicherungen.', (e, b) => {
      node(e, 'b', (b.kind === 'world' ? b.world : 'Serverkonten') + ' · ' + stamp(b.ts))
      node(e, 'p', size(b.size) + ' · Format ' + b.format + (b.auto ? ' · automatisch' : ''))
      node(e, 'small', 'SHA-256 ' + b.sha)
      if (b.kind === 'world') action(node(e, 'div', '', 'row'), 'restore', 'Wiederherstellen', b.name)
    })
    list('#history', a.audit, 'Keine Aktionen.', (e, x) => {
      node(e, 'b', x.action + ' · ' + x.result)
      node(e, 'p', stamp(x.ts) + ' · ' + x.src + ' · ' + x.target)
    })
    const low = a.free < 1073741824
    $('#health').className = a.problem || low ? 'error' : ''
    $('#health').textContent =
      (a.problem || '') +
      (low ? ' Speicher wird knapp. ' : '') +
      (s
        ? 'Läuft seit ' +
          Math.floor(s.uptime / 60) +
          ' min · Letzter Speicherstand ' +
          stamp(s.saved) +
          ' in ' +
          s.saveMs.toFixed(1) +
          ' ms'
        : '')
    document.querySelectorAll<HTMLButtonElement>('[data-cmd]').forEach((n) => {
      const cmd = n.dataset.cmd!
      n.disabled =
        busy ||
        !!a.pending ||
        (!w && ['random', 'again', 'delete', 'start'].includes(cmd)) ||
        (!s && ['stop', 'restart', 'announce'].includes(cmd)) ||
        (cmd === 'start' && !!s)
    })
  } catch {
    $('#state').textContent = 'Keine Verbindung'
    $('#state').className = ''
  }
}
const cfg = () => ({ seed: Number(value('seed')), sea: Number(value('sea')), scale: Number(value('scale')) })
const canvas = $<HTMLCanvasElement>('#map')
function draw() {
  const ctx = canvas.getContext('2d')!
  canvas.hidden = false
  for (let i = 0; i < 160 ** 2; i++) {
    ctx.globalAlpha = 1
    ctx.fillStyle = terrainColors[map.pixels[2 * i]]
    ctx.fillRect(i % 160, i >> 0 ? Math.floor(i / 160) : 0, 1, 1)
    ctx.globalAlpha = Math.min(0.48, Math.abs(map.pixels[i * 2 + 1] - cfg().sea) / 75)
    ctx.fillStyle = map.pixels[i * 2 + 1] > cfg().sea ? '#fff' : '#000'
    ctx.fillRect(i % 160, Math.floor(i / 160), 1, 1)
  }
  ctx.globalAlpha = 1
  ctx.strokeStyle = '#ff4949'
  ctx.lineWidth = 1.5
  ctx.strokeRect(78 + point.x / 2, 78 + point.z / 2, 5, 5)
  const info = ['Start bei ' + [point.x, point.y, point.z].join(' / ')]
  $('#point').textContent = info.join(' · ') + '. Auf einen Grass-Block klicken, um den Start zu versetzen.'
  $('#coords').textContent = '320 × 320 Blöcke · Höhenstufen und Biome'
  $('[data-cmd=create]').hidden = false
}
let previewSerial = 0
function resetPreview() {
  previewSerial++
  point = null
  canvas.hidden = $('[data-cmd=create]').hidden = true
  $('#point').textContent = $('#coords').textContent = ''
}
async function generate() {
  resetPreview()
  const serial = previewSerial
  $('#point').textContent = 'Karte wird berechnet …'
  try {
    const result = await request('preview', cfg())
    if (serial !== previewSerial) return
    map = result
    point = map.point
    draw()
  } catch (e) {
    if (serial === previewSerial) $('#point').textContent = String(e)
  }
}
$('#generate').onclick = generate
$('#random').onclick = () => {
  input('seed').value = String(Math.floor(Math.random() * 1e8))
  void generate()
}
for (const k of ['seed', 'sea', 'scale']) input(k).oninput = resetPreview
const at = (e: MouseEvent) =>
  [e.offsetX / canvas.clientWidth, e.offsetY / canvas.clientHeight].map((a) => Math.floor(a * 160))
canvas.onmousemove = (e) => {
  const [x, z] = at(e),
    i = (x + z * 160) * 2
  $('#coords').textContent =
    biomes[map.pixels[i]] + ' · X ' + (x * 2 - 160) + ' · Z ' + (z * 2 - 160) + ' · Höhe ' + map.pixels[i + 1]
}
canvas.onclick = async (e) => {
  const [x, z] = at(e)
  const serial = ++previewSerial
  point = null
  $('[data-cmd=create]').hidden = true
  $('#point').textContent = 'Standort wird geprüft …'
  try {
    const result = await request('point', { ...cfg(), x: x * 2 - 160, z: z * 2 - 160 })
    if (serial !== previewSerial) return
    point = result.point
    draw()
  } catch (e) {
    if (serial !== previewSerial) return
    point = null
    $('[data-cmd=create]').hidden = true
    $('#point').textContent = String(e)
    notice(String(e))
  }
}
input('announcement').oninput = () => ($('#preview').textContent = value('announcement'))
function confirmAction(cmd: string, big: boolean, expected: string) {
  const dialog = $<HTMLDialogElement>('#question')
  $('#title').textContent = (
    {
      create: 'Neue Welt erstellen',
      delete: 'Aktive Welt löschen',
      random: 'Mit zufälligem Seed neu generieren',
      again: 'Welt neu generieren',
      restore: 'Sicherung laden',
      stop: 'Spielserver stoppen',
      restart: 'Server neu starten',
      kick: 'Spieler trennen',
      ban: 'Konto sperren',
      unban: 'Konto freigeben',
      rescue: 'Spieler zurückholen',
    } as Record<string, string>
  )[cmd]
  $('#warning').textContent = big
    ? (cmd === 'random'
        ? 'Name, Maßstab und Meeresspiegel bleiben erhalten. Die neue Welt startet mit dem neuesten Generator und leeren Spielständen einschließlich Erkundungskarten. '
        : '') +
      'Der Spielserver stoppt. Vorhandene Bauten und Inventare werden gesichert und aus dem aktiven Spiel genommen. Konten bleiben erhalten. Zum Bestätigen „' +
      expected +
      '“ eingeben.'
    : cmd === 'stop' || cmd === 'restart'
      ? 'Alle verbundenen Spieler werden gewarnt und getrennt.'
      : 'Diese Aktion betrifft das ausgewählte Konto.'
  $('#prompt').hidden = !big && cmd !== 'kick' && cmd !== 'ban'
  $('#prompt span').textContent = big ? 'Bestätigung' : 'Grund (optional)'
  input('confirm').value = ''
  $('#duration').hidden = cmd !== 'ban'
  dialog.returnValue = 'cancel'
  return new Promise<boolean>((resolve) => {
    dialog.onclose = () => resolve(dialog.returnValue === 'ok')
    dialog.showModal()
  })
}
document.onclick = async (e) => {
  const el = (e.target as Element).closest<HTMLElement>('button')
  if (!el) return
  const { page, tab, cmd, id } = el.dataset
  if (page) {
    if (page === 'weather') void paintWeather()
    document.querySelectorAll<HTMLElement>('[data-panel]').forEach((n) => (n.hidden = n.id !== page))
    document.querySelectorAll('[data-page]').forEach((n) => {
      n.classList.toggle('on', n === el)
      n.setAttribute('aria-pressed', String(n === el))
    })
    return
  }
  if (tab) {
    document.querySelectorAll<HTMLElement>('#status section').forEach((n) => (n.hidden = n.id !== tab))
    document.querySelectorAll('[data-tab]').forEach((n) => n.classList.toggle('on', n === el))
  }
  if (!cmd || busy || !data) return
  const big = ['create', 'random', 'again', 'restore', 'delete'].includes(cmd)
  const previous = data.world?.id || '',
    expected = data.world?.name || 'NEU'
  if (cmd === 'announce' && $('#recipient').querySelectorAll('option:checked').length !== 1) {
    notice('Empfänger neu wählen.')
    return
  }
  if (!['announce', 'motd', 'backup'].includes(cmd) && !(await confirmAction(cmd, big, expected))) return
  if (big && value('confirm') !== expected) {
    notice('Bestätigung stimmt nicht überein.')
    return
  }
  busy = true
  notice('Wird ausgeführt …')
  try {
    const args: any = {
      id,
      previous,
      confirm: value('confirm'),
      text: value('confirm'),
      hours: Number(
        $('#duration select').getAttribute('value') || $<HTMLSelectElement>('#duration select').value,
      ),
    }
    if (cmd === 'announce') {
      args.id = value('recipient')
      args.text = value('announcement')
    }
    if (cmd === 'motd') args.text = value('motd')
    if (cmd === 'create')
      Object.assign(args, cfg(), {
        name: value('worldName'),
        exact: true,
        x: Math.floor(point.x),
        z: Math.floor(point.z),
      })
    if (cmd === 'restore') args.backup = id
    await request(cmd, args)
    notice('Erfolgreich ausgeführt.')
    if (cmd === 'announce') {
      input('announcement').value = ''
      $('#preview').textContent = ''
    }
  } catch (e) {
    notice(String(e))
  } finally {
    busy = false
    void refresh()
  }
}
void refresh()
setInterval(refresh, 3200)
let center: { x: number; z: number } | undefined,
  initialized = false,
  chartSeq = 0
for (const [i, name] of modes.entries()) $<HTMLSelectElement>('#mode').add(new Option(name, String(i)))
async function adjust(cmd: string, args: object) {
  try {
    await request(cmd, args)
    notice('Übernommen')
    await refresh()
  } catch (e) {
    notice(String(e))
  }
}
$('#apply-time').onclick = () => {
  const m = value('delta')
    .trim()
    .match(/^([+−-]?)(\d{1,2}):([0-5]\d)$/)
  if (!m || +m[2] > 23) return notice('Bitte einen Versatz wie +02:30 oder -00:45 eingeben.')
  void adjust('offset', { offset: (m[1] && m[1] !== '+' ? -1 : 1) * (60 * +m[2] + +m[3]) })
}
$('#zero-time').onclick = () => {
  input('delta').value = '+00:00'
  void adjust('offset', { offset: 0 })
}
$('#change-weather').onclick = () => adjust('climate', { speed: +value('speed'), mode: +value('mode') })
$('#auto').onclick = () => {
  initialized = false
  return adjust('climate', { speed: 1, mode: 0 })
}
$('#home').onclick = () => {
  center = undefined
  void paintWeather()
}
$('#go').onclick = () => {
  center = { x: +value('wx'), z: +value('wz') }
  void paintWeather()
}
$('#layer').onchange = () => paintWeather()
const chart = $<HTMLCanvasElement>('#chart')
chart.onclick = (e) => {
  if (!center) return
  center = {
    x: center.x + 64 * (Math.floor((e.offsetX / chart.clientWidth) * 41) - 20),
    z: center.z + 64 * (Math.floor((e.offsetY / chart.clientHeight) * 41) - 20),
  }
  void paintWeather()
}
async function paintWeather() {
  const seq = ++chartSeq
  if (!data?.stats || !data.world) {
    $('#climate-state').textContent = 'Spielserver offline'
    return
  }
  center ??= { x: Math.floor(data.world.spawn.x), z: Math.floor(data.world.spawn.z) }
  try {
    const r = await request('chart', center)
    if (seq !== chartSeq) return
    const g = chart.getContext('2d')!,
      thermal = value('layer') === 'Temperatur'
    for (const [i, [id, temp, dx, dz, amount]] of r.cells.entries()) {
      const x = (i % 41) * 16,
        z = Math.floor(i / 41) * 16
      g.fillStyle = thermal
        ? 'hsl(' + Math.max(0, Math.min(255, 176 - temp * 6)) + ' 72% 61%)'
        : [
            '',
            '#ffe596',
            '#b2d8e6',
            '#9aaec4',
            '#6bb8dd',
            '#367abe',
            '#8962ae',
            '#eafaff',
            '#d6d5bd',
            '#638599',
            '#adb6ff',
          ][id]
      g.fillRect(x, z, 16, 16)
      if (amount > 0 && !thermal) {
        g.fillStyle = 'rgba(6,23,60,' + amount * 0.0034 + ')'
        g.fillRect(x, z, 16, 16)
      }
      if ((i % 41) % 4 === 0 && Math.floor(i / 41) % 4 === 0) {
        g.save()
        g.translate(x + 8, z + 8)
        g.rotate(Math.atan2(dz, dx))
        g.scale(0.6 + Math.hypot(dx, dz) * 0.01, 1)
        g.strokeStyle = !thermal && [5, 6, 9].includes(id) ? '#fff' : '#142131'
        g.lineWidth = 2
        g.stroke(new Path2D('M-9 0H9L4 -4M9 0L4 4'))
        g.restore()
      }
    }
    g.strokeStyle = '#fff'
    g.lineWidth = 4
    g.strokeRect(319, 319, 18, 18)
    g.strokeStyle = '#1b2335'
    g.lineWidth = 2
    g.strokeRect(319, 319, 18, 18)
    $('#legend').textContent = thermal
      ? 'Blau · Frost     Türkis · 0 °C     Gelb · 20 °C     Rot · 30 °C'
      : 'Gelb · klar     Grau · Wolken     Blau · Regen     Violett · Gewitter     Weiß · Schnee'
    if (!initialized) {
      input('mode').value = String(r.c.mode)
      input('speed').value = String(r.c.speed)
      initialized = true
    }
    for (const k of ['x', 'z'] as const)
      if (document.activeElement !== input('w' + k)) input('w' + k).value = String(r[k])
    $('#climate-state').textContent =
      (r.c.mode ? 'Manuell · ' : '') + modes[r.c.mode] + ' · ' + (r.c.speed ? r.c.speed + '×' : 'pausiert')
    $('#location').textContent = 'X ' + r.x + ' · Z ' + r.z + ' · Vorhersage in Echtzeit'
    const panel = pane('#forecast')
    for (const v of r.forecast) {
      const row = node(panel, 'article')
      node(
        row,
        'b',
        (v.min ? '+' + v.min + ' min' : 'Jetzt') + ' · ' + v.name + ' · ' + v.temp.toFixed(1) + ' °C',
      )
      node(
        row,
        'p',
        Math.round(v.pressure) +
          ' hPa · ' +
          Math.round(v.humidity * 100) +
          ' % Feuchte · Wind ' +
          Math.round(v.strength * 85) +
          ' km/h Richtung ' +
          ['O', 'SO', 'S', 'SW', 'W', 'NW', 'N', 'NO'][
            (Math.round((Math.atan2(v.dz, v.dx) * 4) / Math.PI) + 8) % 8
          ],
      )
    }
  } catch (e) {
    notice(String(e))
  }
}
