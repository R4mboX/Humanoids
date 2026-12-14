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
        drawMaps()
      }
    } catch { /* Retry after a temporary interruption. */ }
  }
  setTimeout(refresh, document.querySelector("progress") ? 1200 : 10000)
}
setTimeout(refresh, document.querySelector("progress") ? 1200 : 10000)

function colors(prefix, count) {
  return Array.from({length: count}, (_, i) => {
    const key = document.querySelector("." + prefix + i)
    return key ? getComputedStyle(key).getPropertyValue("--swatch").trim() : "#9faea2"
  })
}

function marker(ctx, x, y, selected) {
  ctx.beginPath()
  ctx.arc(x, y, selected ? 11 : 7, 0, Math.PI * 2)
  ctx.strokeStyle = "#123832"
  ctx.lineWidth = 5
  ctx.stroke()
  ctx.fillStyle = selected ? "#ffac54" : "white"
  ctx.fill()
}

function move(canvas, data, step) {
  let start
  canvas.onpointerdown = event => {
    start = [event.clientX, event.clientY]
    canvas.setPointerCapture(event.pointerId)
  }
  canvas.onpointerup = event => {
    if (!start) return
    const box = canvas.getBoundingClientRect()
    const dx = event.clientX - start[0], dz = event.clientY - start[1]
    const drag = Math.hypot(dx, dz) >= 5
    const cells = step === 64 ? 41 : 129
    const x = data.x + Math.round((drag ? -dx : event.clientX - box.left - box.width/2) * cells / box.width) * step
    const z = data.z + Math.round((drag ? -dz : event.clientY - box.top - box.height/2) * cells / box.height) * step
    const params = new URLSearchParams({x,z})
    if (canvas.id === "land") {
      for (const k of ["seed", "scale", "sea", "step"]) params.set(k, data[k])
      const place = drag ? data.selected?.xz : [x,z]
      if (place) {params.set("sx", place[0]); params.set("sz", place[1])}
    }
    location.search = params.toString()
  }
  canvas.onpointercancel = () => {start = null}
}

// Keep the last complete frame while the next map is in flight.
function panMap(canvas, data, span, load) {
  const ctx = canvas.getContext("2d"), frame = document.createElement("canvas")
  frame.width = canvas.width
  frame.height = canvas.height
  const size = frame.width
  const status = document.querySelector("#map-status")
  const snapshot = () => frame.getContext("2d").drawImage(canvas,0,0)
  snapshot()
  let drag, request, x = data.x, z = data.z
  function paint() {
    ctx.clearRect(0,0,size,size)
    ctx.drawImage(frame,(data.x-x)*size/span,(data.z-z)*size/span)
  }
  async function update(click) {
    request?.abort()
    const next = new AbortController()
    request = next
    status.textContent = "Karte wird geladen …"
    try {
      const result = await load(Math.round(x),Math.round(z),click,next.signal)
      if (next.signal.aborted) return
      result()
      snapshot()
      status.textContent = ""
    } catch (error) {
      if (next.signal.aborted) return
      status.textContent = "Ausschnitt konnte nicht geladen werden."
    }
    x = data.x
    z = data.z
    paint()
  }
  canvas.onpointerdown = e => {
    if (drag || e.button !== 0 || !e.isPrimary) return
    editing = true
    request?.abort()
    canvas.setPointerCapture(e.pointerId)
    drag = {id:e.pointerId, left:e.clientX, top:e.clientY, x,z, moved:false}
  }
  canvas.onpointermove = e => {
    if (e.pointerId !== drag?.id) return
    const dx=e.clientX-drag.left, dz=e.clientY-drag.top
    if (Math.hypot(dx,dz)>=5) drag.moved = true
    if (!drag.moved) return
    const scale=span/canvas.getBoundingClientRect().width
    x=drag.x-dx*scale
    z=drag.z-dz*scale
    paint()
  }
  canvas.onpointerup = e => {
    if (e.pointerId !== drag?.id) return
    canvas.onpointermove(e)
    const click = !drag.moved
    drag = null
    if (click) {
      const box = canvas.getBoundingClientRect()
      x += ((e.clientX-box.left)/box.width-.5)*span
      z += ((e.clientY-box.top)/box.height-.5)*span
    }
    update(click)
  }
  canvas.onpointercancel = canvas.onlostpointercapture = e => {
    if (e.pointerId !== drag?.id) return
    drag = null
    x=data.x
    z=data.z
    paint()
    status.textContent = ""
  }
}

async function mapData(path, params, signal) {
  const response = await fetch(path+"?"+new URLSearchParams(params), {signal})
  if (!response.ok) throw new Error("Kartenabfrage fehlgeschlagen")
  return response.json()
}

