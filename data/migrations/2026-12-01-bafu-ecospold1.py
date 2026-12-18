#!/usr/bin/env -S uv run --script
"""
Moves the catalog and the custom LCIs from BAFU 2025v2, imported from a SimaPro export,
to BAFU 2026v2, imported from its EcoSpold 1 package.

The native names carry no geography, so it moves to `location`, which every lookup
already takes into account: `Injection moulding {RER} U` becomes `Injection moulding`
in `RER`.
"""

import json
import re

from config import DATA_ROOT_DIR, settings
from ecobalyse.json import export_json

OLD = "BAFU 2025v2"
NEW = settings.bw.BAFU_ECOSPOLD

# Processes named differently, beyond the `xxx` prefix. Same dataset.
RENAMES = {
    "Transport, transoceanic container ship, at ocean {GLO} U": (
        "Transport, transoceanic container ship",
        "OCE",
    ),
    "Cobalt sulfate {GLO} U": ("Cobalt sulphate", "GLO"),
    "Photovoltaic cell, single-Si, at plant {CN} U": (
        "xxx Photovoltaic cell, single-Si, at plant",
        "CN",
    ),
}

# Processes BAFU 2026 v2 no longer has. Each consumer of the wastewater classes in the
# package itself takes this average instead, for the same amount.
SUBSTITUTES = {
    "Treatment, sewage, to wastewater treatment, class 3 {CH} U": (
        "Treatment, wastewater, average",
        "CH",
    ),
}

SIMAPRO_NAME = re.compile(r"(.*) \{(.+)\} U")


def to_ecospold1(name: str) -> tuple[str, str]:
    """Native name and location of a SimaPro BAFU process name."""
    if name in RENAMES | SUBSTITUTES:
        return (RENAMES | SUBSTITUTES)[name]
    match = SIMAPRO_NAME.fullmatch(name)
    if match is None:
        raise ValueError(f"not a SimaPro BAFU name: {name}")
    # SimaPro writes `Xx` for the cut-off processes, which BAFU 2026 v2 prefixes `xxx`.
    return re.sub(r"^Xx ", "xxx ", match[1]), match[2]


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
    assert to_ecospold1("Xx Recycling PET {RER} U") == ("xxx Recycling PET", "RER")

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
