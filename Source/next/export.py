"""Export only the client project into the local build directory."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

SOURCE = Path(__file__).resolve().parents[1]
BUILD = SOURCE.parent / "Temp" / "v04" / "build"
ENGINE = os.environ.get("GODOT", "godot")
PRESETS = {"Web": "index.html", "Linux": "R4Craft.x86_64", "Windows": "R4Craft.exe"}


def export(targets, reference=False):
    if not set(targets) <= PRESETS.keys():
        raise SystemExit("Ziele: Web Linux Windows")
    engine = subprocess.check_output([ENGINE, "--version"], text=True).strip()
    if not engine.startswith("4.8.stable.official.6b1d9928d"):
        raise SystemExit(f"Godot 4.8 stable mit passenden Vorlagen erforderlich. Gefunden: {engine}")
    version = (SOURCE / "VERSION").read_text().strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise SystemExit("Ungültige Spielversion")
    build = BUILD / "reference" if reference else BUILD
    build.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as temp:
        project = Path(temp) / "client"
        shutil.copytree(
            SOURCE / "godot", project,
            ignore=shutil.ignore_patterns(".*", "export_credentials.cfg", "*.tmp", "*.log"),
        )
        definitions = project / "contracts"
        definitions.mkdir()
        for name in ("catalog.json", "protocol.json"):
            shutil.copyfile(SOURCE / "contracts" / name, definitions / name)
        config = project / "project.godot"
        config.write_text(config.read_text().replace('config/version="Entwicklung"', f'config/version="{version}"'))
        if reference:
            for name in ("compare.gd", "compare.tscn"):
                shutil.copyfile(SOURCE / "next" / name, project / name)
            shutil.copyfile(BUILD.parent / "reference/route.json", project / "route.json")
            config.write_text(config.read_text().replace("res://main.tscn", "res://compare.tscn"))
            presets = project / "export_presets.cfg"
            presets.write_text(presets.read_text().replace("res://main.tscn", "res://compare.tscn")
                               .replace('export_filter="scenes"', 'export_filter="resources"')
                               .replace('"res://compare.tscn")', '"res://compare.tscn", "res://world/terrain.gd", "res://world/chunk_job.gd")')
                               .replace("contracts/*.json", "contracts/*.json,route.json"))
        command = [ENGINE, "--headless", "--path", str(project)]
        subprocess.run([*command, "--import"], check=True)
        for target in targets:
            folder = Path(temp) / target.lower()
            folder.mkdir()
            out = folder / PRESETS[target]
            subprocess.run([*command, "--export-release", target, str(out)], check=True)
            if not out.is_file() or not out.with_suffix(".pck").is_file():
                raise SystemExit(f"Unvollständiger Export für {target}")
            dest = build / folder.name
            if dest.exists():
                shutil.rmtree(dest)
            folder.rename(dest)
            print(f"R4Craft {version} · {target} · {dest / out.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference", action="store_true")
    parser.add_argument("targets", nargs="*")
    args = parser.parse_args()
    export(args.targets or list(PRESETS), args.reference)