function terrain(canvas) {
  const d = JSON.parse(canvas.dataset.terrain)
  const form = document.querySelector("#create")
  const inputs = document.querySelector(".params")
  const button = form.querySelector("button")
  let site = d.selected?.xz
  const query = new URLSearchParams(location.search)
  if (!site && query.has('sx') && query.has('sz')) site = [query.get('sx'),query.get('sz')]
  const valid = () => ["seed","scale","sea","step"].every(k => inputs.elements[k].value !== "" && Number(inputs.elements[k].value) === d[k])
  inputs.oninput = () => {button.disabled = !valid()}
  paintTerrain(canvas,d)
  panMap(canvas,d,129*d.step,async (x,z,click,signal) => {
    const params = {x,z,seed:d.seed,scale:d.scale,sea:d.sea,step:d.step}
    const selected = click ? [x,z] : site
    if (selected) [params.sx,params.sz] = selected
    const result = await mapData("/welten/karte",params,signal)
    return () => {
      Object.assign(d,result)
      site = selected
      paintTerrain(canvas,d)
      document.querySelector("#center").textContent = x+" / "+z
      document.querySelector("#site").hidden = !d.selected
      document.querySelector("#unsuitable").hidden = !!d.selected
      for (const link of document.querySelectorAll(".sites a")) {
        link.classList.toggle("primary",link.textContent === d.selected?.xz.join(" / "))
      }
      if (d.selected) {
        for (const field of ["wood","berries","water","spawn"]) {
          const id = field === "spawn" ? "#spawn" : "#site-"+field
          document.querySelector(id).textContent = d.selected[field].join(" / ")
        }
        ;[form.elements.sx.value, form.elements.sz.value] = d.selected.xz
      }
      const url = new URL(location.href)
      for (const [k,v] of Object.entries(params)) url.searchParams.set(k,v)
      history.replaceState(null,"",url)
    }
  })
  form.onsubmit = () => valid() && !!d.selected && !document.querySelector("#map-status").textContent
}

function paintTerrain(canvas,d) {
  const ctx = canvas.getContext("2d")
  const palette = colors("land", 11)
  d.pixels.forEach(([height, biome, type], i) => {
    const x = (i%129)*6, y = Math.floor(i/129)*6
    ctx.fillStyle = palette[type === 1 && height > d.sea ? 4 : biome]
    ctx.fillRect(x,y,6,6)
    const slope = height < d.sea ? (height-d.sea)*0.024 : (height-(d.pixels[i-129]?.[0] ?? height))*.05
    ctx.fillStyle = slope < 0 ? "#0d3440" : "#fffcdb"
    ctx.globalAlpha = Math.min(.38, Math.abs(slope))
    ctx.fillRect(x,y,6,6)
    ctx.globalAlpha = 1
  })
  for (const site of d.selected ? [...d.sites,d.selected] : d.sites) {
    marker(ctx, 387 + 6*(site.xz[0]-d.x)/d.step, 387 + 6*(site.xz[1]-d.z)/d.step, site===d.selected)
  }
}

function weather(canvas) {
  const d = JSON.parse(canvas.dataset.weather), ctx = canvas.getContext("2d")
  const palette = colors("sky",11), toggle = document.querySelector("#layer")
  let heat = false
  function paint() {
    d.cells.forEach(([mode,temp],i) => {
      ctx.fillStyle = heat ? `hsl(${Math.min(255,Math.max(0,164-temp*5))} 70% 72%)` : palette[mode]
      ctx.fillRect(i%41*20,Math.floor(i/41)*20,20,20)
    })
    d.cells.forEach(([, ,dx,dz],i) => {
      const col=i%41, row=Math.floor(i/41)
      if (col%4!==2 || row%4!==2 || !Math.hypot(dx,dz)) return
      ctx.save()
      ctx.translate(col*20+10,row*20+10)
      ctx.rotate(Math.atan2(dz,dx))
      ctx.lineWidth = 3
      ctx.strokeStyle = "#173c3d"
      ctx.beginPath()
      ctx.moveTo(-14,0);ctx.lineTo(14,0)
      ctx.moveTo(6,-7);ctx.lineTo(14,0);ctx.lineTo(6,7)
      ctx.stroke()
      ctx.restore()
    })
    marker(ctx,410,410,true)
    toggle.textContent = heat ? "Wetterfronten" : "Temperatur"
    document.querySelector("#fronts").hidden = heat
    document.querySelector("#temperature").hidden = !heat
  }
  toggle.onclick = () => {heat=!heat;paint()}
  paint()
  move(canvas,d,64)
}

function drawMaps() {
  const land=document.querySelector("#land"), sky=document.querySelector("#sky")
  if (land) terrain(land)
  if (sky) weather(sky)
}
drawMaps()
