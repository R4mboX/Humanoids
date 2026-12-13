"""Create three disposable local sessions for the reference server only."""
from pathlib import Path
import json
import os
import secrets
import shutil

base = Path(__file__).resolve().parents[2] / "Temp/v04"
folder = base / "party"
os.umask(0o077)
folder.mkdir(exist_ok=True)
shutil.copyfile(base / "reference/route.json", folder / "route.json")
accounts = {}
for offset, platform in enumerate(("Linux", "Web", "Windows"), start=-1):
    token = secrets.token_hex(32)
    accounts[token] = {"id": platform.lower(), "name": platform, "offset": offset}
    (folder / (platform.lower() + ".key")).write_text(token)
(folder / "roster.json").write_text(json.dumps(accounts))
print("Lokale Testkonten erneuert unter", folder)
