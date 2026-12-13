import { minAccountPasswordLength } from '../shared/account.js'
import { $, escape, icon, guide } from './ui.js'
import { audio, volume, ambience } from './audio.js'
import { PROTOCOL } from '../shared/move.js'
const start = $('#start'),
  area = $('#formArea'),
  err = $('#error')
type Mode = 'entry' | 'login' | 'register' | 'password' | 'reset' | 'play' | 'offline'
let account = { name: '', motd: '' },
  wait = 0
for (let i = 0; i < 38; i++) {
  const n = document.createElement('i')
  n.style.cssText =
    'left:' +
    Math.random() * 98 +
    '%;top:' +
    (28 + Math.random() * 70) +
    '%;animation-delay:-' +
    Math.random() * 10 +
    's'
  $('.dust').append(n)
}
function icons() {
  const night = start.classList.contains('moon')
  ambience(night)
  for (const [id, k, label] of [
    ['theme', night ? 'sun' : 'moon', night ? 'Tagesansicht' : 'Nachtansicht'],
    ['sound', volume ? 'loud' : 'mute', volume ? 'Ton ausschalten' : 'Ton einschalten'],
  ] as const) {
    const btn = $('#' + id)
    btn.innerHTML = icon(k)
    btn.title = label
    btn.ariaLabel = label
  }
}
icons()
$('#theme').onclick = () => {
  start.classList.toggle('moon')
  icons()
}
$('#sound').onclick = () => {
  audio(volume ? 0 : 0.46)
  icons()
}
$('#help').onclick = guide
const field = (name: string, label: string, hint: string, complete: string, pw = true) =>
  '<label>' +
  label +
  '<span class="field">' +
  icon(pw ? 'lock' : 'person') +
  '<input autocomplete="' +
  complete +
  '" name="' +
  name +
  '" type="' +
  (pw ? 'password' : 'text') +
  '" required maxlength="' +
  (pw ? 256 : 24) +
  '" placeholder="' +
  hint +
  '">' +
  (pw
    ? '<button type="button" class="reveal" aria-label="Passwort zeigen">' + icon('eye') + '</button>'
    : '') +
  '</span></label>'
const link = (v: string, name: string) =>
  '<button type="button" class="link" data-nav="' + v + '">' + name + '</button>'
