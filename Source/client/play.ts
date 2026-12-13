import { starClock } from './clock.js'
import { bitePose } from './berries.js'
import { recipes, planBench, queue, type Queue } from '../shared/crafting.js'
import { menuCursor } from './cursor.js'
import { cell, Inventory } from './inventory.js'
import type { Gesture } from './hands.js'
import { stroke, tools } from './tools.js'
import { Prediction } from '../shared/motion.js'
import { Chat } from './chat.js'
import { Stage } from './scene.js'
import { $, escape, icon, guide } from './ui.js'
import { audio, tone, contact, volume, effect, mixVolumes } from './audio.js'
import { B, benchId, eatMs, items, id, type Bag } from '../shared/items.js'
import { H, key, dist, clamp } from '../shared/world.js'
import { type Body, eye, look, ray, aimedDrop, PROTOCOL, still, type Hit } from '../shared/move.js'
import { preferences, hotkeys, allowedKey } from '../shared/preferences.js'
import { WorldMap } from './map.js'
function initialPreferences() {
  const motion = !matchMedia('(prefers-reduced-motion: reduce)').matches
  try {
    return preferences({
      motion,
      ...JSON.parse(localStorage.getItem('r4.settings') || '{}'),
      flashes: true,
      volume: Number(localStorage.getItem('r4.volume') ?? volume),
      hints: localStorage.getItem('r4.hints') !== '0',
    })
  } catch {
    return preferences({ motion })
  }
}
type HeldAction = {
  uid: string
  source: string
  kind: 'break' | 'eat'
  item?: number
  target?: Hit
  start: number
  duration: number
}

