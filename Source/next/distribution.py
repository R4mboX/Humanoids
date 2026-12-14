"""One private draft binds the Linux installation to the signed desktop assets."""
import hashlib
from html import escape
import json
import tarfile
import zipfile

from desktop import SOURCE, check, identity, sha
from manifest import STABLE, approved


def portal(args, entry):
    from github import verify_source
    folder = args.desktop
    check(args.notes and args.notes.is_file(), "Versionshinweise angeben")
    notes = args.notes.read_text().strip()
    if args.rehearsal:
        plan = json.loads((folder / "release.json").read_text())
        check(plan["trial"], "Getrenntes Probepaket erforderlich")
        check(all(plan[k] == v for k, v in identity(plan["tag"], True).items()), "Abweichender Probestand")
    else:
        plan = verify_source(folder)
    files = approved(folder, notes, rehearsal=args.rehearsal)
    doc = json.loads((folder / STABLE).read_bytes())
    version = doc["version"]
    page = (SOURCE / "next/web/arrival.html").read_text().replace("@VERSION@", version)
    pck = sha(args.web / "index.pck")
    for item in doc["assets"]:
        platform = item["platform"]
        path = folder / item["url"].rsplit("/", 1)[1]
        if item["kind"] == "starter":
            size = f'{item["size"] / 1024**2:.1f} MiB'.replace(".", ",")
            page = page.replace(f"@{platform.upper()}_URL@", escape(item["url"], quote=True))
            page = page.replace(f"@{platform.upper()}_SIZE@", size)
            continue
        if platform == "windows":
            with zipfile.ZipFile(path) as archive:
                payload = archive.read("R4Craft.pck")
                meta = archive.read("build.json")
        else:
            with tarfile.open(path) as archive:
                payload = archive.extractfile("R4Craft.pck").read()
                meta = archive.extractfile("build.json").read()
        check(hashlib.sha256(payload).hexdigest() == pck, "Web- und Desktop-Spieldaten unterscheiden sich")
        check(json.loads(meta) == {**identity(plan["tag"], plan["trial"]), "platform": platform},
              "Abweichende Desktop-Metadaten")
    check(entry.count("<!-- DESKTOP -->") == 1 and "@" not in page, "Startseite unvollständig")
    # Keep the landing page accessible without JavaScript. Only the game
    # itself needs the loading panel, which start.js unhides on request.
    entry = entry.replace("<!-- DESKTOP -->", page).replace("<main>", "<main hidden>")
    draft = {k: plan[k] for k in ("version", "tag", "commit", "trial", "protocols", "catalog")}
    draft["github"] = {p.name: sha(p) for p in files}
    draft["pck"] = pck
    return entry, draft


def finish(root, draft, build):
    draft["web"] = build
    draft["installation"] = {str(f.relative_to(root)): sha(f) for f in sorted(root.rglob("*")) if f.is_file()}
    (root / "release-draft.json").write_text(json.dumps(draft, indent=2) + "\n")


def verify(release, desktop):
    draft = json.loads((release / "release-draft.json").read_text())
    plan = json.loads((desktop / "release.json").read_text())
    for name in ("commit", "tag", "trial", "version"):
        check(draft[name] == plan[name], "Abweichender Entwurf")
    check(set(draft["github"]) == {a["file"] for a in plan["assets"]} | {STABLE, "r4craft-stable.sig"},
          "Downloadliste im Entwurf weicht ab")
    check({"VERSION", "web/index.html", "bin/r4craft-server", "panel/app.py"}.issubset(draft["installation"]),
          "Unvollständige Installation im Entwurf")
    for folder, key in [(release, "installation"), (desktop, "github")]:
        for filename, digest in draft[key].items():
            file = folder / filename
            check(file.resolve().is_relative_to(folder.resolve()) and file.is_file() and not file.is_symlink()
                  and sha(file) == digest, f"Prüfsumme im Entwurf weicht ab: {filename}")
    return draft