const submit = (v: string) => '<button type="submit" class="primary">' + v + icon('arrow') + '</button>'
function view(mode: Mode) {
  err.textContent = ''
  const entry = mode === 'entry',
    reg = mode === 'register',
    change = mode === 'password',
    reset = mode === 'reset'
  if (mode === 'offline') {
    area.innerHTML =
      '<h2>Wartungspause</h2><p>Die Welt ist gerade nicht erreichbar.</p><button class="primary" data-nav="reload">Erneut versuchen</button>'
  } else if (mode === 'play') {
    area.innerHTML =
      '<h2>Willkommen, ' +
      escape(account.name) +
      '</h2>' +
      (account.motd ? '<p class="notice">' + escape(account.motd) + '</p>' : '') +
      '<button class="primary" data-nav="start">Welt betreten ' +
      icon('arrow') +
      '</button><div class="spread">' +
      link('password', 'Passwort ändern') +
      link('logout', 'Abmelden') +
      '</div>'
  } else {
    const forms = entry
      ? field('password', 'Zugangspasswort', 'Passwort eingeben', 'off')
      : (change
          ? field('old', 'Bisheriges Passwort', 'Passwort eingeben', 'current-password')
          : field(
              'name',
              'Benutzername',
              reg ? '3–24 Buchstaben, Ziffern, _ oder -' : 'Dein Name',
              'username',
              false,
            )) +
        (reset
          ? field('code', 'Einmalcode', 'Vom Betreiber', 'one-time-code', false).replace(
              'maxlength="24"',
              'maxlength="48"',
            )
          : '') +
        field(
          'password',
          change || reset ? 'Neues Passwort' : 'Passwort',
          reg || change || reset ? `Mindestens ${minAccountPasswordLength} Zeichen` : 'Dein Passwort',
          reg || change || reset ? 'new-password' : 'current-password',
        )
    area.innerHTML =
      '<form>' +
      forms +
      submit(
        entry ? 'Weiter' : reg ? 'Konto erstellen' : change || reset ? 'Passwort speichern' : 'Anmelden',
      ) +
      '</form>' +
      (entry
        ? ''
        : reg || change || reset
          ? link(change ? 'play' : 'login', 'Zurück')
          : '<div class="spread">' +
            link('register', 'Neu registrieren') +
            link('reset', 'Passwort vergessen?') +
            '</div>')
    document.querySelectorAll<HTMLButtonElement>('.reveal').forEach(
      (b) =>
        (b.onclick = () => {
          const input = b.previousElementSibling as HTMLInputElement
          const on = input.type === 'password'
          input.type = on ? 'text' : 'password'
          b.innerHTML = icon(on ? 'hidden' : 'eye')
          b.ariaLabel = on ? 'Passwort verbergen' : 'Passwort zeigen'
        }),
    )
    $('form').onsubmit = (e) => {
      e.preventDefault()
      const form = e.target as HTMLFormElement
      if (!form.reportValidity() || wait > Date.now()) return
      const b = form.querySelector('button[type=submit]') as HTMLButtonElement
      b.disabled = true
      void api(mode, Object.fromEntries(new FormData(form))).finally(() => {
        b.disabled = wait > Date.now()
      })
    }
  }
  area.querySelectorAll<HTMLElement>('[data-nav]').forEach(
    (n) =>
      (n.onclick = async () => {
        const v = n.dataset.nav!
        if (v === 'reload') location.reload()
        else if (v === 'logout') await api('logout')
        else if (v === 'start') {
          if (!document.createElement('canvas').getContext('webgl2')) {
            err.textContent = 'Aktiviere WebGL 2 und die Grafikbeschleunigung im Browser.'
            return
          }
          audio(volume)
          n.textContent = 'Welt wird geladen …'
          try {
            const game = await import('./play.js')
            await game.play()
            start.hidden = true
          } catch (e) {
            console.error(e)
            view('play')
            err.textContent = 'Laden fehlgeschlagen. Bitte neu laden.'
          }
        } else view(v as Mode)
      }),
  )
}
function status(online: boolean) {
  $('#status').textContent = online ? 'Server online' : 'Server offline'
  $('.online').className = 'online ' + (online ? 'ok' : 'fail')
}
function countdown() {
  const remain = Math.ceil((wait - Date.now()) / 1000)
  const btn = $<HTMLButtonElement>('#formArea [type=submit]')
  if (!btn) return
  btn.disabled = remain > 0
  err.textContent =
    remain > 0
      ? 'Zugang gesperrt. Erneut versuchen in ' +
        Math.floor(remain / 60) +
        ':' +
        String(remain % 60).padStart(2, '0') +
        ' min.'
      : ''
  if (remain > 0) setTimeout(countdown, 500)
}
async function api(path: string, data: Record<string, unknown> = {}) {
  try {
    const res = await fetch('/api/' + path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-R4': '1' },
      body: JSON.stringify({ protocol: PROTOCOL, ...data }),
    })
    const obj = await res.json()
    status(res.status !== 503)
    if (!res.ok) {
      if (res.status === 503) {
        view('offline')
        return
      }
      if (res.status === 401 || path === 'status') view('entry')
      if (obj.wait) {
        wait = Date.now() + obj.wait
        countdown()
      } else err.textContent = obj.error
      return
    }
    account = obj
    if (obj.name && sessionStorage.getItem('r4.rejoin')) {
      sessionStorage.removeItem('r4.rejoin')
      view('play')
      document.querySelector<HTMLElement>('[data-nav=start]')!.click()
      return
    }
    view(obj.name ? 'play' : obj.access ? 'login' : 'entry')
  } catch {
    status(false)
    view('offline')
  }
}
void api('status')