export function play() {
  const area = $('#game')
  area.hidden = false
  area.innerHTML =
    '<div id="hud"><div id="vitals">' +
    [icon('heart'), icon('food'), icon('air')]
      .map(
        (shape, j) =>
          '<div class="vital" title="' +
          ['Leben', 'Nahrung', 'Atem'][j] +
          '">' +
          shape +
          '<div class="track"><i></i></div><b></b></div>',
      )
      .join('') +
    '</div><div id="sky"></div><div id="reticle"></div><div id="target"></div><div id="hint"></div><div id="metric" hidden></div><div id="bottom"><div id="held"></div><div id="bar"></div></div></div><div id="toast"></div><div id="hurt"></div><div id="veil"><div class="panel"></div></div>'
  const veil = $('#veil'),
    panel = $('.panel'),
    toast = $('#toast')
  const chat = new Chat(area)
  let correction = 0,
    ackGap = 0,
    ackAt = 0,
    chunkMs = 0
  let timing:
    | {
        gap: number
        tick: number
        simulation: number
        stream: number
        save: number
        worker: number
        sync: number
        queue: number
        busy: number
      }
    | undefined
  let prediction: Prediction
  let press: HeldAction | undefined
  let rotation = 0,
    playerId = ''
  let equipment: { gear: Bag; armor: number } = { gear: [], armor: 0 }
  let logging = { xp: 0, level: 0 }
  let craftingQueue: Queue = queue()
  let painUntil = 0
  let swing: { start: number; contact: boolean; pain?: boolean; blood?: boolean } | undefined
  let mode = 'loading',
    ready = false,
    world: Stage,
    p: Body,
    hit: Hit | null = null,
    drop: string | undefined,
    frame: any,
    delta = 0,
    dead = '',
    version = 0,
    slot = 0,
    inv: Bag = []
  let sock: WebSocket,
    epoch = '',
    seq = 0,
    last = performance.now(),
    start = last,
    frames = 0,
    bytes = 0,
    walk = 0,
    ms = 0
  let inventory: Inventory | undefined,
    toastTimer = 0,
    active = false,
    hints = true
  const settings = preferences(null)
  let atlas: WorldMap | undefined
  const held = new Set<string>()
  const now = () => performance.now() + delta
  const keyName = (name: string) => settings.keys[name].replace('Key', '')
  const aim = () => (hit ? { loc: [hit.x, hit.y, hit.z].join(','), n: hit.n } : {})
  const item = () => (slot === 9 ? 0 : inv[slot]?.id || 0)
  const send = (t: string, v: object = {}) => {
    if (sock?.readyState === 1)
      sock.send(JSON.stringify({ epoch, t, version, uid: crypto.randomUUID(), ...v }))
  }
  function notify(text: string) {
    toast.textContent = text
    clearTimeout(toastTimer)
    toastTimer = window.setTimeout(() => (toast.textContent = ''), 6200)
  }
  function inputs() {
    const pressed = (k: string) => active && held.has(settings.keys[k])
    return {
      ...still,
      yaw: p.yaw,
      pitch: p.pitch,
      x: +pressed('right') - +pressed('left'),
      z: +pressed('forward') - +pressed('back'),
      jump: pressed('jump'),
      slow: pressed('sneak'),
      run: pressed('run'),
    }
  }
  function sync() {
    if (!p || !prediction) return
    const input = inputs()
    const span = prediction.sample(++seq, input, performance.now())
    send('input', { seq, span, input, slot, active: active && !document.hidden && ready })
  }
  function select(next: number) {
    if (slot !== (next + 10) % 10) {
      stopAction()
      if (!swing?.pain) swing = undefined
    }
    slot = (next + 10) % 10
    sync()
    $('#bar').innerHTML =
      inv
        .slice(0, 9)
        .map((s, i) => cell(s, i, i === slot))
        .join('') +
      '<div aria-label="Leere Hände" title="Leere Hände" class="cell' +
      (slot === 9 ? ' selected' : '') +
      '"><span class="num">0</span><svg class="hand-icon" viewBox="0 0 32 32"><defs><linearGradient id="handFill" x2="0" y2="100%"><stop offset="1" stop-color="#efb682"/><stop offset="1" stop-color="#ff2638"/></linearGradient></defs><path d="M8 16V7a2 2 0 0 1 4 0v7h1V4a2 2 0 0 1 4 0v10h1V6a2 2 0 0 1 4 0v9h1v-5a2 2 0 0 1 4 0v11l-5 8H12L3 18q-1-5 5-2Z"/></svg></div>'
    const d = items[item()]
    $('#held').textContent = slot === 9 ? 'Leere Hände' : item() ? d.name : ''
  }
  function stopAction(source?: string) {
    if (!press || (source && press.source !== source)) return
    send('cancel', { kind: press.kind, action: press.uid })
    press = undefined
  }
  function stopInput() {
    held.clear()
    stopAction()
    sync()
  }
  function eat(repeat: boolean) {
    if (!active || press || now() < painUntil || !items[item()]?.food || !frame || frame.food >= 100) return
    swing = undefined
    const uid = crypto.randomUUID()
    press = {
      uid,
      source: repeat ? 'mouse' : 'single',
      kind: 'eat',
      item: item(),
      start: performance.now(),
      duration: eatMs,
    }
    send('eat', { uid, item: press.item })
  }
  function startAction(source: string) {
    if (press || now() < painUntil) return
    if (!swing) swing = { start: performance.now(), contact: false }
    if (!hit) return send('swing')
    const uid = crypto.randomUUID()
    press = {
      uid,
      source,
      kind: 'break',
      target: hit,
      start: 0,
      duration: 0,
    }
    send('mine', { uid, ...aim() })
  }
  const cursor = menuCursor(
    () => !active && mode !== 'lost' && mode !== 'loading',
    () => inventory?.cancelDrag(),
  )
  let firstLock = true
  function releaseMouse() {
    if (document.pointerLockElement) document.exitPointerLock()
  }
  function modal(view: string, title: string, html: string, closable = true) {
    if (mode === 'map') closeMap()
    if (mode === 'chat') chat.close()
    if (active) {
      active = false
      stopInput()
    }
    if (view !== 'bag') inventory = undefined
    panel.classList.toggle('workshop', view === 'bag')
    mode = view
    if (view === 'lost') releaseMouse()
    cursor()
    veil.hidden = false
    panel.innerHTML =
      '<div class="spread"><h2>' +
      title +
      '</h2>' +
      (closable
        ? '<button class="square" aria-label="Schließen" data-act="back">' + icon('close') + '</button>'
        : '') +
      '</div>' +
      html
  }
  const button = (act: string, text: string, c = 'sub') =>
    '<button class="' + c + '" data-act="' + act + '">' + text + '</button>'
  const pause = () =>
    modal(
      'menu',
      escape(world.config.name),
      button('back', 'Weiterspielen', 'primary') +
        button('options', 'Einstellungen') +
        button('guide', 'Steuerung') +
        button('reset', 'Reset', 'sub reset-link') +
        button('quit', 'Zurück zum Titel'),
      false,
    )
  function closeMap() {
    atlas?.close()
    atlas = undefined
    panel.classList.remove('atlas')
  }
  function resume() {
    if (!ready || dead) return
    if (mode === 'map') closeMap()
    flushSettings()
    inventory = undefined
    mode = ''
    veil.hidden = true
    active = true
    audio(volume)
    cursor()
    sync()
    if (firstLock) {
      firstLock = false
      captureMouse()
    }
  }
  let manualMouse = false
  const captureHint = 'Zum Umsehen ins Spiel klicken.'
  function captureMouse(fromClick = false) {
    if (document.pointerLockElement) return
    const canvas = $('#world')
    const unavailable = () => {
      if (!active || document.pointerLockElement) return
      manualMouse = fromClick
      notify(fromClick ? 'Mit gedrückter mittlerer Maustaste umsehen.' : captureHint)
    }
    if (!canvas.requestPointerLock) return unavailable()
    try {
      canvas.requestPointerLock()?.catch(unavailable)
    } catch {
      unavailable()
    }
  }
  function disconnected(text: string) {
    if (mode === 'lost') return
    ready = false
    modal(
      'lost',
      'Verbindung beendet',
      '<p>' +
        escape(text || 'Der Server ist gerade nicht erreichbar.') +
        '</p>' +
        button('retry', 'Erneut verbinden', 'primary') +
        button('quit', 'Zum Titel'),
      false,
    )
  }
  function options() {
    modal(
      'options',
      'Einstellungen',
      '<div class="options">' +
        (
          [
            ['radius', 'Sichtweite', 2, 6, 1],
            ['resolution', '3D-Auflösung (%)', 50, 100, 5],
            ['fov', 'Sichtfeld', 52, 100, 1],
            ['sensitivity', 'Maus', 0.2, 3, 0.1],
            ['brightness', 'Helligkeit', 0.75, 1.8, 0.05],
            ['scale', 'Anzeige', 0.7, 1.3, 0.05],
            ['volume', 'Gesamtlautstärke', 0, 1, 0.05],
            ['effects', 'Soundeffekte', 0, 1, 0.05],
            ['ambient', 'Umgebungsgeräusche', 0, 1, 0.05],
            ['music', 'Musik', 0, 1, 0.05],
            ['grass', 'Gras-Sichtweite', 4, 40, 1],
          ] as const
        )
          .map(
            ([k, label, min, max, step]) =>
              '<label>' +
              label +
              '<input type="range" min="' +
              min +
              '" max="' +
              max +
              '" step="' +
              step +
              '" data-setting="' +
              k +
              '" value="' +
              (k === 'volume' ? volume : settings[k]) +
              '">' +
              (k === 'grass'
                ? '<output id="grass-value">' +
                  (settings.grass ? settings.grass + ' Blöcke' : 'Automatisch') +
                  '</output>'
                : '') +
              '</label>',
          )
          .join('') +
        (
          [
            ['motion', 'Bewegte Details', settings.motion],
            ['flashes', 'Blitze', settings.flashes],
            ['hints', 'Starthilfe', hints],
          ] as const
        )
          .map(
            ([k, label, v]) =>
              '<label>' +
              label +
              '<input type="checkbox" data-setting="' +
              k +
              '" ' +
              (v ? 'checked' : '') +
              '></label>',
          )
          .join('') +
        '</div>' +
        button('keys', 'Tastenbelegung') +
        button('back', 'Fertig', 'primary'),
    )
    panel.querySelectorAll<HTMLInputElement>('input').forEach(
      (el) =>
        (el.oninput = () => {
          const k = el.dataset.setting!,
            v = el.type === 'checkbox' ? el.checked : Number(el.value)
          if (k === 'grass') {
            settings.grass = +v === 4 ? 0 : +v
            $('#grass-value').textContent = settings.grass ? settings.grass + ' Blöcke' : 'Automatisch'
          } else if (k === 'music' || k === 'effects' || k === 'ambient') {
            settings[k] = +v
            mixVolumes(settings)
          } else if (k === 'volume') audio(+v)
          else if (k === 'hints') {
            hints = !!v
          } else (settings as any)[k] = v
          if (k === 'radius') send('view', { r: v })
          area.style.setProperty('--scale', String(settings.scale))
          world.resize()
          saveSettings()
        }),
    )
  }
  let pending = 0
  function saveSettings() {
    clearTimeout(pending)
    pending = window.setTimeout(flushSettings, 140)
  }
  function flushSettings() {
    if (!pending) return
    clearTimeout(pending)
    pending = 0
    send('profile', { settings: { ...settings, hints, volume } })
  }
  addEventListener('pagehide', flushSettings)
  panel.addEventListener('change', flushSettings)
  function bindings() {
    const labels = [
      'Inventar',
      'Crafting',
      'Aufheben',
      'Ablegen',
      'Vor',
      'Zurück',
      'Links',
      'Rechts',
      'Springen',
      'Sprinten',
      'Schleichen',
      'Weltkarte',
      'Fertigkeiten',
    ]
    modal(
      'keys',
      'Tasten ändern',
      Object.keys(hotkeys)
        .map(
          (k, i) =>
            '<div class="spread">' +
            labels[i] +
            '<button class="tab" data-key="' +
            k +
            '">' +
            escape(keyName(k)) +
            '</button></div>',
        )
        .join('') + button('defaults', 'Zurücksetzen'),
    )
    panel.querySelectorAll<HTMLElement>('[data-key]').forEach(
      (el) =>
        (el.onclick = () => {
          el.textContent = 'Taste drücken …'
          el.onkeydown = (e) => {
            if (e.code === 'Tab') return
            e.preventDefault()
            e.stopPropagation()
            if (allowedKey(e.code)) {
              const other = Object.keys(settings.keys).find((k) => settings.keys[k] === e.code)
              if (other) settings.keys[other] = settings.keys[el.dataset.key!]
              settings.keys[el.dataset.key!] = e.code
              saveSettings()
            }
            bindings()
          }
        }),
    )
  }
  function openBag(crafting = false, station?: string) {
    modal('bag', station ? 'Werkbank' : 'Rucksack', '<div id="inventory"></div>')
    inventory = new Inventory(
      $('#inventory'),
      inv,
      crafting,
      send,
      notify,
      playerId,
      now,
      () => equipment,
      keyName,
      () => logging,
      () => (station ? world.stations.all.get(station) : craftingQueue),
      station,
    )
  }
  panel.onclick = (e) => {
    const k = (e.target as HTMLElement).closest<HTMLElement>('[data-act]')?.dataset.act
    if (k === 'reset') {
      modal(
        'reset',
        'Charakter zurücksetzen?',
        '<p>Dein Inventar, deine erkundete Karte und dein gesamter persönlicher Fortschritt in dieser Welt werden unwiderruflich gelöscht.</p><p class="small">Du startest mit leerem Inventar am Einstieg. Die Welt, dein Konto und deine Einstellungen bleiben erhalten.</p>' +
          button('cancel-reset', 'Abbrechen') +
          button('confirm-reset', 'Charakter zurücksetzen', 'sub reset-confirm'),
      )
      panel.querySelector<HTMLButtonElement>('[data-act=cancel-reset]')?.focus()
      return
    }
    if (k === 'cancel-reset' || (mode === 'reset' && k === 'back')) return pause()
    if (k === 'confirm-reset' && mode === 'reset') {
      send('reset', { confirm: true })
      return pause()
    }
    if (k === 'back') resume()
    if (k === 'quit') {
      flushSettings()
      location.reload()
    }
    if (k === 'retry') {
      sessionStorage.setItem('r4.rejoin', '1')
      location.reload()
    }
    if (k === 'guide') {
      guide()
      cursor()
    }
    if (k === 'options') options()
    if (k === 'keys') bindings()
    if (k === 'defaults') {
      settings.keys = { ...hotkeys }
      saveSettings()
      bindings()
    }
    if (k === 'respawn') send('respawn')
  }
  const info = $('#target'),
    hurt = $('#hurt'),
    hint = $('#hint')
  const clock = starClock($('#sky'))
  function hud() {
    if (!frame) return
    const s = world.skyClock
    clock(s.hour, s.serverDay, world.conditions.id, settings.motion)
    document.querySelectorAll<HTMLElement>('.vital').forEach((el, i) => {
      const v = [frame.hp, frame.food, frame.air][i]
      el.hidden = i === 2 && v === 100
      el.querySelector('b')!.textContent = String(Math.ceil(v))
      el.querySelector('i')!.style.width = v + '%'
    })
    const warnings =
      frame.air < 20
        ? 'Auftauchen!'
        : !frame.food
          ? 'Hunger · Halbes Tempo und keine Heilung'
          : frame.hp < 25
            ? 'Wenig Leben · Ausruhen'
            : ''
    hint.textContent =
      warnings ||
      (hints && inv.filter(Boolean).length < 4
        ? `${keyName('use')} Aufheben\n${keyName('inv')} Inventar · ${keyName('map')} Karte · Tab Menü · Enter Chat`
        : '')
  }
  function receive(m: any) {
    if (m.t === 'hello') {
      epoch = m.epoch
      delta = m.now - performance.now()
      playerId = m.id
      equipment = { gear: m.state.gear ?? [], armor: m.armor }
      logging = m.state.logging ?? { xp: 0, level: 0 }
      craftingQueue = m.state.crafting ?? queue()
      p = m.state.p
      inv = m.state.inv
      version = m.state.version
      Object.assign(settings, m.settings ? preferences(m.settings) : initialPreferences())
      hints = settings.hints
      mixVolumes(settings)
      audio(settings.volume)
      if (!m.settings) send('profile', { initial: true, settings })
      world = new Stage(area, m.world, settings, send)
      for (const b of m.benches) world.stations.update(b)
      prediction = new Prediction(p, world.get)
      select(m.state.selected ?? 0)
      send('view', { r: settings.radius })
      area.style.setProperty('--scale', String(settings.scale))
      requestAnimationFrame(draw)
    }
    if (m.t === 'atlas') atlas?.receive(m)
    if (m.t === 'imported' || (m.t === 'hello' && m.settings)) {
      try {
        for (const key of ['r4.settings', 'r4.hints', 'r4.volume']) localStorage.removeItem(key)
      } catch {}
    }
    if (m.t === 'station') {
      world.stations.update(m.b, m.remove)
      if (inventory?.station === m.b.uid) {
        if (m.remove) pause()
        else inventory?.update(inv)
      }
    }
    if (m.t === 'inventory') {
      equipment = { gear: m.gear ?? [], armor: m.armor }
      const next = m.logging ?? { xp: 0, level: 0 }
      if (next.level > logging.level) {
        const names = recipes
          .filter((r) => r.level > logging.level && r.level <= next.level)
          .map((r) => items[r.out].name)
        notify(
          'Holzfällen – Level ' +
            next.level +
            ' erreicht' +
            (names.length ? ' · Freigeschaltet – ' + names.join(', ') : ''),
        )
      }
      logging = next
      craftingQueue = m.crafting ?? queue()
      inv = m.inv
      version = m.version
      select(slot)
      inventory?.update(inv, m.uid)
      if (press?.kind === 'eat' && m.uid === press.uid) {
        const repeat = press.source === 'mouse' && item() === press.item
        press = undefined
        if (m.applied) {
          frame.food = m.food
          hud()
          if (repeat) eat(true)
        }
      }
    }
    if (m.t === 'frame' || m.t === 'motion') {
      if (m.t === 'motion') {
        m.drops = frame?.drops ?? []
        m.players = frame?.players ?? []
      }
      if (m.timing) timing = m.timing
      if (m.seq > (frame?.seq ?? -1)) {
        const received = performance.now()
        if (ackAt) ackGap = Math.max(ackGap, received - ackAt)
        ackAt = received
      }
      frame = m
      world.on(m)
      const offset = m.now - performance.now()
      delta = Math.abs(offset - delta) > 2500 ? offset : delta * 0.88 + offset * 0.12
      correction = Math.max(correction, prediction.acknowledge(m.p, m.seq, m.discarded))
      if (!ready || dead) Object.assign(p, m.p)
      if (m.death !== dead) {
        dead = m.death
        if (dead) {
          modal(
            'dead',
            'Du bist gestorben',
            '<p>' +
              escape(dead) +
              '</p><p>Dein Inventar bleibt erhalten.</p>' +
              button('respawn', 'Wieder einsteigen', 'primary'),
            false,
          )
        } else pause()
      }
      hud()
    }
    if (m.t === 'teleport') {
      swing = undefined
      if (inventory || atlas) pause()
      if (m.reset) {
        slot = 0
        select(0)
        notify('Charakter zurückgesetzt.')
      }
      stopInput()
      p = m.p
      for (const b of m.benches) world.stations.update(b)
      prediction = new Prediction(p, world.get)
      if (m.reset) resume()
    }
    if (['chunk', 'forest', 'forget', 'block'].includes(m.t)) {
      const previous = m.t === 'block' ? world.cache.get(m.k)?.a[m.idx] : 0
      world.on(m)
      // The ground change belongs to the placement above it, which already plays the effect.
      if (m.t === 'block' && ready && m.n !== B.Water && !(previous === B.Grass && m.n === B.Soil)) {
        const [cx, cz] = m.k.split(',').map(Number)
        const q = {
          x: cx * 16 + (m.idx & 15) + 0.5,
          y: (m.idx >> 8) + 0.5,
          z: cz * 16 + ((m.idx >> 4) & 15) + 0.5,
        }
        if (dist(p, q) < 12) {
          tone(m.n ? 152 : 106, 0.07, 0.093, 'triangle')
          world.particles(q, m.n || previous || 0)
        }
      }
    }
    if (m.t === 'hurt') {
      hurt.style.opacity = '1'
      setTimeout(() => (hurt.style.opacity = '0'), 265)
      tone(90)
      notify(m.why + ' · −' + m.n)
    }
    if (m.t === 'weather') {
      world.region = m.region
      world.last = 0
    }
    if (m.t === 'hurtHand') {
      if (m.until <= painUntil) return
      painUntil = m.until
      if (swing && !swing.contact) {
        swing.pain = true
        swing.blood = m.blood
      } else {
        effect('tss')
        if (m.blood) world.hands.splash()
      }
      stopAction()
    }
    if (m.t === 'picked') effect('plopp')
    if (m.t === 'chat') chat.append(m.name, m.text, m.system)
    if (m.t === 'say') {
      notify(m.text)
      if (m.server) chat.append('Server', m.text, true)
    }
    if (m.t === 'progress') {
      if (m.uid && m.uid !== press?.uid) return
      if (m.kind === 'break') {
        if (!press || m.kind !== press.kind) return
        press.duration = m.duration
        press.start = performance.now() - clamp(now() - m.at, 0, m.duration * 0.6)
        press.target = m.hit
      } else if (!m.kind) press = undefined
    }
  }
  let previous: { x: number; z: number } | undefined
  let stride = 0,
    speed = 0,
    amplitude = 0
  function gesture(t: number, dt: number): Gesture {
    const distance = previous ? Math.hypot(p.x - previous.x, p.z - previous.z) : 0
    previous = { x: p.x, z: p.z }
    const walking = settings.motion && active && p.ground && dt > 0 && distance < 1
    const pace = walking ? Math.min(7, distance / dt) : 0
    const smoothing = 1 - Math.exp(-dt * 10)
    speed += (pace - speed) * smoothing
    stride = (stride + Math.min(10, speed * 1.8) * dt) % (2 * Math.PI)
    amplitude += (Math.min(1, pace / 4) - amplitude) * smoothing
    if (!settings.motion || amplitude < 0.0001) amplitude = 0
    const g: Gesture = {
      bite: 0,
      lift: 0,
      swing: 0,
      follow: 0,
      motion: settings.motion,
      bob: Math.sin(stride) * 0.005 * amplitude,
      damage: 0,
    }
    if (press?.kind === 'eat') {
      g.bite = bitePose((t - press.start) / press.duration, settings.motion)
      return g
    }
    // Mining ends on release. The current visible stroke always follows through.
    if (press?.duration) {
      g.damage = 0.035 + 0.965 * clamp((t - press.start) / press.duration)
      if (!swing) swing = { start: t, contact: false }
    }
    if (!swing) return g
    const tool = tools[item()]
    const elapsed = clamp((t - swing.start) / (tool?.duration ?? 330))
    const contactPhase = tool?.contact ?? 0.56
    const impact = !swing.contact && elapsed >= contactPhase
    const phase = impact ? contactPhase : elapsed
    const ease = (a: number, b: number) => {
      const x = clamp((phase - a) / (b - a))
      return x * x * (3 - 2 * x)
    }
    const force = settings.motion ? 1 : 0.13
    if (tool) Object.assign(g, stroke(tool, phase, force))
    else {
      const down = ease(0.3, contactPhase)
      g.lift = force * (ease(0, 0.3) - down + 0.17 * (ease(contactPhase, 0.68) - ease(0.68, 0.94)))
      g.swing = force * (down - ease(contactPhase, 1))
    }
    if (impact) {
      swing.contact = true
      if (swing.pain) {
        effect('tss')
        if (swing.blood) world.hands.splash()
      } else if (press?.duration && hit) {
        const o = eye(p),
          d = look(p),
          r = hit.d - 0.08,
          b = id(hit.n)
        world.particles({ x: o.x + d.x * r, y: o.y + d.y * r, z: o.z + d.z * r }, hit.n, true)
        contact([1, 6].includes(b) ? 'stone' : 'earth')
      }
    } else if (elapsed === 1) swing = undefined
    return g
  }
  function ripe() {
    return hit?.part === -4 && (world.forest.findPlant(hit)?.ripeAt ?? 0) <= now()
  }
  function draw(t: number) {
    if (mode === 'lost') return
    requestAnimationFrame(draw)
    if (painUntil) {
      const clear = clamp(1 - (painUntil - now()) / 5000)
      for (const stop of document.querySelectorAll('#handFill stop'))
        stop.setAttribute('offset', String(clear))
      if (clear === 1) painUntil = 0
    }
    const dt = clamp((t - last) / 1000, 0, 0.1)
    ms = Math.max(ms, t - last)
    last = t
    frames++
    if (t - start >= 1000) {
      $('#metric').textContent =
        Math.round((1000 * frames) / (t - start)) +
        ' FPS · längstes Bild ' +
        Math.round(ms) +
        ' ms · ' +
        world.cache.size +
        ' Gebiete · ' +
        Math.round(bytes / 1024) +
        ' KiB/s\n' +
        [p.x, p.y, p.z].map(Math.floor).join(' / ') +
        ' · Server ' +
        (frame?.ms || 0).toFixed(1) +
        ' ms · Ping ' +
        (frame?.latency ?? 0) +
        ' ms · Korrektur ' +
        correction.toFixed(3) +
        ' Blöcke\n' +
        world.renderer.info.render.triangles +
        ' △ · ' +
        world.renderer.info.render.calls +
        ' Draws · ' +
        world.renderer.domElement.width +
        '×' +
        world.renderer.domElement.height +
        ' · ' +
        world.renderer.info.memory.geometries +
        ' Geometrien · ' +
        ((world.cache.size * H * 512) / 1048576).toFixed(1) +
        ' MiB Blöcke' +
        (timing
          ? [
              '',
              `Tickabstand ${timing.gap} · Tick ${timing.tick} · Simulation ${timing.simulation} · Versand ${timing.stream} ms`,
              `Speichern ${timing.save} · Generator ${timing.worker} · synchron ${timing.sync} ms`,
              `Bestätigung ${Math.round(Math.max(ackGap, ackAt ? t - ackAt : 0))} ms · offen ${seq - frame.seq} · Puffer ${Math.ceil(timing.queue / 1024)} KiB`,
              `Server während Ping ${timing.busy} · Laden ${chunkMs.toFixed(1)} · Aufbau ${world.meshMs.toFixed(1)} ms`,
            ].join('\n')
          : '')
      start = t
      correction = ackGap = chunkMs = world.meshMs = 0
      frames = bytes = ms = 0
    }
    if (ready && !dead) prediction.draw(p, performance.now())
    if (active && ready && !dead) {
      const i = inputs()
      if (p.ground && (i.x || i.z) && t - walk > (i.run ? 275 : 410)) {
        const ground = id(world.get(Math.floor(p.x), Math.floor(p.y - 0.05), Math.floor(p.z)))
        tone([1, 6].includes(ground) ? 125 : 62, 0.065, 0.09, 'triangle')
        walk = t
      }
    }
    hit = world.forest.target(p, ray(p, world.get))
    inventory?.tick()
    const groundHit = active && item() === benchId ? (hit ?? ray(p, world.get, 10)) : null
    world.stations.preview(
      groundHit && groundHit.n !== benchId && groundHit.part === undefined
        ? planBench(p, groundHit, rotation, world.get, world.forest, frame?.players ?? [])
        : undefined,
    )
    drop = frame && aimedDrop(p, world.get, frame.drops, hit, now())
    const target = press?.target
    if (
      target &&
      (!hit ||
        hit.part !== target.part ||
        hit.n !== target.n ||
        hit.x !== target.x ||
        hit.y !== target.y ||
        hit.z !== target.z)
    )
      stopAction()
    const action =
      hit?.part === -5 ? 'Einsammeln' : ripe() ? 'Ernten' : drop && !press?.duration ? 'aufheben' : ''
    const label = action ? keyName('use') + ' ' + action : ''
    if (info.textContent !== label) info.textContent = label
    world.draw(
      p,
      hit?.part !== undefined ? null : hit,
      item(),
      now(),
      dt,
      ready && !dead ? gesture(t, dt) : undefined,
      ready && !dead ? prediction.camera(p, dt) : p,
    )
    if (
      !ready &&
      frame &&
      world.cache.get(key(p.x, p.z))?.group &&
      [...world.cache.values()].filter((c) => c.group).length >= 6
    ) {
      ready = true
      send('ready')
      resume()
    }
  }
  document.addEventListener('pointerlockchange', () => {
    // A previous lock request may complete after a new menu has opened.
    if (mode === 'lost' && document.pointerLockElement) return releaseMouse()
    manualMouse = false
    if (document.pointerLockElement && toast.textContent === captureHint) toast.textContent = ''
    if (!document.pointerLockElement && active) {
      stopInput()
      notify(captureHint)
    }
  })
  addEventListener('mousemove', (e) => {
    if (active && (document.pointerLockElement || e.buttons & 4)) {
      p.yaw -= (e.movementX || 0) * 0.002 * settings.sensitivity
      p.pitch = clamp(p.pitch - (e.movementY || 0) * 0.002 * settings.sensitivity, -1.56, 1.56)
    }
  })
  area.addEventListener('contextmenu', (e) => e.preventDefault())
  area.addEventListener('mousedown', (e) => {
    if (!active || (e.button !== 0 && e.button !== 2)) return
    if (!document.pointerLockElement && !manualMouse) {
      captureMouse(true)
      return
    }
    sync()
    if (items[item()]?.food && (e.button === 0 || hit?.n !== benchId)) eat(e.button === 0)
    else if (e.button === 0) startAction('mouse')
    else if (hit && !press) {
      const b = world.stations.at(hit.x, hit.y, hit.z)
      if (b && hit.n === benchId) openBag(true, b.uid)
      else send('place', { ...aim(), turn: rotation })
    }
  })
  addEventListener('mouseup', (e) => {
    if (e.button === 0) stopAction('mouse')
  })
  addEventListener('wheel', (e) => {
    if (active) select(slot + Math.sign(e.deltaY))
  })
  addEventListener('blur', () => {
    manualMouse = false
    if (active) stopInput()
  })
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && active) stopInput()
  })
  const movementKey = (k: string) =>
    ['forward', 'back', 'left', 'right', 'jump', 'sneak', 'run'].some((a) => settings.keys[a] === k)
  addEventListener('keyup', (e) => {
    if (held.delete(e.code) && movementKey(e.code)) sync()
    stopAction(e.code)
  })
  addEventListener('keydown', (e) => {
    if (!ready || dead || $<HTMLDialogElement>('#guide').open || e.isComposing) return
    const k = e.code,
      keys = settings.keys
    const enter = k === 'Enter' || k === 'NumpadEnter'
    if (k === 'Tab' && (e.altKey || e.ctrlKey || e.metaKey || e.shiftKey)) return
    if (mode === 'chat') {
      if (enter || k === 'Escape' || k === 'Tab') {
        e.preventDefault()
        if (e.repeat) return
        const text = chat.close()
        if (enter && text) send('chat', { text })
        resume()
      }
      return
    }
    if (mode) {
      if (k === 'Tab') {
        e.preventDefault()
        if (!e.repeat) resume()
        return
      }
      if (mode === 'map' && k === keys.map && !e.altKey && !e.metaKey) {
        e.preventDefault()
        if (!e.repeat) resume()
        return
      }
      if (mode === 'reset' && k === 'Escape') {
        e.preventDefault()
        pause()
        return
      }
      if (mode === 'bag' && inventory && k === keys.inv && inventory.otherTab()) {
        if (!e.repeat) inventory.switchTab(false)
        return
      }
      if (mode === 'bag' && inventory && k === keys.skills) {
        e.preventDefault()
        inventory.switchTab(false, true)
        return
      }
      if (mode === 'bag' && inventory && k === keys.craft) {
        e.preventDefault()
        if (!e.repeat) inventory.switchTab()
        return
      }
      if (!e.repeat && (k === 'Escape' || (mode === 'bag' && (k === keys.inv || k === keys.craft)))) {
        e.preventDefault()
        resume()
      }
      return
    }
    if (k === 'Escape' || e.altKey || e.metaKey || !active) return
    e.preventDefault()
    if (e.repeat) return
    if (k === 'Tab') return pause()
    if (enter) {
      active = false
      stopInput()
      mode = 'chat'
      cursor()
      chat.open()
      return
    }
    if (k === 'F3') {
      $('#metric').hidden = !$('#metric').hidden
      return
    }
    if (k === keys.map) {
      modal('map', 'Weltkarte', '<div id="atlas"></div>')
      panel.classList.add('atlas')
      atlas = new WorldMap($('#atlas'), world.config, p, send)
      return
    }
    held.add(k)
    if (movementKey(k)) sync()
    if (k === keys.skills) {
      openBag()
      inventory?.switchTab(false, true)
      return
    }
    if (k === keys.inv || k === keys.craft) {
      openBag(k === keys.craft)
      return
    }
    if (k === 'KeyR' && item() === benchId) rotation = (rotation + 1) % 4
    if (k === 'Digit0') select(9)
    if (/^Digit[1-9]$/.test(k)) select(Number(k[5]) - 1)
    if (k === keys.use && hit?.part === -5) {
      sync()
      send('collect', aim())
    } else if (k === keys.use && ripe()) {
      sync()
      send('harvest', aim())
    } else if (k === keys.use && drop) {
      sync()
      send('pickup', { drop })
    }
    if (slot !== 9 && k === keys.drop) send('drop')
  })
  modal('loading', 'Landschaft wird geladen …', '<p>Der Server sendet die Umgebung des Einstiegs.</p>', false)
  const url = new URL('/play?v=' + PROTOCOL, location.href)
  url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:'
  sock = new WebSocket(url)
  sock.onmessage = (e) => {
    bytes += e.data.length
    const start = performance.now()
    const message = JSON.parse(e.data)
    receive(message)
    if (message.t === 'chunk') chunkMs = Math.max(chunkMs, performance.now() - start)
  }
  sock.onclose = (e) => disconnected(e.reason)
  setInterval(() => {
    if (ready && !dead) sync()
  }, 50)
}
