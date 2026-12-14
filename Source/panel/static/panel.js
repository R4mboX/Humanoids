// Refresh pending jobs without discarding selections or partially written forms.
let editing = false
document.addEventListener("input", () => { editing = true })
async function refresh() {
  const working = document.querySelector("progress")
  if (!working && location.pathname !== "/") return
  if (!editing && !document.hidden && !document.activeElement?.matches("input,textarea,select,button,a")) {
    try {
      const response = await fetch(location.href)
      const next = new DOMParser().parseFromString(await response.text(), "text/html")
      if (!editing && response.ok && next.querySelector("main")) {
        for (const tag of ["main", "footer"]) document.querySelector(tag).replaceWith(next.querySelector(tag))
      }
    } catch { /* Retry after a temporary interruption. */ }
  }
  setTimeout(refresh, document.querySelector("progress") ? 1200 : 10000)
}
setTimeout(refresh, document.querySelector("progress") ? 1200 : 10000)
