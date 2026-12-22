#!/usr/bin/env python3
import csv
import functools
import tempfile
from collections import defaultdict
from pathlib import Path
from zipfile import ZipFile

import bw2data
import bw2io
from bw2io.strategies import (
    # drop_unlinked_cfs,
    drop_unspecified_subcategories,
    link_iterable_by_fields,
    match_subcategories,
    normalize_biosphere_categories,
    normalize_biosphere_names,
    normalize_simapro_biosphere_categories,
    normalize_simapro_biosphere_names,
    normalize_units,
    set_biosphere_type,
)
from frozendict import frozendict

from common import brightway_patch as brightway_patch  # noqa: PLC0414
from common.impacts import impacts
from common.import_ import setup_project
from config import settings
from ecobalyse_data import s3
from ecobalyse_data.bw.strategy import balance_returned_water, noLT, uraniumFRU
from ecobalyse_data.export.land_occupation import LAND_OCCUPATION_METHOD
from ecobalyse_data.logging import logger

# Agribalyse 3.2, Ginko, WFLDB and Ecoinvent 3.9.1 carry the legacy SimaPro flow names.
# EF 3.1 1.03 renamed a number of substances.
METHOD_FLOW_SYNONYMS = {
    # Ozone depletion (emissions to air)
    "Bromomethane": "Methane, bromo-, Halon 1001",
    "Bromotrifluoromethane": "Methane, bromotrifluoro-, Halon 1301",
    "Bromochlorodifluoromethane": "Methane, bromochlorodifluoro-, Halon 1211",
    "1,1,1-Trichloroethane": "Ethane, 1,1,1-trichloro-, HCFC-140",
    # Freshwater ecotoxicity (pesticides, emissions to soil/water/air)
    "Quizalofop-ethyl": "Quizalofop ethyl ester",
    "Pyrethrins": "Pyrethrum",
    "Pyrethrin II": "Pyrethrin",
    "Flupyrsulfuron-methyl sodium": "Flupyrsulfuron-methyl",
    "Flurochloridone": "Fluorochloridone",
    # 1.03 names fluoroglycofen systematically (CAS 77501-60-1)
    # but the databases name it under its common name
    "Benzoic acid, 5-[2-chloro-4-(trifluoromethyl)phenoxy]-2-nitro-, "
    "carboxymethyl ester": "Fluoroglycofen",
    # Mecoprop-P keeps its ecotoxicity factor in 1.03 but
    # lost its human-toxicity one
    "Mecoprop": "Mecoprop-P",
    # S-metolachlor, like Mecoprop-P, has an ecotoxicity factor of its own
    # but none for human toxicity: it takes its racemic mixture's
    "Metolachlor": "Metolachlor, (S)",
    # 1.03 characterizes the salt the formulation is sold as,
    # the databases emit the cation
    "Chlormequat chloride": "Chlormequat",
    # 1.03 names these two pesticides systematically (CAS 67564-91-4 and
    # 65195-55-3), the databases under their common names
    "cis-4-[3-(p-tert-Butylphenyl)-2-methylpropyl]-2,6-dimethylmorpholine": (
        "Fenpropimorph"
    ),
    "Avermectin B1": "Abamectin",
}


def add_legacy_flow_synonyms(db):
    """Re-characterize each legacy-named biosphere flow with its modern synonym's
    factor (see METHOD_FLOW_SYNONYMS). Only fills gaps: a legacy name the 1.03 method
    already characterizes is left untouched, so no factor is ever double-counted."""
    for method in db:
        present = {(cf["name"], cf.get("categories")) for cf in method["exchanges"]}
        method["exchanges"].extend(
            {**cf, "name": METHOD_FLOW_SYNONYMS[cf["name"]]}
            for cf in list(method["exchanges"])
            if cf.get("name") in METHOD_FLOW_SYNONYMS
            and (METHOD_FLOW_SYNONYMS[cf["name"]], cf.get("categories")) not in present
        )
    return db


