"""Export only the client project into the local build directory."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

SOURCE = Path(__file__).resolve().parents[1]
BUILD = SOURCE.parent / "Temp" / "v04" / "build"
ENGINE = os.environ.get("GODOT", "godot")
PRESETS = {"Web": "index.html", "Linux": "R4Craft.x86_64", "Windows": "R4Craft.exe"}


def export(targets):
    if not set(targets) <= PRESETS.keys():
        raise SystemExit("Ziele: Web Linux Windows")
    engine = subprocess.check_output([ENGINE, "--version"], text=True).strip()
    if not engine.startswith("4.8.stable.official.6b1d9928d"):
        raise SystemExit(f"Godot 4.8 stable mit passenden Vorlagen erforderlich. Gefunden: {engine}")
    version = (SOURCE / "VERSION").read_text().strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise SystemExit("Ungültige Spielversion")
    BUILD.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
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
        command = [ENGINE, "--headless", "--path", str(project)]
        subprocess.run([*command, "--import"], check=True)
        for target in targets:
            folder = Path(temp) / target.lower()
            folder.mkdir()
            out = folder / PRESETS[target]
            subprocess.run([*command, "--export-release", target, str(out)], check=True)
            if not out.is_file() or not out.with_suffix(".pck").is_file():
                raise SystemExit(f"Unvollständiger Export für {target}")
            dest = BUILD / folder.name
            if dest.exists():
                shutil.rmtree(dest)
            folder.rename(dest)
            print(f"R4Craft {version} · {target} · {dest / out.name}")


if __name__ == "__main__":
    export(sys.argv[1:] or list(PRESETS))
