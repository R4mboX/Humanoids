"""Parse panel actions and sign commands that require confirmation."""
import base64
import hashlib
import hmac
import json
import secrets
import time
import uuid
from urllib.parse import parse_qsl

KEY = secrets.token_bytes(32)
WEATHER_SPEEDS = (0, 1, 5, 20, 60)
LABELS = {
    "start": "Spiel starten", "restart": "Neu starten", "stop": "Spiel stoppen", "save": "Speichern",
    "message": "Nachricht senden", "motd": "Begrüßung ändern", "recall": "Zum Einstieg holen",
    "backup": "Sicherung anlegen", "create": "Neue Welt anlegen", "switch": "Welt laden",
    "unload": "Welt entladen",
    "delete": "Aktive Welt löschen", "restore": "Welt wiederherstellen",
    "climate": "Wetter ändern", "offset": "Spielzeit verschieben",
    "kick": "Verbindung trennen", "ban": "Sperren", "unban": "Entsperren",
}
STATES = {"queued": "Vorgemerkt", "running": "Läuft", "done": "Erledigt", "error": "Fehler"}
FIELDS = {"generator": "Generatorversion", "seed": "Seed", "scale": "Maßstab", "sea": "Meeresspiegel", "site": "Einstieg X / Z",
          "id": "Ziel-ID", "minutes": "Versatz in Minuten", "mode": "Wetter", "speed": "Tempo",
          "name": "Spieler", "text": "Text", "reason": "Grund", "hours": "Dauer in Stunden"}


async def form(request):
    if request.headers.get("content-type", "").split(";")[0] != "application/x-www-form-urlencoded":
        raise ValueError
    body = bytearray()
    async for chunk in request.stream():
        if len(body) + len(chunk) > 16384:
            raise ValueError
        body.extend(chunk)
    pairs = parse_qsl(body.decode(), keep_blank_values=True, strict_parsing=True, max_num_fields=24)
    if len(dict(pairs)) != len(pairs):
        raise ValueError
    return dict(pairs)


def climate(fields):
    mode, speed = int(fields["mode"]), int(fields["speed"])
    if speed not in WEATHER_SPEEDS:
        raise ValueError
    return {"op": "climate", "mode": mode, "speed": speed}


def parse(fields):
    op = fields["op"]
    if op not in LABELS:
        raise ValueError
    action = {"op": op}
    if op in ("message", "motd"):
        text = fields["text"].strip()
        if len(text.encode("utf-16-le")) > 480 or (not text and op == "message"):
            raise ValueError
        action["text"] = text
    if op in ("message", "recall", "kick", "ban", "unban"):
        name = fields["name"].strip()
        if len(name) > 48 or (not name and op != "message"):
            raise ValueError
        action["name"] = name or None
    if op == "ban":
        action.update(hours=int(fields["hours"]), reason=fields["reason"].strip())
        if not 1 <= action["hours"] <= 87600 or len(action["reason"]) > 200:
            raise ValueError
    if op == "climate":
        return climate(fields)
    if op == "offset":
        action.update(minutes=int(fields["minutes"]))
    if op in ("switch", "unload", "create", "delete", "restore"):
        old = fields["current"]
        action["current"] = {"name": fields["confirm"], "id": str(uuid.UUID(old)) if old else None}
        if op == "create":
            action.update(name=fields["name"].strip(), seed=int(fields["seed"]), generator=int(fields["generator"]),
                          scale=float(fields["scale"]), sea=int(fields["sea"]),
                          site=[int(fields["sx"]), int(fields["sz"])])
            if not action["name"] or not 0.7 <= action["scale"] <= 2:
                raise ValueError
        if op in ("restore", "switch"):
            action["id"] = str(uuid.UUID(fields["id"]))
    return action


def sign(request, action, page):
    if page not in ("/", "/spieler", "/welten", "/wetter"):
        raise ValueError
    body = json.dumps([request.client.host, int(time.time()) + 300, page,
                       {"id": str(uuid.uuid4()), "action": action}], ensure_ascii=False).encode()
    return base64.urlsafe_b64encode(hmac.digest(KEY, body, hashlib.sha256) + body).decode()


def verify(request, token):
    raw = base64.b64decode(token, altchars=b"-_", validate=True)
    if not hmac.compare_digest(raw[:32], hmac.digest(KEY, raw[32:], hashlib.sha256)):
        raise ValueError
    peer, expires, page, job = json.loads(raw[32:])
    if peer != request.client.host or time.time() > expires:
        raise ValueError
    return page, job
