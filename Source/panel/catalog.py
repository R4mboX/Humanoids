"""Read the installed game catalog without opening the game databases."""

import json
from pathlib import Path


def load_catalog(root: Path = Path(__file__).resolve().parents[1] / "contracts") -> dict:
    catalog = json.loads((root / "catalog.json").read_text(encoding="utf-8"))
    if catalog["schema"] != 1:
        raise ValueError("Unbekanntes Katalogformat")
    items = {item["id"]: item for item in catalog["items"]}
    return {
        "biomes": catalog["world"]["biomes"],
        "items": items,
        "blocks": [item for item in items.values() if item["block"]],
        "recipes": catalog["recipes"] + [dict(r, n=1, kiln=True) for r in catalog.get("smelts", [])],
        "research": catalog["research"],
    }
