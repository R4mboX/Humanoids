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

// Keep the last complete frame while the next map is in flight.
function panMap(canvas, data, cells, load, zoom = false) {
  const ctx = canvas.getContext("2d"), frame = document.createElement("canvas")
  frame.width = canvas.width
  frame.height = canvas.height
  const size = frame.width
  const status = document.querySelector("#map-status")
  const snapshot = () => frame.getContext("2d").drawImage(canvas,0,0)
  snapshot()
  let drag, request, timer, x = data.x, z = data.z, step = data.step
  function paint() {
    ctx.clearRect(0,0,size,size)
    const width = size*data.step/step
    const scale = size/(cells*step)
    ctx.drawImage(frame,(size-width)/2+(data.x-x)*scale,(size-width)/2+(data.z-z)*scale,width,width)
  }
  async function update(click) {
    request?.abort()
    const next = new AbortController()
    request = next
    status.textContent = "Karte wird geladen …"
    try {
      const result = await load(Math.round(x),Math.round(z),click,next.signal,step)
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
    step = data.step
    paint()
  }
  canvas.onpointerdown = e => {
    if (drag || e.button !== 0 || !e.isPrimary) return
    editing = true
    request?.abort()
    clearTimeout(timer)
    canvas.setPointerCapture(e.pointerId)
    drag = {id:e.pointerId, left:e.clientX, top:e.clientY, x,z, moved:false}
  }
  canvas.onpointermove = e => {
    if (e.pointerId !== drag?.id) return
    const dx=e.clientX-drag.left, dz=e.clientY-drag.top
    if (Math.hypot(dx,dz)>=5) drag.moved = true
    if (!drag.moved) return
    const scale=cells*step/canvas.getBoundingClientRect().width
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
      const span = cells*step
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
    step=data.step
    paint()
    status.textContent = ""
  }
  if (zoom) canvas.addEventListener("wheel", e => {
    e.preventDefault()
    if (drag || !e.deltaY) return
    const next = Math.max(8,Math.min(256,step*(e.deltaY>0 ? 2 : .5)))
    if (next === step) return
    editing = true
    request?.abort()
    clearTimeout(timer)
    const box = canvas.getBoundingClientRect()
    x += ((e.clientX-box.left)/box.width-.5)*cells*(step-next)
    z += ((e.clientY-box.top)/box.height-.5)*cells*(step-next)
    step = next
    paint()
    status.textContent = "Karte wird geladen …"
    timer = setTimeout(() => update(false),90)
  }, {passive:false})
  return () => {snapshot();paint()}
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
  const sameWorld = () => inputs.elements.preference.value === d.preference &&
    ["seed","scale","sea"].every(k => inputs.elements[k].value !== "" && Number(inputs.elements[k].value) === d[k])
  const valid = () => sameWorld() && Number(inputs.elements.step.value) === d.step
  inputs.onformdata = e => {
    if (sameWorld() && site) {
      e.formData.set("sx",site[0])
      e.formData.set("sz",site[1])
    }
  }
  inputs.oninput = () => {button.disabled = !valid()}
  paintTerrain(canvas,d)
  panMap(canvas,d,129,async (x,z,click,signal) => {
    const params = {x,z,seed:d.seed,scale:d.scale,sea:d.sea,step:d.step,preference:d.preference}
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
        link.classList.toggle("primary",link.dataset.site === d.selected?.xz.join(" / "))
      }
      if (d.selected) {
        document.querySelector("#site-biome").textContent = d.selected.label
        document.querySelector("#site-plot").textContent = d.selected.plot+" × "+d.selected.plot
        document.querySelector("#site-rise").textContent = d.selected.rise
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
  const palette = colors("land", 13)
  d.pixels.forEach(([height, biome], i) => {
    const x = (i%129)*6, y = Math.floor(i/129)*6
    ctx.fillStyle = palette[biome]
    ctx.fillRect(x,y,6,6)
    const slope = height < d.sea ? (height-d.sea)*0.016 : (height-(d.pixels[i-129]?.[0] ?? height))*.06/Math.sqrt(d.step)
    ctx.fillStyle = slope < 0 ? "#0d3440" : "#fffcdb"
    ctx.globalAlpha = Math.min(.38, Math.abs(slope))
    ctx.fillRect(x,y,6,6)
    ctx.globalAlpha = 1
  })
  for (const site of d.selected ? [...d.sites,d.selected] : d.sites) {
    const x = 387 + 6*(site.xz[0]-d.x)/d.step, y = 387 + 6*(site.xz[1]-d.z)/d.step
    const width = site.plot*6/d.step
    if (site === d.selected && width > 28) {
      ctx.strokeStyle = "#123832"
      ctx.lineWidth = 3
      ctx.strokeRect(x-width/2,y-width/2,width,width)
    }
    marker(ctx,x,y,site===d.selected)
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
  paint()
  const form = document.querySelector(".location")
  const rows = document.querySelectorAll(".forecast")
  const refreshFrame = panMap(canvas,d,41,async (x,z,click,signal,step) => {
    const params = {x,z,step}
    const result = await mapData("/wetter/karte",params,signal)
    return () => {
      Object.assign(d,result)
      paint()
      for (const [k,v] of Object.entries(params)) form.elements[k].value = v
      const length = (41*d.step).toLocaleString("de-DE")
      document.querySelector("#span").textContent = length+" × "+length
      rows.forEach((row,i) => {
        const f = d.forecast[i]
        row.querySelector("small").textContent = f.name+" · "+f.trend
        row.querySelector("h3").textContent = f.temp.toFixed(1).replace(".",",")+" °C"
      })
      history.replaceState(null,"","/wetter?"+new URLSearchParams(params))
    }
  },true)
  toggle.onclick = () => {editing=true;heat=!heat;paint();refreshFrame()}
}

function drawMaps() {
  const land=document.querySelector("#land"), sky=document.querySelector("#sky")
  if (land) terrain(land)
  if (sky) weather(sky)
}
drawMaps()

for (const card of document.querySelectorAll(".entry button[aria-haspopup=dialog]")) {
  const dialog = document.getElementById(card.getAttribute("aria-controls"))
  card.addEventListener("click", () => dialog.showModal())
  dialog.addEventListener("close", () => card.focus({preventScroll:true}))
}
