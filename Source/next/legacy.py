"""Compatibility channel for launchers through 1.0.2, including skipped updates."""
import copy
import json
from pathlib import Path
from desktop import check, sha

STABLE = "r4craft-stable.json"
BASE = "https://github.com/R4mboX/r4craft-web/releases"


def aliases(message):
    # Old launchers only accept these exact paths. The newer launcher is
    # mandatory, so they offer its starter instead of unpacking the game.
    check(message["channel"] == "stable" and tuple(map(int, message["min_launcher"].split("."))) > (1, 0, 2),
          "Neue Startpakete erfordern einen neuen Launcher")
    old = copy.deepcopy(message)
    for entry in old["assets"]:
        name = entry["url"].rsplit("/", 1)[1]
        check(name.startswith("Humanoids-"), "Humanoids-Paket fehlt")
        name = "R4Craft-" + name.removeprefix("Humanoids-")
        entry["url"] = f"{BASE}/download/v{message['version']}/{name}"
    return old


def materialize(folder, message, *, create=False):
    old = aliases(message)
    files = []
    for src, dst in zip(message["assets"], old["assets"], strict=True):
        original = folder / src["url"].rsplit("/", 1)[1]
        target = folder / dst["url"].rsplit("/", 1)[1]
        if create and not target.exists():
            target.hardlink_to(original)
        check(target.is_file() and not target.is_symlink() and sha(target) == src["sha256"],
              "Abweichendes Übergangspaket")
        files.append(target)
    doc = folder / STABLE
    raw = json.dumps(old, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()
    if create and not doc.exists():
        with doc.open("xb") as f:
            f.write(raw)
    check(doc.is_file() and not doc.is_symlink() and doc.read_bytes() == raw, "Abweichender Übergangskanal")
    return [*files, doc, doc.with_suffix(".sig")]


def names(plan):
    return {"R4Craft-" + a["file"].removeprefix("Humanoids-") for a in plan["assets"]} | {
        STABLE, Path(STABLE).with_suffix(".sig").name}
