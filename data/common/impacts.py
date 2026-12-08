"""Environmental impacts definitions.

The single source of truth is `public/data/impacts.json`, the file served to the
frontend: trigrams, corrections and normalization/weighting factors all come
from it. To add an impact, declare it in that JSON file; the only thing left to
do here is to map it to a Brightway method category (`impacts` below) if it is
computed by Brightway.
"""

import json

from frozendict import deepfreeze

from common import (
    calculate_aggregate,
    correct_process_impacts,
    get_normalization_weighting_factors,
)
from config import DATA_ROOT_DIR, settings

IMPACTS_FILE = DATA_ROOT_DIR / settings.frontend_data_dir / settings.impacts_file

with open(IMPACTS_FILE) as f:
    IMPACTS_JSON = deepfreeze(json.load(f))

# Normalization and weighting factors used to compute the aggregated impacts
FACTORS = get_normalization_weighting_factors(IMPACTS_JSON)

# Every exposed impact, in the JSON file order
IMPACT_TRIGRAMS: tuple[str, ...] = tuple(IMPACTS_JSON)

# Aggregated impacts, computed from the other ones with `calculate_aggregate`
AGGREGATED_IMPACTS: frozenset[str] = frozenset({"ecs"})

# Corrected impacts, computed from sub-impacts with `correct_process_impacts`
CORRECTIONS = {
    trigram: definition["correction"]
    for trigram, definition in IMPACTS_JSON.items()
    if "correction" in definition
}

# Sub-impacts only exist while computing the corrected impacts
SUB_IMPACTS: frozenset[str] = frozenset(
    item["sub-impact"] for correction in CORRECTIONS.values() for item in correction
)

# Impacts Brightway has to compute: the ones that are neither aggregated nor
# corrected, plus the sub-impacts needed by the corrections
COMPUTED_IMPACTS: frozenset[str] = (
    frozenset(IMPACT_TRIGRAMS) - AGGREGATED_IMPACTS - frozenset(CORRECTIONS)
) | SUB_IMPACTS

main_method = settings.bw.method

# Mapping between computed impacts and Brightway method categories. Its keys
# must be exactly `COMPUTED_IMPACTS`, see `data/tests/test_impacts.py`.
impacts = {
    "acd": (main_method, "Acidification"),
    "ozd": (main_method, "Ozone depletion"),
    "cch": (main_method, "Climate change"),
    "fwe": (
        main_method,
        "Eutrophication, freshwater",
    ),
    "swe": (
        main_method,
        "Eutrophication, marine",
    ),
    "tre": (
        main_method,
        "Eutrophication, terrestrial",
    ),
    "pco": (
        main_method,
        "Photochemical ozone formation",
    ),
    "pma": (main_method, "Particulate matter"),
    "ior": (
        main_method,
        "Ionising radiation",
    ),
    "fru": (
        main_method,
        "Resource use, fossils",
    ),
    "mru": (
        main_method,
        "Resource use, minerals and metals",
    ),
    "ldu": (
        main_method,
        "Land use",
    ),
    "wtu": (
        main_method,
        "Water use",
    ),
    "etf-o": (
        main_method,
        "Ecotoxicity, freshwater - organics",
    ),
    "etf-i": (
        main_method,
        "Ecotoxicity, freshwater - inorganics",
    ),
    "etf": (
        main_method,
        "Ecotoxicity, freshwater",
    ),
    "htc": (
        main_method,
        "Human toxicity, cancer",
    ),
    "htc-o": (
        main_method,
        "Human toxicity, cancer - organics",
    ),
    "htc-i": (
        main_method,
        "Human toxicity, cancer - inorganics",
    ),
    "htn": (
        main_method,
        "Human toxicity, non-cancer",
    ),
    "htn-o": (
        main_method,
        "Human toxicity, non-cancer - organics",
    ),
    "htn-i": (
        main_method,
        "Human toxicity, non-cancer - inorganics",
    ),
}


def add_aggregated_impacts(impacts: dict[str, float]) -> dict[str, float]:
    """Add the aggregated impacts (`ecs`) to `impacts`, in place, and return it."""
    for aggregate in AGGREGATED_IMPACTS:
        impacts[aggregate] = calculate_aggregate(aggregate, impacts, FACTORS)
    return impacts


def finalize_impacts(raw_impacts: dict[str, float]) -> dict[str, float]:
    """Turn the impacts computed by Brightway (with sub-impacts) into exposed ones.

    Computes the corrected impacts from their sub-impacts (removing the latter),
    then the aggregated ones. `raw_impacts` is mutated and returned.
    """
    correct_process_impacts(raw_impacts, CORRECTIONS)
    return add_aggregated_impacts(raw_impacts)
