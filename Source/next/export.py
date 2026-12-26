"""Export only the client project into the local build directory."""

import argparse
import filecmp
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

SOURCE = Path(__file__).resolve().parents[1]
BUILD = SOURCE.parent / "Temp" / "v04" / "build"
ENGINE = os.environ.get("GODOT", "godot")
PRESETS = {"Web": "index.html", "Linux": "Humanoids.x86_64", "Windows": "Humanoids.exe"}


def godot(command, *args):
    # The editor can exit successfully after printing a script compile error.
    # Do not replace a working export with an incomplete pack.
    result = subprocess.run([*command, *args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, errors="replace")
    print(result.stdout, end="")
    result.check_returncode()
    if any(marker in result.stdout for marker in ("SCRIPT ERROR:", "ERROR: Failed to load script")):
        raise SystemExit("Godot konnte ein Clientskript nicht laden.")


def notices(path):
    # Read the engine's own notices outside the game project. Running autoloads
    # here would require an editor import in the source checkout.
    godot([ENGINE, "--headless", "--path", str(path.parent), "--script",
           str(SOURCE / "next/notices.gd"), "--", str(path.resolve())])
    if not path.is_file() or path.stat().st_size < 5000:
        raise SystemExit("Lizenztexte fehlen")
    with path.open("a", encoding="utf-8") as file:
        for text in [SOURCE.parent / "LICENSE", *sorted((SOURCE / "godot/ui/art").glob("*-license.txt"))]:
            file.write("\n\n" + text.name + "\n" + text.read_text())


def web_page(folder, command, presets, threads, version):
    notices(folder / "licenses.txt")
    # Keep the engine settings produced by the pinned exporter. No inline scripts
    # or second copy of the game data are needed on the web server.
    variants = {}
    if threads:
        original = presets.read_text()
        try:
            presets.write_text(original.replace("variant/thread_support=false", "variant/thread_support=true"))
            godot(command, "--export-release", "Web", str(folder / "parallel.html"))
        finally:
            presets.write_text(original)
        if not filecmp.cmp(folder / "parallel.pck", folder / "index.pck", shallow=False):
            raise SystemExit("Die Webvarianten enthalten unterschiedliche Spieldaten.")
        (folder / "parallel.pck").unlink()
    for name in (["index", "parallel"] if threads else ["index"]):
        html = folder / f"{name}.html"
        settings = re.search(r"^const GODOT_CONFIG = (.+);$", html.read_text(), re.MULTILINE)
        if not settings:
            raise SystemExit("Unerwartete Godot-Webvorlage")
        config = json.loads(settings[1])
        config["mainPack"] = "index.pck"
        config["fileSizes"]["index.pck"] = config["fileSizes"].pop(f"{name}.pck")
        variants[name] = config
        html.unlink()
    web = SOURCE / "next/web"
    for asset in ("start.css", "manrope.woff2", "manrope-license.txt"):
        shutil.copyfile(web / asset, folder / asset)
    for asset in ("light.webp", "title.svg"):
        shutil.copyfile(SOURCE / "godot/ui/art" / asset, folder / asset)
    (folder / "index.html").write_text((web / "index.html").read_text().replace("@VERSION@", version))
    (folder / "start.js").write_text("const variants = " + json.dumps(variants) + "\n" + (web / "start.js").read_text())


def export(targets, reference=False, threads=False, party=False, valley=False):
    if not set(targets) <= PRESETS.keys():
        raise SystemExit("Ziele: Web Linux Windows")
    engine = subprocess.check_output([ENGINE, "--version"], text=True).strip()
    if not engine.startswith("4.8.stable.official.6b1d9928d"):
        raise SystemExit(f"Godot 4.8 stable mit passenden Vorlagen erforderlich. Gefunden: {engine}")
    version = (SOURCE / "VERSION").read_text().strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise SystemExit("Ungültige Spielversion")
    build = BUILD / "valley" if valley else BUILD / "reference" if reference else BUILD / "party" if party else BUILD
    build.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as temp:
        project = Path(temp) / "client"
        shutil.copytree(
            SOURCE / "godot", project,
            ignore=shutil.ignore_patterns(".*", "export_credentials.cfg", "*.tmp", "*.log"),
        )
        definitions = project / "contracts"
        definitions.mkdir()
        for name in ("catalog.json", "protocol.json", "grips.json", "preferences.json"):
            shutil.copyfile(SOURCE / "contracts" / name, definitions / name)
        config = project / "project.godot"
        config.write_text(config.read_text().replace('config/version="Entwicklung"', f'config/version="{version}"'))
        languages = sorted(p.name for p in (project / "locales").glob("*.po"))
        if "de.po" not in languages:
            raise RuntimeError("Deutscher Sprachkatalog fehlt")
        paths = ", ".join(json.dumps("res://locales/" + lang) for lang in languages)
        config.write_text(config.read_text().replace('PackedStringArray("res://locales/de.po")',
                                                      f'PackedStringArray({paths})'))
        presets = project / "export_presets.cfg"
        if reference:
            for name in ("compare.gd", "compare.tscn"):
                shutil.copyfile(SOURCE / "next" / name, project / name)
            shutil.copyfile(BUILD.parent / "reference/route.json", project / "route.json")
            config.write_text(config.read_text().replace("res://main.tscn", "res://compare.tscn"))
            presets.write_text(presets.read_text().replace("res://main.tscn", "res://compare.tscn")
                               .replace("contracts/*.json", "contracts/*.json,route.json"))
        if valley:
            for name in ("valley.gd", "valley.tscn", "cottage.gd", "traverse.gd"):
                shutil.copyfile(SOURCE / "next" / name, project / name)
            shutil.copyfile(BUILD.parent / "valley.json", project / "valley.json")
            config.write_text(config.read_text().replace("res://main.tscn", "res://valley.tscn"))
            presets.write_text(presets.read_text().replace("contracts/*.json", "contracts/*.json,valley.json"))
        if party:
            shutil.copyfile(SOURCE / "next/party.gd", project / "party.gd")
            config.write_text(config.read_text().replace("res://main.tscn", "res://online.tscn"))
            scene = project / "online.tscn"
            scene.write_text(scene.read_text().replace("res://world/game.gd", "res://party.gd"))
        # This isolated staging tree contains client data only. Include art
        # loaded through GDScript preload() as well as scene dependencies.
        presets.write_text(presets.read_text()
                           .replace("contracts/*.json", "contracts/*.json,audio/scores.json,ui/art/*-license.txt")
                           .replace('export_filter="scenes"', 'export_filter="all_resources"'))
        command = [ENGINE, "--headless", "--path", str(project)]
        godot(command, "--import")
        for target in targets:
            folder = Path(temp) / target.lower()
            folder.mkdir()
            out = folder / PRESETS[target]
            godot(command, "--export-release", target, str(out))
            if not out.is_file() or not out.with_suffix(".pck").is_file():
                raise SystemExit(f"Unvollständiger Export für {target}")
            if target == "Web":
                web_page(folder, command, presets, threads, version)
            if target == "Windows" and not (party or reference or valley):
                compiler = os.environ.get("MINGW_CC", "x86_64-w64-mingw32-gcc")
                subprocess.run([compiler, "-Wall", "-Werror", "-Os", "-s", "-Wl,--no-insert-timestamp",
                                str(SOURCE / "native/vault.c"), "-o", str(folder / "HumanoidsVault.exe"),
                                "-ladvapi32"], check=True)
            dest = build / folder.name
            if dest.exists():
                shutil.rmtree(dest)
            folder.rename(dest)
            print(f"Humanoids {version} · {target} · {dest / out.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--reference", action="store_true")
    mode.add_argument("--valley", action="store_true", help="Lokale Bildreferenz am Flussbogen")
    mode.add_argument("--party", action="store_true", help="Lokale gemeinsame Partie")
    parser.add_argument("--threads", action="store_true", help="Zusätzlich den parallelen Webexport bauen")
    parser.add_argument("targets", nargs="*")
    args = parser.parse_args()
    export(args.targets or list(PRESETS), args.reference, args.threads, args.party, args.valley)