# EF 3.1 depletes minerals per element (ADP, ultimate reserve), but Ecoinvent/WFLDB emit
# ore-grade-specific resource flows ("Gold, Au 9.7E-4%, in mixed ore, in ground", …). The
# 1.03 method lists only a subset of those name variants, so most Copper/Gold/Silver grades
# lost their factor and mru is silently undercounted on those databases. Every grade of an
# element carries the same per-element factor, so we broadcast it to all of them.
MRU_CATEGORY = impacts["mru"][1]
# A few flows use the element symbol; their full-name twin carries the surviving factor.
MINERAL_ELEMENT_ALIASES = {
    "Cu": "Copper",
    "Ni": "Nickel",
    "Pd": "Palladium",
    "Pt": "Platinum",
}


def broadcast_mineral_grades(db):
    """Characterize every ore-grade mineral resource flow with its element's factor (taken
    from the grades the method still lists), so mru is counted whatever grade names a source
    database uses. Only fills gaps; an already-characterized flow is left untouched."""
    biosphere = bw2data.Database(settings.bw.BIOSPHERE)
    for method in db:
        if method["name"][1] != MRU_CATEGORY:
            continue
        factor_for = {}
        for cf in method["exchanges"]:
            factor_for.setdefault(cf["name"].split(",")[0].strip(), cf)
        present = {
            (cf["name"], tuple(cf.get("categories") or ()))
            for cf in method["exchanges"]
        }
        for flow in biosphere:  # ty: ignore[not-iterable]
            categories = tuple(flow.get("categories") or ())
            if (
                flow.get("type") != "emission"
                or not categories
                or categories[0] != "natural resource"
            ):
                continue
            key = (flow["name"], categories)
            if key in present:
                continue
            element = flow["name"].split(",")[0].strip()
            base = factor_for.get(element) or factor_for.get(
                MINERAL_ELEMENT_ALIASES.get(element, "")
            )
            if base is None:
                continue
            method["exchanges"].append(
                {
                    **base,
                    "name": flow["name"],
                    "categories": categories,
                }
            )
            present.add(key)
    return db


# The ecoinvent bw2io LCIA implementation characterizes land occupation through an explicit list
# of 58 flow names written in ecoinvent's own vocabulary, every one of them at factor 1.
# The databases we import are SimaPro exports: they name some lands differently.
def missing_land_occupation_cfs(flows, characterized):
    """Give a factor of 1 to every land occupation flow the method does not characterize
    yet. `flows` is an iterable of (key, name), `characterized` the set of keys the method
    already carries."""
    NON_LAND_OCCUPATION = ("sea and ocean", "benthos")
    return [
        (key, 1)
        for key, name in flows
        if name.startswith("Occupation, ")
        and key not in characterized
        and not any(sea in name for sea in NON_LAND_OCCUPATION)
    ]


def factors_by_flow_id(cfs, ids):
    """The factors a method carries, keyed by the biosphere node they characterize."""
    factors = {}
    for cf in cfs:
        flow_id = cf[0] if isinstance(cf[0], int) else ids.get(tuple(cf[0]))
        if flow_id is not None:
            factors[flow_id] = cf[1]
    return factors


def characterize_remaining_land_occupation() -> None:
    """Extend the land occupation method
    to the occupation flows of the imported databases
    Idempotent: a second run adds nothing."""
    resources = [
        flow
        for flow in bw2data.Database(settings.bw.BIOSPHERE)  # ty: ignore[not-iterable]
        if (flow.get("categories") or (None,))[0] == "natural resource"
    ]
    ids = {flow.key: flow.id for flow in resources}
    method = bw2data.Method(LAND_OCCUPATION_METHOD)  # ty: ignore[abstract-class-instantiation]
    cfs = method.load()
    added = missing_land_occupation_cfs(
        ((flow.id, flow["name"]) for flow in resources),
        set(factors_by_flow_id(cfs, ids)),
    )
    logger.info(f"-> Characterizing {len(added)} more land occupation flows")
    method.write(cfs + added)


CUBIC_METERS = {"cubic meter": 1, "kilogram": 1e-3}


def name_without_location(name, locations):
    """The name of a water flow without the region it ends with."""
    parts = name.split(", ")
    for cut in range(len(parts) - 1, 0, -1):
        if ", ".join(parts[cut:]) in locations:
            return ", ".join(parts[:cut])
    return None


