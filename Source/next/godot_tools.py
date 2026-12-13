"""Install the pinned Linux build tools locally for the three Godot exports."""

from hashlib import file_digest
from pathlib import Path
import shutil
import subprocess
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2] / "Temp" / "v04"
TOOLS = ROOT / "tools"
TEMPLATES = ROOT / "home/.local/share/godot/export_templates/4.8.stable"
URL = "https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_"


def archive(suffix, checksum):
    file = TOOLS / ("Godot_v4.8-stable_" + suffix)
    if not file.exists():
        part = file.with_suffix(".part")
        subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", str(part), URL + suffix], check=True)
        part.replace(file)
    with file.open("rb") as stream:
        if file_digest(stream, "sha256").hexdigest() != checksum:
            raise SystemExit(f"Prüfsumme falsch. Vor erneutem Download entfernen: {file}")
    return ZipFile(file)


if __name__ == "__main__":
    TOOLS.mkdir(parents=True, exist_ok=True)
    TEMPLATES.mkdir(parents=True, exist_ok=True)
    with archive("linux.x86_64.zip", "df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893") as editor:
        binary = TOOLS / "godot"
        with editor.open("Godot_v4.8-stable_linux.x86_64") as src, binary.open("wb") as target:
            shutil.copyfileobj(src, target)
        binary.chmod(0o755)
    with archive("export_templates.tpz", "b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78") as templates:
        for name in (
            "version.txt", "icudt_godot.dat", "linux_release.x86_64",
            "windows_release_x86_64.exe", "windows_release_x86_64_console.exe",
            "web_nothreads_release.zip", "web_release.zip",
        ):
            with templates.open("templates/" + name) as src, (TEMPLATES / name).open("wb") as target:
                shutil.copyfileobj(src, target)
    print(binary)
