// The exporter prepends the engine configurations. Load only one JS/WASM pair.
const canvas = document.querySelector('canvas')
const overlay = document.querySelector('main')
const progress = document.querySelector('progress')
const retry = overlay.querySelector('button')
const message = document.querySelector('#message')
let lost = false

function notice(text, desktop = false) {
  overlay.hidden = false
  message.textContent = text
  progress.hidden = true
  retry.hidden = false
  overlay.querySelector('a').hidden = !desktop
}
retry.addEventListener('click', () => location.reload())
canvas.addEventListener('webglcontextlost', (event) => {
  event.preventDefault()
  lost = true
  if (document.pointerLockElement) document.exitPointerLock()
  notice('Die Grafikverbindung ist verloren gegangen. Lade das Spiel neu, um wieder einzusteigen.')
})
canvas.addEventListener('webglcontextrestored', () => {
  notice('Die Grafik ist wieder verfügbar. Lade das Spiel neu, um die Welt erneut zu betreten.')
})
document.addEventListener('visibilitychange', () => {
  if (document.hidden && document.pointerLockElement) document.exitPointerLock()
  if (!document.hidden && !lost && overlay.hidden && (!arrival || arrival.hidden)) {
    canvas.focus()
    window.dispatchEvent(new Event('resize'))
  }
})

function canUseThreads() {
  if (!window.crossOriginIsolated || typeof SharedArrayBuffer !== 'function' || typeof Worker !== 'function') return false
  try {
    return new WebAssembly.Memory({ initial: 1, maximum: 1, shared: true }).buffer instanceof SharedArrayBuffer
  } catch {
    return false
  }
}

async function start() {
  if (typeof WebAssembly !== 'object' || !document.createElement('canvas').getContext('webgl2')) {
    notice('Der Browser braucht WebGL 2 und WebAssembly. Prüfe die Grafikbeschleunigung oder nutze die Desktop-Version.', true)
    return
  }
  const config = variants.parallel && canUseThreads() ? variants.parallel : variants.index
  const script = document.createElement('script')
  script.src = config.executable + '.js'
  await new Promise((resolve, reject) => {
    script.onload = resolve
    script.onerror = reject
    document.head.appendChild(script)
  })
  const missing = Engine.getMissingFeatures({ threads: config === variants.parallel })
  if (missing.length) {
    notice('Diesem Browser fehlt die Unterstützung für ' + missing.join(', ') + '. Versuche die Desktop-Version.', true)
    return
  }
  const engine = new Engine(config)
  await engine.startGame({
    canvas,
    onProgress(current, total) {
      if (total > 0) {
        progress.max = total
        progress.value = current
      }
    },
  })
  if (!lost) overlay.hidden = true
}
// Only carry the join intent across sites, never an account or a session.
window.humanoidsJoin = location.hash === '#beitreten'
function enter() {
  if (arrival) {
    arrival.hidden = true
    history.replaceState(null, '', '/?spielen')
  }
  overlay.hidden = false
  start().catch((error) => {
    console.error(error)
    if (!lost) notice('Humanoids konnte nicht starten. Prüfe deine Verbindung und versuche es erneut.', true)
  })
}
const arrival = document.querySelector('#arrival')
if (arrival && !new URLSearchParams(location.search).has('spielen')) {
  overlay.hidden = true
  canvas.tabIndex = -1
  arrival.querySelector('#play').addEventListener('click', () => {
    canvas.tabIndex = 0
    enter()
  }, { once: true })
} else enter()

// An old tab may finish its download or keep playing until the user reloads.
// Compare the entry document, even while the game server is stopped.
const update = document.querySelector('#update')
const build = document.documentElement.dataset.build
if (build) {
  let checking = false
  async function checkVersion() {
    if (checking || document.hidden || !update.hidden) return
    checking = true
    try {
      const current = await fetch('/', { cache: 'no-store', signal: AbortSignal.timeout(6000) })
      const revision = current.ok && (await current.text()).match(/<html [^>]*data-build="([^"]+)"/)
      if (revision && revision[1] !== build) update.hidden = false
    } catch { /* Offline tabs retry on focus or at the next interval. */ }
    finally { checking = false }
  }
  update.querySelector('button').addEventListener('click', () => location.reload())
  document.addEventListener('visibilitychange', checkVersion)
  window.addEventListener('pageshow', checkVersion)
  setInterval(checkVersion, 90000)
}
