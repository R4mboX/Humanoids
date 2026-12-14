"""Upload a draft, release that exact draft, or verify its anonymous downloads."""
import argparse
import hashlib
from http.client import HTTPSConnection
from manifest import approved, STABLE, public_names
import legacy
import json
from pathlib import Path
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, build_opener

from desktop import REPO, check, git, identity, sha


class GitHub:
    def __init__(self, token_file):
        self._token = token_file.read_text().strip()
        check(self._token, "Zugang für die Veröffentlichung fehlt")

    def send(self, method, route, payload=None, upload=None):
        host = "uploads.github.com" if upload else "api.github.com"
        conn = HTTPSConnection(host, timeout=120)
        headers = {"Accept": "application/vnd.github+json", "User-Agent": "Humanoids-release",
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
        allowed = public_names(plan)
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
            "tag_name": tag, "target_commitish": plan["commit"], "name": "Humanoids " + plan["version"],
            "draft": True, "prerelease": False, "body": notes})
        check_draft(draft, plan, notes)
        route = "/" + str(int(draft["id"]))
        uploaded = {item["name"] for item in draft["assets"]}
        for path in files:
            if path.name not in uploaded:
                self.send("POST", f"{route}/assets?name={quote(path.name)}", upload=path)
        complete = self.send("GET", route)
        check_draft(complete, plan, notes)
        check_upload(complete, files)
        return complete

    def publish(self, folder, notes, release_id):
        # Never create a draft, upload an asset or edit a published release here.
        plan = verify_source(folder)
        files = approved(folder, notes)
        route = f"/{release_id}"
        draft = self.send("GET", route)
        check_draft(draft, plan, notes)
        check_upload(draft, files)
        result = self.send("PATCH", route, {"draft": False, "make_latest": "true"})
        check(result["id"] == release_id and not result["draft"] and not result["prerelease"]
              and result["tag_name"] == plan["tag"], "Veröffentlichung auf GitHub prüfen")
        check_upload(result, files)
        return result


def check_draft(release, plan, notes):
    check(release["draft"] and not release["prerelease"] and release["tag_name"] == plan["tag"]
          and release["target_commitish"] == plan["commit"] and release["name"] == "Humanoids " + plan["version"]
          and release["body"].replace("\r\n", "\n") == notes, "Veröffentlichung existiert bereits oder weicht ab")


def check_upload(release, files):
    assets = {asset["name"]: asset for asset in release["assets"]}
    check(len(assets) == len(release["assets"]) and set(assets) == {path.name for path in files},
          "Unerwarteter Dateisatz im Entwurf")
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


class HTTPSOnly(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        check(newurl.startswith("https://"), "Unverschlüsselte Download-Adresse")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def check_public(folder, notes):
    files = approved(folder, notes)
    doc = json.loads((folder / STABLE).read_bytes())
    base = f"https://github.com/{REPO}/releases/latest/download/"
    urls = {a["url"].rsplit("/", 1)[1]: a["url"] for a in doc["assets"]}
    old = legacy.aliases(doc)
    urls.update({a["url"].rsplit("/", 1)[1]: a["url"] for a in old["assets"]})
    for suffix in [".json", ".sig"]:
        name = Path(legacy.STABLE).with_suffix(suffix).name
        urls[name] = f"{legacy.BASE}/latest/download/{name}"
    # No release credentials on GitHub redirects or the public download host.
    opener = build_opener(HTTPSOnly())
    for path in files:
        digest, left = hashlib.sha256(), path.stat().st_size
        with opener.open(urls.get(path.name, base + path.name), timeout=90) as response:
            while chunk := response.read(1024 * 1024):
                left -= len(chunk)
                check(left >= 0, f"Download zu groß: {path.name}")
                digest.update(chunk)
        check(left == 0 and digest.hexdigest() == sha(path), f"Abweichender Download: {path.name}")
        print(path.name, "OK")


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("folder", type=Path)
    cli.add_argument("--notes", type=Path, required=True)
    cli.add_argument("--installation", type=Path)
    modes = cli.add_mutually_exclusive_group()
    modes.add_argument("--draft", action="store_true")
    modes.add_argument("--publish", type=int, metavar="ENTWURFS_ID")
    modes.add_argument("--check-public", action="store_true")
    cli.add_argument("--token-file", type=Path)
    args = cli.parse_args()
    notes = args.notes.read_text().strip()
    if args.installation:
        from distribution import verify
        verify(args.installation, args.folder)
    if args.draft or args.publish is not None:
        check(args.installation, "Gemeinsamen Entwurf mit --installation angeben")
        check(args.token_file, "Lokale Zugangskonfiguration für die Veröffentlichung angeben")
        github = GitHub(args.token_file)
        if args.draft:
            release = github.draft(args.folder, notes)
        else:
            check(args.publish > 0, "Nummer des geprüften Entwurfs angeben")
            release = github.publish(args.folder, notes, args.publish)
        print(release["id"], "·", release["html_url"])
    elif args.check_public:
        check(not args.token_file, "Öffentliche Downloads ohne GitHub-Anmeldung prüfen")
        check_public(args.folder, notes)
    else:
        verify_source(args.folder)
        for file in approved(args.folder, notes):
            print(file.name, sha(file))
