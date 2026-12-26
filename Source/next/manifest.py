"""Small signed release documents. There are no repository credentials in this process."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import time
import tomllib

import legacy

from desktop import REPO, SOURCE, check, sha

ANCHOR = Path(os.environ.get("HUMANOIDS_RELEASE_PUBLIC_KEY", SOURCE / "launcher/update-key.pub")).resolve()
STABLE = "humanoids-stable.json"
BUNDLE = "humanoids-install.json"
LAUNCHER = tomllib.loads((SOURCE / "launcher/Cargo.toml").read_text())["package"]["version"]
PREFIX = bytes.fromhex("302a300506032b6570032100")  # Ed25519 SubjectPublicKeyInfo


def public_key(anchor):
    check(anchor.is_file(), "Öffentlicher Ed25519-Prüfschlüssel für Desktop-Updates fehlt")
    key = anchor.read_bytes()
    check(len(key) == 32, "Der öffentliche Ed25519-Prüfschlüssel muss 32 Byte lang sein")
    return PREFIX + key


def verify(document, anchor=ANCHOR):
    key = public_key(anchor)
    sig = document.with_suffix(".sig")
    check(sig.is_file() and sig.stat().st_size == 64, "Signatur fehlt oder ist ungültig")
    subprocess.run(["openssl", "pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER",
                    "-inkey", "/dev/stdin", "-in", document, "-sigfile", sig],
                   input=key, check=True, stdout=subprocess.DEVNULL)


def sign(document, key, anchor=ANCHOR):
    expected = public_key(anchor)
    check(key.is_file() and not key.is_symlink() and key.stat().st_mode & 0o077 == 0,
          "Privaten Ed25519-Schlüssel nur für den Eigentümer lesbar halten")
    # Do not leave an unusable .sig behind after selecting the wrong signing key.
    actual = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"])
    check(actual == expected, "Signierschlüssel passt nicht zum öffentlichen Prüfschlüssel")
    signature = subprocess.check_output(["openssl", "pkeyutl", "-sign", "-rawin", "-inkey", key, "-in", document])
    path = document.with_suffix(".sig")
    if path.exists():
        check(path.read_bytes() == signature, "Vorhandene Signatur weicht ab")
    else:
        with path.open("xb") as file:
            file.write(signature)
    verify(document, anchor)
    if document.name == STABLE:
        # Derive the second document only from the verified canonical channel.
        old = legacy.materialize(document.parent, json.loads(document.read_bytes()))
        sign(old[-2], key, anchor)


# Keep schema 1 readable by launchers that reject unknown JSON fields.
def payload(plan, folder, notes, channel, issued, minimum="1.3.0"):
    check(notes.strip(), "Versionshinweise fehlen")
    notes += f"\n\nHumanoids-Launcher: {LAUNCHER}"
    check(len(notes.encode()) <= 8000, "Versionshinweise fehlen oder sind zu lang")
    check(channel in ("stable", "bundle"), "Unbekannter Kanal")
    check(re.fullmatch(r"[a-f0-9]{40}", plan["commit"]) and plan["tag"] == "v" + plan["version"]
          and plan["arch"] == "x86_64", "Ungültiger Paketstand")
    for version in (plan["version"], minimum):
        check(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version), "Versionsformat ungültig")
    check(tuple(map(int, minimum.split("."))) <= tuple(map(int, LAUNCHER.split("."))),
          "Der mitgelieferte Launcher wäre zu alt")
    kinds = ("game", "starter") if channel == "stable" else ("game",)
    indexed = {(entry["platform"], entry["kind"]): entry for entry in plan["assets"]}
    check(len(indexed) == len(plan["assets"]), "Doppelte Pakete")
    assets = []
    for platform, extension in (("linux", ".tar.gz"), ("windows", ".zip")):
        for kind in kinds:
            name = "Humanoids-Start" if kind == "starter" else "Humanoids"
            file = f"{name}-{plan['version']}-{platform}-x86_64{extension}"
            path = folder / file
            expected = indexed.get((platform, kind))
            check(expected and expected["file"] == file and not path.is_symlink() and path.is_file()
                  and 0 < path.stat().st_size == expected["size"] <= 512 * 1024**2
                  and sha(path) == expected["sha256"], f"Paket fehlt oder weicht ab: {file}")
            url = f"https://github.com/{REPO}/releases/download/{plan['tag']}/{file}"
            assets.append(dict(platform=platform, arch="x86_64", kind=kind, url=url,
                               size=expected["size"], sha256=expected["sha256"]))
    return dict(schema=1, channel=channel, version=plan["version"], commit=plan["commit"],
                protocols=plan["protocols"], min_launcher=minimum, notes=notes, issued=issued,
                expires=issued + 365 * 86400, assets=assets)


def prepare(folder, notes, channel, anchor=ANCHOR):
    plan = json.loads((folder / "release.json").read_text())
    check(not plan["trial"] or anchor != ANCHOR, "Proben nur mit getrenntem Prüfschlüssel")
    doc = folder / (STABLE if channel == "stable" else BUNDLE)
    issued = json.loads(doc.read_text())["issued"] if doc.exists() else int(time.time())
    raw = json.dumps(payload(plan, folder, notes, channel, issued), sort_keys=True,
                     separators=(",", ":"), ensure_ascii=False).encode()
    if doc.exists():
        check(doc.read_bytes() == raw, "Vorhandenes Manifest weicht ab")
    else:
        with doc.open("xb") as f:
            f.write(raw)
    if channel == "stable":
        legacy.materialize(folder, json.loads(raw), create=True)
    return doc


def public_names(plan):
    return ({a["file"] for a in plan["assets"]} | {STABLE, Path(STABLE).with_suffix(".sig").name}
            | legacy.names(plan))


def approved(folder, notes, *, rehearsal=None):
    plan = json.loads((folder / "release.json").read_text())
    check(plan["trial"] == bool(rehearsal), "Keine Testpakete im stabilen Kanal")
    anchor = rehearsal.resolve() if rehearsal else ANCHOR
    check(not rehearsal or anchor != ANCHOR, "Proben nur mit getrenntem Prüfschlüssel")
    files = []
    for name, channel in ((STABLE, "stable"), (BUNDLE, "bundle")):
        path = folder / name
        verify(path, anchor)
        message = json.loads(path.read_bytes())
        check(message == payload(plan, folder, notes, channel, message["issued"]), "Versionsdaten passen nicht zum Paket")
        check(message["issued"] <= time.time()+600 and message["expires"] > time.time(), "Versionsdaten abgelaufen")
        if channel == "stable":
            files.extend(folder / a["url"].rsplit("/", 1)[1] for a in message["assets"])
            files.extend([path, path.with_suffix(".sig")])
            old = legacy.materialize(folder, message)
            verify(old[-2], anchor)
            files.extend(old)
    return files


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("op", choices=["prepare", "sign", "verify"])
    cli.add_argument("channel", choices=["stable", "bundle"])
    cli.add_argument("folder", type=Path)
    cli.add_argument("--notes", type=Path)
    cli.add_argument("--key", type=Path)
    args = cli.parse_args()
    file = args.folder / (STABLE if args.channel == "stable" else BUNDLE)
    if args.op == "prepare":
        check(args.notes, "Datei mit Versionshinweisen angeben")
        prepare(args.folder, args.notes.read_text().strip(), args.channel)
    elif args.op == "sign":
        check(args.key, "Signierschlüssel fehlt")
        sign(file, args.key)
    else:
        verify(file)
        if args.channel == "stable":
            verify(args.folder / legacy.STABLE)
    print(file.name, sha(file))
