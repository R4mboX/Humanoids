import asyncio
import math
import secrets
import uuid
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, PlainTextResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates

from . import actions, control, catalog

ROOT = Path(__file__).resolve().parent
VERSION = (ROOT.parent / "VERSION").read_text().strip()
ART = ROOT / "art" if (ROOT / "art").is_dir() else ROOT.parent / "godot/ui/art"
ITEMS = ROOT / "items" if (ROOT / "items").is_dir() else ROOT.parent / "godot/ui/items"
CATALOG = catalog.load_catalog()
BERLIN = ZoneInfo("Europe/Berlin")
pages = Jinja2Templates(directory=ROOT / "templates")
pages.env.globals.update(version=VERSION, labels=actions.LABELS, states=actions.STATES,
                         fields=actions.FIELDS, biomes=CATALOG["biomes"])
pages.env.filters.update(
    stamp=lambda ms: datetime.fromtimestamp(ms / 1000, BERLIN).strftime("%d.%m. %H:%M:%S"),
    duration=lambda t: f"{t // 3600} h {t % 3600 // 60:02d} min" if t >= 3600 else f"{t // 60} min {t % 60:02d} s",
    decimal=lambda x: f"{x:.1f}".replace(".", ","),
)


@asynccontextmanager
async def lifespan(app):
    async with control.client() as connection:
        app.state.control = connection
        yield


app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
app.mount("/static", StaticFiles(directory=ROOT / "static"))


@app.middleware("http")
async def restrict(request: Request, call_next):
    if not control.permitted(request):
        return PlainTextResponse("Zugriff verweigert.", status_code=403)
    response = await call_next(request)
    response.headers.update({
        "Content-Security-Policy": "default-src 'self'; base-uri 'none'; frame-ancestors 'none'; object-src 'none'; form-action 'self'",
        "X-Content-Type-Options": "nosniff", "Referrer-Policy": "same-origin",
        "Cache-Control": "no-store" if not request.url.path.startswith(("/art/", "/static/")) else "no-cache",
    })
    return response


@app.get("/art/{name}")
async def art(name: str):
    if name not in ("light.webp", "manrope.ttf", "space-grotesk.ttf"):
        return PlainTextResponse("Unbekannt", 404)
    return FileResponse(ART / name)


@app.get("/art/items/{block_id}")
@app.get("/art/blocks/{block_id}")
async def block_icon(block_id: int):
    item = CATALOG["items"].get(block_id)
    if not item:
        return PlainTextResponse("Unbekannt", 404)
    return FileResponse(ITEMS / item["icon"])


def render(request, template, code=200, **values):
    return pages.TemplateResponse(request, template, values, status_code=code)


async def overview(request):
    log, game = await asyncio.gather(control.call(request, "jobs"), control.call(request, "status"),
                                     return_exceptions=True)
    jobs = log.get("jobs", []) if isinstance(log, dict) else []
    selected = request.query_params.get("auftrag")
    return dict(control=log if isinstance(log, dict) else None,
                game=game if isinstance(game, dict) else None,
                problem=str(game) if isinstance(game, Exception) else None,
                jobs=jobs, active=[j for j in jobs if j["state"] in ("queued", "running")],
                latest=next((j for j in jobs if j["state"] == "error"), None),
                selected=next((j for j in jobs if j["id"] == selected), None),
                updated=datetime.now(BERLIN).strftime("%H:%M:%S"))


@app.get("/")
@app.get("/spieler")
@app.get("/protokoll")
async def dashboard(request: Request):
    template = {"/": "status", "/spieler": "players", "/protokoll": "log"}[request.url.path]
    info = await overview(request)
    if template == "log":
        filters = {"alle": "Alle", "verwaltung": "Verwaltung", "spieler": "Spieler"}
        category = request.query_params.get("filter", "alle")
        if category not in filters:
            category = "alle"
        entries = [] if category == "spieler" else info["jobs"].copy()
        if category != "verwaltung":
            try:
                result = await control.call(request, "query", {"op": "player_events"})
                entries.extend(result["events"])
            except control.Unavailable as error:
                info["problem"] = str(error)
        entries.sort(key=lambda item: item["created"], reverse=True)
        info.update(entries=entries, category=category, filters=filters)
    return render(request, template + ".html", **info)


@app.post("/pruefen")
async def review(request: Request):
    try:
        data = await actions.form(request)
        action = actions.parse(data)
        page = data.get("page", "/")
        token = actions.sign(request, action, page)
        modes = []
        if "current" in action or action["op"] == "climate":
            status = await control.call(request, "status")
            current = status["map"] or {"id": None, "name": ""}
            if "current" in action and any(action["current"][k] != current[k] for k in ("id", "name")):
                return render(request, "error.html", 409, message="Name oder ID passen nicht zur aktiven Welt.")
            modes = status["modes"]
            if "mode" in action and not 0 <= action["mode"] < len(modes):
                raise ValueError
    except control.Unavailable as error:
        return render(request, "error.html", 503, message=str(error))
    except (ValueError, KeyError):
        return render(request, "error.html", 400, message="Bitte prüfe die Eingaben.")
    return render(request, "confirm.html", action=action, page=page, token=token, modes=modes)


@app.post("/ausfuehren")
async def execute(request: Request):
    try:
        data = await actions.form(request)
        page, job = actions.verify(request, data["token"])
    except (ValueError, KeyError):
        return render(request, "error.html", 400, message="Bitte den Auftrag erneut prüfen und bestätigen.")
    return await submit_job(request, job, f"{page}?auftrag={job['id']}")


async def submit_job(request, job, redirect):
    try:
        await control.call(request, "jobs", job)
    except control.Unavailable as error:
        return render(request, "error.html", 503, message=str(error))
    return RedirectResponse(redirect, status_code=303)


