"""Publish only the named desktop assets to a GitHub Releases draft."""
import argparse
from http.client import HTTPSConnection
from manifest import approved, STABLE
import json
from pathlib import Path
from urllib.parse import quote

from desktop import REPO, check, git, identity, sha


class GitHub:
    def __init__(self, token_file):
        self._token = token_file.read_text().strip()
        check(self._token, "Zugang für die Veröffentlichung fehlt")

    def send(self, method, route, payload=None, upload=None):
        host = "uploads.github.com" if upload else "api.github.com"
        conn = HTTPSConnection(host, timeout=120)
        headers = {"Accept": "application/vnd.github+json", "User-Agent": "R4Craft-release",
                   "Authorization": "Bearer " + self._token}
        body = json.dumps(payload).encode() if payload is not None else None
        headers["Content-Type"] = "application/json"
        path = f"/repos/{REPO}/releases" + route
        try:
            if upload:
                headers["Content-Type"] = "application/octet-stream"
                headers["Content-Length"] = str(upload.stat().st_size)
                with upload.open("rb") as stream:
                    conn.request(method, path, stream, headers)
            else:
                conn.request(method, path, body, headers)
            response = conn.getresponse()
            raw = response.read()
            check(response.status in (200, 201), f"GitHub Releases · HTTP {response.status} · {route}")
            return json.loads(raw)
        finally:
            conn.close()

    def draft(self, folder, notes):
        plan = verify_source(folder)
        files = approved(folder, notes)
        # A failed upload may be resumed with the identical package set. Never
        # replace an existing asset or mutate a published release here.
        allowed = {entry["file"] for entry in plan["assets"]} | {STABLE, Path(STABLE).with_suffix(".sig").name}
        check(not plan["trial"] and notes.strip() and {f.name for f in files} == allowed,
              "Nur vollständige Veröffentlichungsdateien zulässig")
        for entry in plan["assets"]:
            path = next(f for f in files if f.name == entry["file"])
            check(not path.is_symlink() and path.is_file() and entry["size"] == path.stat().st_size
                  and entry["sha256"] == sha(path), "Paket nachträglich verändert")
        tag = plan["tag"]
        existing = [r for r in self.send("GET", "?per_page=100") if r["tag_name"] == tag]
        check(len(existing) < 2, "Mehrere Veröffentlichungen mit demselben Tag")
        draft = existing[0] if existing else self.send("POST", "", {
            "tag_name": tag, "target_commitish": plan["commit"], "name": "R4Craft " + plan["version"],
            "draft": True, "prerelease": False, "body": notes})
        check(draft["draft"] and not draft["prerelease"] and draft["target_commitish"] == plan["commit"]
              and draft["body"] == notes, "Veröffentlichung existiert bereits oder weicht ab")
        route = "/" + str(int(draft["id"]))
        uploaded = {item["name"] for item in draft["assets"]}
        for path in files:
            if path.name not in uploaded:
                self.send("POST", f"{route}/assets?name={quote(path.name)}", upload=path)
        complete = self.send("GET", route)
        check_upload(complete, files)
        return complete


def check_upload(release, files):
    assets = {asset["name"]: asset for asset in release["assets"]}
    check(set(assets) == {path.name for path in files}, "Unerwarteter Dateisatz im Entwurf")
    for path in files:
        asset = assets[path.name]
        check(asset["state"] == "uploaded" and asset["size"] == path.stat().st_size
              and asset.get("digest") == "sha256:" + sha(path), f"Upload prüfen: {path.name}")


def verify_source(folder: Path):
    plan = json.loads((folder / "release.json").read_text())
    check(not plan["trial"], "Lokale Probe kann nicht veröffentlicht werden")
    expected = identity(plan["tag"])
    check(all(plan[k] == v for k, v in expected.items()), "Paket gehört zu einem anderen Git-Stand")
    refs = git("ls-remote", "origin", "refs/heads/main", f"refs/tags/{plan['tag']}",
               f"refs/tags/{plan['tag']}^{{}}")
    refs = dict(line.split()[::-1] for line in refs.splitlines())
    check(refs.get("refs/heads/main") == expected["commit"], "Hauptzweig auf GitHub abgleichen")
    key = "refs/tags/" + plan["tag"]
    check(refs.get(key + "^{}", refs.get(key, plan["commit"])) == plan["commit"], "Remote-Tag weicht ab")
    return plan


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("folder", type=Path)
    cli.add_argument("--notes", type=Path, required=True)
    cli.add_argument("--installation", type=Path)
    cli.add_argument("--draft", action="store_true")
    cli.add_argument("--token-file", type=Path)
    args = cli.parse_args()
    notes = args.notes.read_text().strip()
    if args.installation:
        from distribution import verify
        verify(args.installation, args.folder)
    if args.draft:
        check(args.installation, "Gemeinsamen Entwurf mit --installation angeben")
        check(args.token_file, "Lokale Zugangskonfiguration für den Entwurf angeben")
        draft = GitHub(args.token_file).draft(args.folder, notes)
        print(draft["id"], "·", draft["html_url"])
    else:
        verify_source(args.folder)
        for file in approved(args.folder, notes):
            print(file.name, sha(file))
