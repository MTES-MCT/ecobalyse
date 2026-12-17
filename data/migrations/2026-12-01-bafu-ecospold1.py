#!/usr/bin/env -S uv run --script
"""
Moves the catalog and the custom LCIs from BAFU 2025v2, imported from a SimaPro export,
to BAFU 2026v1, imported from its EcoSpold 1 package.

The native names carry no geography, so it moves to `location`, which every lookup
already takes into account: `Injection moulding {RER} U` becomes `Injection moulding`
in `RER`.
"""

import json
import re

from ecobalyse.json import export_json

from config import DATA_ROOT_DIR, settings

OLD = "BAFU 2025v2"
NEW = settings.bw.BAFU_ECOSPOLD

# The only process SimaPro names differently, beyond the `Xx` prefix. Same dataset.
RENAMES = {
    "Transport, transoceanic container ship, at ocean {GLO} U": (
        "Transport, transoceanic container ship",
        "OCE",
    ),
}

SIMAPRO_NAME = re.compile(r"(.*) \{(.+)\} U")


def to_ecospold1(name: str) -> tuple[str, str]:
    """Native name and location of a SimaPro BAFU process name."""
    if name in RENAMES:
        return RENAMES[name]
    match = SIMAPRO_NAME.fullmatch(name)
    if match is None:
        raise ValueError(f"not a SimaPro BAFU name: {name}")
    # SimaPro capitalizes the `xx` that BAFU puts in front of its cut-off processes.
    return re.sub(r"^Xx ", "xx ", match[1]), match[2]


def migrate(node, database=None):
    """Convert every BAFU process reference below `node`, in place."""
    if isinstance(node, dict):
        database = node.get("database", database)
        if node.get("database") == OLD:
            node["database"] = NEW
        if database == OLD and "name" in node:
            node["name"], node["location"] = to_ecospold1(node["name"])
        for value in node.values():
            migrate(value, database)
    elif isinstance(node, list):
        for value in node:
            migrate(value, database)


def main():
    assert to_ecospold1("Injection moulding {RER} U") == ("Injection moulding", "RER")
    assert to_ecospold1("Xx Recycling PET {RER} U") == ("xx Recycling PET", "RER")

    for path in (DATA_ROOT_DIR / "lci_catalog" / "bafu-2026-1").glob("*.json"):
        activity = json.loads(path.read_text(encoding="utf-8"))
        if activity["source"] == OLD:
            activity["activityName"], activity["location"] = to_ecospold1(
                activity["activityName"]
            )
            activity["source"] = NEW
            export_json(activity, path)

    custom_lci = DATA_ROOT_DIR / "custom_lci.json"
    entries = json.loads(custom_lci.read_text(encoding="utf-8"))
    migrate(entries)
    export_json(entries, custom_lci)


if __name__ == "__main__":
    main()