def missing_regional_water_cfs(flows, factors, locations):
    """Give each water flow of a region the method does not list the factor of its name
    without a region, which the method sets to the world average.
    """
    flows = list(flows)
    per_cubic_meter = {}
    for key, name, categories, unit in flows:
        if key in factors and unit in CUBIC_METERS:
            # a name the method also writes per unit ("Water/m3") is the same water
            base = name.removesuffix("/m3").removesuffix("/kg")
            per_cubic_meter.setdefault((base, categories), {})[unit] = (
                factors[key] / CUBIC_METERS[unit]
            )

    def world_average(base, categories):
        # the method's own subcompartment first, then its whole compartment
        for scope in (categories, categories[:1]):
            known = per_cubic_meter.get((base, scope), {})
            if known:
                return known.get("cubic meter", known.get("kilogram"))
        return None

    added = []
    for key, name, categories, unit in flows:
        if key in factors or unit not in CUBIC_METERS:
            continue
        base = name_without_location(name, locations)
        amount = None if base is None else world_average(base, categories)
        if amount is not None:
            added.append((key, amount * CUBIC_METERS[unit]))
    return added


def characterize_unlisted_water_regions() -> None:
    """Extend water use to the water flows of regions the method does not list.
    Idempotent: a second run adds nothing."""
    water = [
        flow
        for flow in bw2data.Database(settings.bw.BIOSPHERE)  # ty: ignore[not-iterable]
        if flow["name"].startswith("Water")
    ]
    ids = {flow.key: flow.id for flow in water}
    method = bw2data.Method(impacts["wtu"])  # ty: ignore[abstract-class-instantiation]
    cfs = method.load()
    added = missing_regional_water_cfs(
        (
            (flow.id, flow["name"], tuple(flow["categories"]), flow["unit"])
            for flow in water
        ),
        factors_by_flow_id(cfs, ids),
        {k if isinstance(k, str) else k[1] for k in bw2data.geomapping},
    )
    logger.info(f"-> Characterizing {len(added)} more regional water flows")
    method.write(cfs + added)


def report_dropped_cfs(importer) -> None:
    in_biosphere = {flow["name"] for flow in bw2data.Database(settings.bw.BIOSPHERE)}  # ty: ignore[not-iterable]
    linked = {
        (method["name"], cf["name"])
        for method in importer.data
        for cf in method["exchanges"]
        if cf.get("input")
    }
    misplaced = [
        (method["name"], cf)
        for method in importer.data
        for cf in method["exchanges"]
        if not cf.get("input")
        and (method["name"], cf["name"]) not in linked
        and cf["name"] in in_biosphere
    ]
    if not misplaced:
        logger.info("🟢 Every substance the method and the biosphere share is counted")
        return

    report = Path("output") / f"dropped-cfs-{settings.bw.METHOD}.csv"
    report.parent.mkdir(parents=True, exist_ok=True)
    with report.open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["method", "category", "name", "categories", "unit", "amount"])
        for name, cf in sorted(misplaced, key=lambda item: (item[0], item[1]["name"])):
            writer.writerow(
                [
                    name[0],
                    name[1] if len(name) > 1 else "",
                    cf.get("name"),
                    "/".join(cf.get("categories") or ()),
                    cf.get("unit"),
                    cf.get("amount"),
                ]
            )
    logger.warning(
        f"⚠️ {len(misplaced)} characterization factors name a substance the biosphere has, "
        f"on a compartment that reaches none of its flows. Those substances will not be "
        f"counted. See {report}"
    )


def remember_simapro_name(db):
    """Keep the name a factor arrived with, so a collision can name the rename that
    caused it instead of only the flow it landed on."""
    for method in db:
        for cf in method["exchanges"]:
            cf.setdefault("simapro name", cf["name"])
    return db


def colliding_cfs(importer) -> dict:
    grouped = defaultdict(lambda: defaultdict(list))
    for method in importer.data:
        for cf in method["exchanges"]:
            key = (method["name"], cf["name"], tuple(cf.get("categories") or ()))
            grouped[key][cf["amount"]].append(cf.get("simapro name", cf["name"]))
    return {key: dict(values) for key, values in grouped.items() if len(values) > 1}


