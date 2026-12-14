import asyncio
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, PlainTextResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates

from . import actions, control

ROOT = Path(__file__).resolve().parent
VERSION = (ROOT.parent / "VERSION").read_text().strip()
ART = ROOT / "art" if (ROOT / "art").is_dir() else ROOT.parent / "godot/ui/art"
BERLIN = ZoneInfo("Europe/Berlin")
pages = Jinja2Templates(directory=ROOT / "templates")
pages.env.globals.update(version=VERSION, labels=actions.LABELS, states=actions.STATES,
                         fields=actions.FIELDS)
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
    return render(request, template + ".html", **await overview(request))


@app.post("/pruefen")
async def review(request: Request):
    try:
        data = await actions.form(request)
        action = actions.parse(data)
        page = data.get("page", "/")
        token = actions.sign(request, action, page)
    except (ValueError, KeyError):
        return render(request, "error.html", 400, message="Bitte prüfe die Eingaben.")
    return render(request, "confirm.html", action=action, page=page, token=token)


@app.post("/ausfuehren")
async def execute(request: Request):
    try:
        data = await actions.form(request)
        page, job = actions.verify(request, data["token"])
    except (ValueError, KeyError):
        return render(request, "error.html", 400, message="Bitte den Auftrag erneut prüfen und bestätigen.")
    try:
        await control.call(request, "jobs", job)
    except control.Unavailable as error:
        return render(request, "error.html", 503, message=str(error))
    return RedirectResponse(f"{page}?auftrag={job['id']}", status_code=303)
