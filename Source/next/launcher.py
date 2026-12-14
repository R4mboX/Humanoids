"""Package an independently versioned launcher alongside a verified game archive."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

from desktop import ROOT, SOURCE, asset, check, identity, write_archive
from manifest import ANCHOR, BUNDLE, LAUNCHER, payload, verify

PROJECT = SOURCE / "launcher"
TARGETS = {"linux": "x86_64-unknown-linux-gnu", "windows": "x86_64-pc-windows-gnu"}


def licenses(metadata):
    texts = [(ROOT / "LICENSE").read_text()]
    for path in sorted((SOURCE / "godot/ui/art").glob("*-license.txt")):
        texts.append(path.read_text())
    for item in sorted(metadata["packages"], key=lambda p: p["name"]):
        if not item["source"]:
            continue
        texts.append(f'{item["name"]} {item["version"]} · {item["license"]} · {item["repository"] or ""}')
        for file in sorted(Path(item["manifest_path"]).parent.iterdir()):
            if file.is_file() and file.name.lower().startswith(("licen", "copying", "notice")):
                texts.append(file.read_text(errors="replace"))
    return "\n\n".join(texts).encode()


def build(folder, notes, rehearsal=None):
    info = folder / "release.json"
    plan = json.loads(info.read_text())
    check(plan["trial"] == bool(rehearsal), "Probe und Veröffentlichung getrennt bauen")
    anchor = rehearsal.resolve() if rehearsal else ANCHOR
    check(not rehearsal or anchor != ANCHOR, "Gesonderten Testschlüssel verwenden")
    document = folder / BUNDLE
    verify(document, anchor)
    message = json.loads(document.read_bytes())
    check(message == payload(plan, folder, notes, "bundle", message["issued"]), "Installationsdokument abweichend")
    expected = identity(plan["tag"], plan["trial"])
    check(all(plan[k] == v for k, v in expected.items()), "Spielstand und Checkout unterscheiden sich")
    check(len(plan["assets"]) == 2, "Mit den beiden Spielarchiven beginnen")
    metadata = json.loads(subprocess.check_output(
        ["cargo", "metadata", "--locked", "--format-version", "1"], cwd=PROJECT))
    notices = licenses(metadata)
    version = plan["version"]
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        for platform, target in TARGETS.items():
            win = platform == "windows"
            ext = ".exe" if win else ""
            env = os.environ.copy()
            if win:
                env.pop("C_INCLUDE_PATH", None)
            env["HUMANOIDS_TEST_PUBLIC_KEY" if rehearsal else "HUMANOIDS_RELEASE_PUBLIC_KEY"] = str(anchor)
            subprocess.run(["cargo", "build", "--locked", "--release", "--target", target,
                            *(["--features", "rehearsal"] if rehearsal else [])],
                           cwd=PROJECT, env=env, check=True)
            binary = Path(metadata["target_directory"]) / target / "release" / ("humanoids-launcher" + ext)
            check(anchor.read_bytes() in binary.read_bytes(), "Öffentlicher Schlüssel fehlt im Programm")
            exe = "Humanoids-Launcher" + ext
            game = next(a["file"] for a in plan["assets"] if a["platform"] == platform and a["kind"] == "game")
            instruction = ("ZIP-Datei vollständig entpacken. Humanoids-Launcher.exe öffnen." if win else
                           "Mit tar -xzf entpacken und ./Humanoids-Launcher öffnen. Erfordert X11 oder XWayland.")
            start = (f"Humanoids {version} · Launcher {LAUNCHER} · {platform} x86_64\n\n{instruction}\n"
                     "Das Spielarchiv neben dem Launcher gepackt lassen. Installieren und danach Spielen wählen.\n"
                     "Der Launcher kann auf Wunsch einen Eintrag im Anwendungsmenü anlegen.\n"
                     "Die Installation erfolgt im eigenen Benutzerordner. Zum Aktualisieren den Launcher öffnen.\n"
                     "Nach einem Launcher-Update die Verknüpfung erneut anlegen.\n")
            files = {exe: binary.read_bytes(), game: (folder / game).read_bytes(), "Start.txt": start.encode(),
                     "Launcher-Lizenzen.txt": notices, BUNDLE: document.read_bytes(),
                     document.with_suffix(".sig").name: document.with_suffix(".sig").read_bytes()}
            suffix = "zip" if win else "tar.gz"
            path = Path(temp) / f"Humanoids-Start-{version}-{platform}-x86_64.{suffix}"
            write_archive(path, files, {exe})
            plan["assets"].append(asset(path, platform, "starter"))
        check(identity(plan["tag"], plan["trial"]) == expected, "Git-Stand während des Baus geändert")
        for a in plan["assets"][2:]:
            path = folder / a["file"]
            check(not path.exists(), "Startpaket bereits vorhanden")
            (Path(temp) / a["file"]).rename(path)
        updated = Path(temp) / "release.json"
        updated.write_text(json.dumps(plan, indent=2) + "\n")
        updated.replace(info)


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("folder", type=Path)
    cli.add_argument("--notes", type=Path, required=True)
    cli.add_argument("--rehearsal", type=Path, help="Öffentlicher Prüfschlüssel für eine lokale Probe")
    args = cli.parse_args()
    build(args.folder, args.notes.read_text().strip(), args.rehearsal)
