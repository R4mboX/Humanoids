"""Read the installed game catalog without opening the game databases."""

import json
from pathlib import Path


def load_catalog(root: Path = Path(__file__).resolve().parents[1] / "contracts") -> dict:
    catalog = json.loads((root / "catalog.json").read_text(encoding="utf-8"))
    if catalog["schema"] != 1:
        raise ValueError("Unbekanntes Katalogformat")
    items = {item["id"]: item for item in catalog["items"]}
    # "place" describes ordinary blocks. The game places furniture, torches
    # and plants through separate actions.
    ids = catalog["ids"]
    fixtures = {ids[key] for key in ("workbench", "mason", "carpenter", "mill", "kiln", "campfire", "hearth", "torch")}
    seeds = {ids["beech_seed"], ids["spruce_seed"]} | {c["seed"] for c in catalog["crops"]}
    for key, item in items.items():
        if key in seeds:
            item["placement"] = "Einpflanzbar"
        elif item["place"] or key in fixtures:
            item["placement"] = "Platzierbar"
        else:
            item["placement"] = "Nicht platzierbar"
        # Coal has a variable yield already described in its catalog entry.
        if item["block"] and item["hits"] and key != ids["coal_ore"]:
            item["yield_name"] = items[item.get("drop", key)]["name"]
    return {
        "biomes": catalog["world"]["biomes"],
        "items": items,
        "blocks": [item for item in items.values() if item["block"]],
        "recipes": catalog["recipes"] + [dict(r, n=1, kiln=True) for r in catalog.get("smelts", [])],
        "research": catalog["research"],
    }