def report_colliding_cfs(importer) -> None:
    """Refuse to write a method whose factors would silently multiply a substance."""
    collisions = colliding_cfs(importer)
    if not collisions:
        logger.info("🟢 No flow carries two disagreeing characterization factors")
        return

    # The same merge shows up once per subcategory, so report it by the names that
    # collide rather than by flow: that is the list of renames to fix.
    by_merge: dict[tuple[str, tuple[str, ...]], dict[float, list[str]]] = {}
    for (_method_name, name, _categories), values in collisions.items():
        sources = tuple(
            sorted({source for names in values.values() for source in names})
        )
        by_merge.setdefault((name, sources), values)
    for (name, sources), values in sorted(by_merge.items()):
        logger.error(
            f"    {list(sources)} all become {name!r}, factors {sorted(values)}"
        )
    raise ValueError(
        f"{len(collisions)} flows would carry several disagreeing characterization "
        f"factors, and every score of those substances would be multiplied. Fix the "
        f"renames in data/simapro-biosphere.json that merge them, then import again."
    )


def import_method():
    """
    Import file at path `datapath` linked to biosphere named `dbname`
    """

    logger.debug(
        f"{settings.bw.BIOSPHERE} size: {len(bw2data.Database(settings.bw.BIOSPHERE))}"  # ty: ignore[invalid-argument-type]
    )
    logger.info(f"🟢 Importing {settings.dbfiles.METHOD}")
    datapath = s3.get_file(settings.dbfiles.METHOD, settings.dbfiles.METHOD_MD5)
    # unzip
    with tempfile.TemporaryDirectory() as tempdir:
        logger.debug(f"-> Extracting the zip file {datapath}")
        with ZipFile(datapath) as zf:
            extracted_fn = zf.extract(zf.namelist()[0], tempdir)
            logger.debug(f"-> Extracted the zip file as {extracted_fn}")

            ef = bw2io.importers.SimaProLCIACSVImporter(
                extracted_fn, biosphere=settings.bw.BIOSPHERE
            )

            ef.statistics()

            ef.strategies = [  # ty: ignore[invalid-assignment]
                normalize_units,
                set_biosphere_type,
                drop_unspecified_subcategories,
                functools.partial(normalize_biosphere_categories, lcia=True),
                functools.partial(normalize_biosphere_names, lcia=True),
                normalize_simapro_biosphere_categories,
                remember_simapro_name,
                normalize_simapro_biosphere_names,
                add_legacy_flow_synonyms,
                broadcast_mineral_grades,
                functools.partial(
                    link_iterable_by_fields,
                    other=(
                        obj
                        for obj in bw2data.Database(ef.biosphere_name)  # ty: ignore[not-iterable]
                        if obj.get("type") in ("emission", "natural resource")
                    ),
                    kind="biosphere",
                ),
                functools.partial(
                    match_subcategories, biosphere_db_name=ef.biosphere_name
                ),
            ]
            ef.strategies.append(noLT)
            ef.strategies.append(uraniumFRU)
            ef.strategies.append(balance_returned_water)
            ef.apply_strategies()
            logger.debug(f"biosphere3 size: {len(bw2data.Database('biosphere3'))}")  # ty: ignore[invalid-argument-type]
            ef.statistics()

            # ef.write_excel(METHODNAME)
            # drop CFs which are not linked to a biosphere substance
            # But report them rather than drop them quietly.
            report_dropped_cfs(ef)
            ef.drop_unlinked()
            # Report before the deduplication below drops the name each factor arrived with.
            report_colliding_cfs(ef)
            # Remove duplicates in exchanges, ignoring that name: several names merged
            # onto one flow by one factor must collapse back to a single factor, or
            # bw2calc sums them and multiplies the substance.
            for m in ef.data:
                m["exchanges"] = [
                    dict(f)
                    for f in {
                        frozendict({k: v for k, v in d.items() if k != "simapro name"})
                        for d in m["exchanges"]
                    }
                ]

            ef.write_methods(overwrite=True)
    logger.info(f"🟢 Finished importing {settings.bw.METHOD}")


if __name__ == "__main__":
    setup_project()

    # Always reimport. Importing a database adds elementary flows to the biosphere, and
    # a method written before them characterizes none of them. Skipping the reimport
    # because the method happens to exist is how a stale method silently stops counting
    # the substances a freshly imported database emits.
    import_method()
    characterize_remaining_land_occupation()
    characterize_unlisted_water_regions()