def parameters(request, world):
    q = request.query_params
    seed = int(q.get("seed", world.get("seed", 13)))
    step = int(q.get("step", 8))
    preference = q.get("preference", "plain")
    scale = float(q.get("scale", world.get("scale", 1)))
    sea = int(q.get("sea", world.get("sea", 28)))
    if not (-2**31 <= seed < 2**31 and step in (1, 2, 4, 8, 16, 32)
            and 0.7 <= scale <= 2 and 21 <= sea <= 36 and preference in ("nearby", "plain")):
        raise ValueError
    point = [int(q["sx"]), int(q["sz"])] if "sx" in q and "sz" in q else None
    return dict(seed=seed, scale=scale, sea=sea, step=step, x=int(q.get("x", 0)),
                z=int(q.get("z", 0)), site=point, op="preview", nearby=preference == "nearby",
                center="x" not in q and "z" not in q)


async def terrain_preview(request, args):
    preview = await control.call(request, "query", args)
    preview["has_plain"] = any(item["plain"] for item in preview["sites"])
    preview["preference"] = "nearby" if preview["nearby"] else "plain"
    for item in preview["sites"] + ([preview["selected"]] if preview["selected"] else []):
        item["xz"] = [math.floor(item["spawn"][i]) for i in (0, 2)]
        item["label"] = CATALOG["biomes"][item["biome"]]
    return preview


@app.get("/welten/karte")
async def terrain_map(request: Request):
    try:
        return await terrain_preview(request, parameters(request, {}))
    except ValueError:
        return PlainTextResponse("Ungültige Kartenwerte.", 400)
    except control.Unavailable as error:
        return PlainTextResponse(str(error), 503)


@app.get("/welten")
async def worlds(request: Request):
    info = await overview(request)
    game = info["game"]
    if not game:
        return render(request, "worlds.html", **info)
    current = game["map"]
    rebuild = request.query_params.get("neu")
    if rebuild is not None and (not current or rebuild != current["id"]):
        return render(request, "error.html", 409, message="Die aktive Welt hat sich geändert.")
    if "zufall" in request.query_params or (rebuild and "seed" not in request.query_params):
        seed = secrets.randbelow(2**32) - 2**31
        if current and seed == current["seed"]:
            seed ^= 1
        suffix = f"&neu={rebuild}" if rebuild else ""
        if request.query_params.get("preference") == "nearby":
            suffix += "&preference=nearby"
        return RedirectResponse(f"/welten?seed={seed}{suffix}#vorschau", 303)
    try:
        args = parameters(request, current or {})
        if rebuild:
            if args["seed"] == current["seed"]:
                raise ValueError
            args.update(scale=current["scale"], sea=current["sea"])
        preview, maps, snapshots = await asyncio.gather(
            terrain_preview(request, args), control.call(request, "query", {"op": "worlds"}),
            control.call(request, "query", {"op": "backups"}))
    except ValueError:
        return render(request, "error.html", 400, message="Die Kartenwerte sind ungültig.")
    except control.Unavailable as error:
        return render(request, "error.html", 503, message=str(error))
    return render(request, "worlds.html", **info, rebuild=rebuild, preview=preview, maps=maps["worlds"],
                  backups=snapshots["backups"], kinds={"pre": "Vor Wechsel", "manual": "Manuell", "auto": "Automatisch"})


async def weather_chart(request, origin):
    q = request.query_params
    x = int(q.get("x", math.floor(origin[0])))
    z = int(q.get("z", math.floor(origin[2])))
    step = int(q.get("step", 64))
    if max(abs(x), abs(z)) > 10000000 or step not in (8, 16, 32, 64, 128, 256):
        raise ValueError
    return await control.call(request, "query", dict(op="chart", x=x, z=z, step=step))


@app.get("/wetter/karte")
async def weather_map(request: Request):
    try:
        return await weather_chart(request, (0, 0, 0))
    except ValueError:
        return PlainTextResponse("Ungültige Kartenwerte.", 400)
    except control.Unavailable as error:
        return PlainTextResponse(str(error), 503)


@app.get("/wetter")
async def weather(request: Request):
    info = await overview(request)
    game = info["game"]
    chart = None
    if game and game["map"]:
        origin = game["map"]["spawn"]
        try:
            chart = await weather_chart(request, origin)
        except ValueError:
            return render(request, "error.html", 400, message="Bitte Koordinaten und Zoomstufe prüfen.")
        except control.Unavailable as error:
            return render(request, "error.html", 503, message=str(error))
    return render(request, "weather.html", **info, chart=chart, weather_id=uuid.uuid4(),
                  speeds=actions.WEATHER_SPEEDS, now=datetime.now(BERLIN).strftime("%H:%M"))


@app.post("/wetter")
async def change_weather(request: Request):
    try:
        data = await actions.form(request)
        job_id = str(uuid.UUID(data["id"]))
        action = actions.climate(data)
        status = await control.call(request, "status")
        if not 0 <= action["mode"] < len(status["modes"]):
            raise ValueError
    except control.Unavailable as error:
        return render(request, "error.html", 503, message=str(error))
    except (ValueError, KeyError):
        return render(request, "error.html", 400, message="Bitte Wetterart und Tempo prüfen.")
    # Keep the location and zoom set by the weather map.
    return await submit_job(request, {"id": job_id, "action": action}, request.url.include_query_params(auftrag=job_id))


@app.get("/katalog")
async def reference(request: Request, q: str = ""):
    query = q.strip().casefold()
    matches = [b for b in CATALOG["items"].values() if query in b["name"].casefold() or query == str(b["id"])]
    return render(request, "catalog.html", catalog=CATALOG, entries=matches, q=q)
