"""Build the two game archives and the matching regular web client from one checkout."""
import argparse
import gzip
from hashlib import file_digest
from io import BytesIO
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tarfile
import tempfile
import zipfile

from export import BUILD, SOURCE, export

ROOT = SOURCE.parent
REPO = "R4mboX/r4craft-web"
ENGINES = {
    "linux": ("Humanoids.x86_64", "b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535"),
    "windows": ("Humanoids.exe", "582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb"),
}


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def sha(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def git(*args):
    return subprocess.check_output(["git", "-C", ROOT, *args], text=True).strip()


def identity(tag, trial=False):
    version = (SOURCE / "VERSION").read_text().strip()
    protocol = json.loads((SOURCE / "contracts/protocol.json").read_text())
    catalog = json.loads((SOURCE / "contracts/catalog.json").read_text())
    check(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version)
          and tag == "v" + version, "Tag und Spielversion abgleichen")
    check(protocol["catalog"] == catalog["schema"] and type(protocol["protocol"]) is int,
          "Katalog und Protokoll passen nicht zusammen")
    check(json.loads((SOURCE / "package.json").read_text())["version"] == version
          and f'version = "{version}"' in (SOURCE / "rust/Cargo.toml").read_text().splitlines(),
          "Versionsdateien abgleichen")
    commit = git("rev-parse", "--verify", "HEAD")
    if not trial:
        check(not git("status", "--porcelain", "--untracked-files=normal"), "Für ein Release muss der Git-Stand sauber sein")
        if git("tag", "--list", tag):
            check(git("rev-parse", f"refs/tags/{tag}^{{commit}}") == commit, "Tag zeigt auf einen anderen Stand")
    return {"schema": 1, "version": version, "tag": tag, "commit": commit, "trial": trial,
            "protocols": [protocol["protocol"]], "catalog": catalog["schema"], "arch": "x86_64"}


def write_archive(dest, files, executable):
    # No recursive directory inclusion. Fixed timestamps and modes also keep
    # package checksums independent of the build machine's umask and time.
    if dest.suffix == ".zip":
        with zipfile.ZipFile(dest, "x") as archive:
            for name, data in sorted(files.items()):
                entry = zipfile.ZipInfo(name)
                entry.create_system = 3
                entry.external_attr = (0o100755 if name in executable else 0o100644) << 16
                archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
    else:
        with dest.open("xb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw,
                                                     mtime=0, compresslevel=6) as compressed:
            with tarfile.open(fileobj=compressed, mode="w", format=tarfile.USTAR_FORMAT) as archive:
                for name, data in sorted(files.items()):
                    entry = tarfile.TarInfo(name)
                    entry.mode = 0o755 if name in executable else 0o644
                    entry.size = len(data)
                    archive.addfile(entry, BytesIO(data))


def game_files(build, platform):
    folder = BUILD / platform
    exe, digest = ENGINES[platform]
    check(sha(folder / exe) == digest, f"Abweichende Godot-Vorlage für {platform}")
    check(sha(folder / "Humanoids.pck") == sha(BUILD / "web/index.pck"), "Abweichende Spieldaten")
    files = {name: (folder / name).read_bytes() for name in (exe, "Humanoids.pck")}
    if platform == "windows":
        helper = (folder / "HumanoidsVault.exe").read_bytes()
        offset = struct.unpack_from("<I", helper, 60)[0]
        check(helper[offset:offset+6] == b"PE\0\0\x64\x86", "Windows-Helfer ist kein x86_64-Programm")
        files["HumanoidsVault.exe"] = helper
        root = r"%LOCALAPPDATA%\Humanoids"
        required = "Windows 10 oder neuer (x64)"
    else:
        root = "${XDG_DATA_HOME:-$HOME/.local/share}/humanoids"
        required = "Linux x86_64 mit glibc ab 2.34, X11 oder Wayland, optional secret-tool"
    files["Lizenzen.txt"] = (BUILD / "web/licenses.txt").read_bytes()
    files["build.json"] = (json.dumps({**build, "platform": platform}, sort_keys=True) + "\n").encode()
    files["Start.txt"] = (
        f"Humanoids {build['version']} · {platform} x86_64\n\n"
        f"Voraussetzungen sind {required}, OpenGL 3.3 und eine Internetverbindung.\n"
        f"Alle Dateien zusammen unter {root}/versions/{build['version']} entpacken.\n"
        f"Für den direkten Start {exe} öffnen. Die PCK-Datei muss daneben liegen.\n"
        "Das Spiel speichert deine persönlichen Einstellungen außerhalb dieses Ordners.\n"
        "Für automatische Aktualisierungen das Startpaket mit Launcher verwenden.\n"
        f"https://github.com/{REPO}/releases\n").encode()
    return files


def asset(path, platform, kind):
    return {"file": path.name, "platform": platform, "kind": kind, "size": path.stat().st_size, "sha256": sha(path)}


def build_packages(target, tag, trial=False):
    build = identity(tag, trial)
    check(sys.version_info[:2] == (3, 13), "Python 3.13 erforderlich")
    cc = os.environ.get("MINGW_CC", "x86_64-w64-mingw32-gcc")
    check(subprocess.check_output([cc, "-dumpfullversion"], text=True).strip() == "14-posix",
          "MinGW-w64 GCC 14-posix erforderlich")
    check(not target.exists(), "Ausgabeordner bereits belegt")
    target.parent.mkdir(parents=True, exist_ok=True)
    export(["Web", "Linux", "Windows"])
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        stage = Path(tmp) / "packages"
        stage.mkdir()
        entries = []
        for platform, (exe, _) in ENGINES.items():
            suffix = "zip" if platform == "windows" else "tar.gz"
            archive = stage / f"Humanoids-{build['version']}-{platform}-x86_64.{suffix}"
            write_archive(archive, game_files(build, platform), {exe})
            entries.append(asset(archive, platform, "game"))
        check(build == identity(tag, trial), "Der Git-Stand wurde während des Baus geändert")
        (stage / "release.json").write_text(json.dumps({**build, "assets": entries}, indent=2) + "\n")
        stage.rename(target)
    print(f"{tag} · {build['commit']} · {target}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--trial", action="store_true", help="Unveröffentlichbare lokale Probe")
    args = parser.parse_args()
    build_packages(args.output, args.tag, args.trial)
