"""Assemble the private Linux installation and publish its public subset separately."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

SOURCE = Path(__file__).resolve().parents[1]
ASSETS = ("index.js", "index.wasm", "index.pck", "index.icon.png", "index.apple-touch-icon.png",
          "index.audio.position.worklet.js", "index.audio.worklet.js", "start.css", "start.js",
          "manrope.woff2", "manrope-license.txt", "licenses.txt", "title.svg", "light.webp")
BUILD = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+-[a-f0-9]{16}")


def fingerprint(folder):
    digest = hashlib.sha256()
    for name in ASSETS:
        asset = folder / name
        if asset.is_symlink() or not asset.is_file():
            raise SystemExit(f"Webdatei fehlt oder ist verlinkt: {name}")
        digest.update(name.encode())
        with asset.open("rb") as stream:
            digest.update(hashlib.file_digest(stream, "sha256").digest())
    return digest.hexdigest()[:16]


def assemble(args):
    version = (SOURCE / "VERSION").read_text().strip()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or sys.version_info[:2] != (3, 13):
        raise SystemExit("Spielversion oder Python-Version unpassend")
    if version != subprocess.check_output([args.server, "--version"], text=True).strip():
        raise SystemExit("Abweichende Serverversion")
    entry = (args.web / "index.html").read_text()
    if f"<title>Humanoids · {version}</title>" not in entry or (args.web / "parallel.js").exists():
        raise SystemExit("Regulären Webexport ohne Threads für diese Spielversion verwenden")
    draft = None
    if args.desktop:
        import distribution
        entry, draft = distribution.portal(args, entry)
    elif args.rehearsal or args.notes:
        raise SystemExit("Desktop-Pakete fehlen")
    dest = args.target.absolute()
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        raise SystemExit("Release-Ziel belegt")
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        root = Path(tmp) / "installation"
        (root / "bin").mkdir(parents=True)
        shutil.copy2(args.server, root / "bin/humanoids-server")
        shutil.copy2(SOURCE / "VERSION", root)
        (root / "contracts").mkdir()
        for name in ("catalog.json", "protocol.json"):
            shutil.copyfile(SOURCE / "contracts" / name, root / "contracts" / name)
        shutil.copytree(SOURCE / "deploy", root / "deploy")
        shutil.copytree(SOURCE / "panel", root / "panel", ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
        (root / "panel/items").mkdir()
        for item in json.loads((root / "contracts/catalog.json").read_text())["items"]:
            if item["block"]:
                shutil.copyfile(SOURCE / "godot/ui/items" / item["icon"], root / "panel/items" / item["icon"])
        (root / "panel/art").mkdir()
        for name in ("light.webp", "manrope.ttf", "space-grotesk.ttf",
                     "manrope-license.txt", "space-grotesk-license.txt"):
            shutil.copyfile(SOURCE / "godot/ui/art" / name, root / "panel/art" / name)
        subprocess.run([sys.executable, "-m", "pip", "--isolated", "install", "--no-cache-dir",
                        "--no-compile", "--no-index", "--only-binary=:all:", "--require-hashes",
                        "--find-links", args.wheels, "-r", root / "panel/requirements.txt",
                        "--target", root / "python"], check=True)
        shutil.rmtree(root / "python/bin", ignore_errors=True)
        subprocess.run(["/usr/bin/python3", "-BS", "-c", "import panel.app,uvicorn"],
                       env={"PYTHONPATH": str(root / "python")}, cwd=root, check=True)
        build = version + "-" + fingerprint(args.web)
        public = root / "web"
        assets = public / "v" / build
        assets.mkdir(parents=True)
        for name in ASSETS:
            shutil.copyfile(args.web / name, assets / name)
        entry = entry.replace('<html lang="de">', f'<html lang="de" data-build="{build}">')
        entry = entry.replace("<head>", f'<head>\n  <base href="/v/{build}/">')
        (public / "index.html").write_text(entry)
        if draft:
            distribution.finish(root, draft, build)
        root.rename(dest)
    print(f"Humanoids {version} · {dest} · {build}")


def activate(args):
    # Every reference in index.html resolves to a complete immutable set. The
    # only file replaced across all HTTP routes is the one entry document.
    web = args.release / "web"
    html = (web / "index.html").read_text()
    revision = re.search(r'data-build="([^"]+)"', html)
    if not revision or not BUILD.fullmatch(revision[1]) or f'<base href="/v/{revision[1]}/">' not in html:
        raise SystemExit("Unvollständige Startseite")
    build = revision[1]
    src = web / "v" / build
    if build != (args.release / "VERSION").read_text().strip() + "-" + fingerprint(src):
        raise SystemExit("Unvollständiger Webstand")
    public = args.public.absolute()
    versions = public / "v"
    versions.mkdir(parents=True, exist_ok=True)
    assets = versions / build
    entry = public / "index.html"
    with tempfile.TemporaryDirectory(dir=public.parent) as tmp:
        stage = Path(tmp) / build
        if assets.exists():
            if assets.is_symlink() or fingerprint(assets) != fingerprint(src):
                raise SystemExit("Abweichender Inhalt einer vorhandenen Webversion")
        else:
            stage.mkdir()
            for name in ASSETS:
                shutil.copyfile(src / name, stage / name)
            if fingerprint(stage) != fingerprint(src):
                raise SystemExit("Kopie des Webstands unvollständig")
            stage.rename(assets)
        if entry.exists():
            old = re.search(r'data-build="([^"]+)"', entry.read_text())
            if old and BUILD.fullmatch(old[1]) and (versions / old[1]).is_dir():
                os.utime(versions / old[1], follow_symlinks=False)
        new = Path(tmp) / "index.html"
        new.write_text(html)
        new.replace(entry)
    print(f"Startseite verweist auf {build}")
    # Restrict collection to generated asset sets, never arbitrary folders.
    for path in versions.iterdir():
        if (path != assets and BUILD.fullmatch(path.name) and not path.is_symlink() and path.is_dir()
                and time.time() - path.stat().st_mtime > 48 * 3600
                and {p.name for p in path.iterdir()} == set(ASSETS)
                and path.name.endswith("-" + fingerprint(path))):
            shutil.rmtree(path)


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    commands = cli.add_subparsers(required=True)
    build = commands.add_parser("assemble")
    for option in ("web", "server", "wheels", "target"):
        build.add_argument("--" + option, type=Path, required=True)
    for option in ("desktop", "notes", "rehearsal"):
        build.add_argument("--" + option, type=Path)
    build.set_defaults(run=assemble)
    publish = commands.add_parser("activate-web")
    publish.add_argument("release", type=Path)
    publish.add_argument("public", type=Path)
    publish.set_defaults(run=activate)
    arguments = cli.parse_args()
    arguments.run(arguments)
