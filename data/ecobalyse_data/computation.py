#!/usr/bin/env python3

import json
import math
import urllib.parse

import bw2calc
import bw2calc.errors
import bw2data
import requests
from bw2data import get_multilca_data_objs
from bw2data.project import projects

from common import (
    bytrigram,
    fix_unit,
    spproject,
)
from common.impacts import add_aggregated_impacts, finalize_impacts
from common.impacts import impacts as impacts_py
from config import settings
from ecobalyse_data.bw.search import search_lci_activity
from ecobalyse_data.logging import logger
from models.lci import LciActivity
from models.process import ComputedBy, Impacts, Process

# Init BW project
projects.set_current(settings.bw.project)
available_bw_databases = ", ".join(bw2data.databases)


def check_duplicate_activities(activities: list[LciActivity]) -> None:
    """
    Check for duplicate activities based on source + activityName + location.
    Raises ValueError if duplicates are found.
    """
    keys = []
    for activity in activities:
        # Skip activities with hardcoded impacts (source = "Ecobalyse_manual_lcia") as they don't reference a BW activity
        if activity.has_hardcoded_impacts:
            continue
        key = (activity.source.value, activity.activity_name, activity.location)
        keys.append((key, activity.display_name))

    key_counts = {}
    for key, _ in keys:
        key_counts[key] = key_counts.get(key, 0) + 1

    duplicates = [(key, count) for key, count in key_counts.items() if count > 1]

    if duplicates:
        error_messages = []
        for key, count in duplicates:
            source, activity_name, location = key
            # Find displayNames for this duplicate key
            display_names = [dn for k, dn in keys if k == key]
            error_messages.append(
                f"  - source='{source}', activityName='{activity_name}', location='{location}' "
                f"appears {count} times with displayNames: {display_names}"
            )
        raise ValueError(
            "Duplicate activities found in the lci files:\n" + "\n".join(error_messages)
        )


def compute_process_for_bw_activity(bw_activity) -> Process:
    """Compute a process when we have only have a brightway activity (bw_activity),
    no activity from the LCI catalog"""

    (computed_by, impacts) = compute_impacts(bw_activity)

    process = activity_to_process_with_impacts(
        # Create a minimal activity since we only have a bw_activity
        # the id here is a placeholder
        # Not validated: the source can be any Brightway database here
        activity=LciActivity.model_construct(
            id="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            display_name=bw_activity.get("name", "Unknown activity"),
            source=bw_activity.get("database"),
            scopes=[],
            categories=bw_activity.get("categories", []),
        ),
        impacts=impacts,
        computed_by=computed_by,
        bw_activity=bw_activity,
    )

    return process


def compute_process_for_activity(activity: LciActivity, bw_activity) -> Process:
    """Compute a process when we have an activity of the LCI catalog and a brightway activity (bw_activity)"""
    if activity.impacts:
        # Impacts are harcoded, we just need to compute the agregated impacts
        computed_by = ComputedBy.hardcoded
        impacts = Impacts(add_aggregated_impacts(dict(activity.impacts)))
    else:
        (computed_by, impacts) = compute_impacts(
            bw_activity, demand_amount=_demand_amount_for(activity, bw_activity)
        )

    process = activity_to_process_with_impacts(
        activity=activity,
        impacts=impacts,
        computed_by=computed_by,
        bw_activity=bw_activity,
    )

    return process


def _demand_amount_for(activity: LciActivity, bw_activity):
    """Amount of the Brightway activity to compute the impacts of one unit.

    For packaging systems counted by item, use the production amount as demand
    to compute impacts for 1 item (e.g. 1 packaging system: pot + lid + cardboard
    tray). Example: "Rillettes, 220g | Packaging System, N0, All, PP pot {FR} U"
    has production_amount=0.22 kg, the amount of rillettes it contains. We want
    the impacts of 1 packaging system packaging 220g of rillettes, not of the
    packaging of 1 kg of rillettes.

    Otherwise, use the sign of the production amount: some processes have a
    negative one (e.g. waste treatment processes that consume 1 kg of waste
    rather than produce it).
    """
    production_amount = bw_activity["production amount"]
    if activity.is_packaging_item:
        return production_amount
    return math.copysign(1, production_amount)


def compute_brightway_impacts_batch(
    bw_activities,
    demand_amounts,
    chunk_size: int = 50,
) -> dict:
    """Compute raw (uncorrected, no subimpacts, no aggregate) brightway impacts for many
    activities at once via MultiLCA. Returns {bw_activity.id: {impact_key: float}}.

    Matches compute_brightway_impacts numerically: each demand is {act.id: demand_amount}.
    Chunked because MultiLCA's spsolve degrades past ~200 demands."""
    method_config = {"impact_categories": [tuple(m) for m in impacts_py.values()]}
    method_to_key = {tuple(m): k for k, m in impacts_py.items()}

    out = {}
    total = len(bw_activities)
    for i in range(0, len(bw_activities), chunk_size):
        chunk_acts = bw_activities[i : i + chunk_size]
        chunk_amts = demand_amounts[i : i + chunk_size]
        logger.info(
            f"-> compute brightway impacts: chunk {i // chunk_size + 1}/"
            f"{(total + chunk_size - 1) // chunk_size} ({len(chunk_acts)} activities)"
        )
        # Use the bw_activity id as the demand key (string).
        demands = {str(a.id): {a.id: amt} for a, amt in zip(chunk_acts, chunk_amts)}
        data_objs = get_multilca_data_objs(
            functional_units=demands, method_config=method_config
        )
        mlca = bw2calc.MultiLCA(
            demands=demands, method_config=method_config, data_objs=data_objs
        )
        mlca.lci()
        mlca.lcia()
        per_demand: dict = {a.id: {} for a in chunk_acts}
        for (method_t, fu_name), ci in mlca.characterized_inventories.items():
            act_id = int(fu_name)
            per_demand[act_id][method_to_key[tuple(method_t)]] = float(
                f"{ci.sum():.10g}"
            )
        out.update(per_demand)
    return out


def compute_processes_for_activities(activities: list[LciActivity]) -> list[Process]:
    # Check for duplicate activities before processing
    check_duplicate_activities(activities)

    processes: list[Process] = []

    index = 1
    total = len(activities)

    computation_parameters = []
    logger.info("Preparing processes from activities")
    for activity in activities:
        logger.debug(
            f"-> [{index}/{total}] Preparing parameters for '{activity.display_name}'"
        )
        index += 1

        # Only need to search if impacts aren't hardcoded
        bw_activity = (
            {} if activity.has_hardcoded_impacts else search_lci_activity(activity)
        )

        computation_parameters.append(
            # Parameters of the `compute_process_for_activity` function
            (activity, bw_activity)
        )

    # Batch all non-hardcoded BW computations through MultiLCA.
    # This is dramatically faster than per-activity LCA (~10x in benchmarks) because
    # the technosphere matrix is built once per chunk and the linear system is solved
    # for many demands and impact categories at once.
    batch_indices = []
    batch_acts = []
    batch_amts = []
    for idx, params in enumerate(computation_parameters):
        activity, bw_activity = params
        if activity.has_hardcoded_impacts or not bw_activity:
            continue
        batch_indices.append(idx)
        batch_acts.append(bw_activity)
        batch_amts.append(_demand_amount_for(activity, bw_activity))

    batched_raw = {}
    if batch_acts:
        logger.info(
            f"Computing brightway impacts in batch via MultiLCA ({len(batch_acts)} activities)"
        )
        batched_raw = compute_brightway_impacts_batch(batch_acts, batch_amts)

    batched_set = set(batch_indices)

    for idx, parameters in enumerate(computation_parameters):
        if idx in batched_set:
            activity, bw_activity = parameters
            raw = batched_raw.get(bw_activity["id"])
            if raw is None:
                # Fallback to per-activity if batch lost it for any reason.
                processes.append(compute_process_for_activity(*parameters))
                continue
            process = activity_to_process_with_impacts(
                activity=activity,
                impacts=Impacts(finalize_impacts(dict(raw))),
                computed_by=ComputedBy.brightway,
                bw_activity=bw_activity,
            )
            processes.append(process)
        else:
            processes.append(compute_process_for_activity(*parameters))

    return processes


def compute_impacts(
    bw_activity,
    demand_amount=None,
) -> tuple[ComputedBy | None, Impacts | None]:
    try:
        logger.debug(f"-> Getting impacts from BW for {bw_activity}")
        impacts = compute_brightway_impacts(bw_activity, demand_amount)

        return (ComputedBy.brightway, Impacts(finalize_impacts(impacts)))

    except bw2calc.errors.BW2CalcError as e:
        logger.error(f"-> Impossible to compute impacts in Brightway for {bw_activity}")
        logger.exception(e)
        return (None, None)


def compute_brightway_impacts(activity, demand_amount=None):
    results = {}
    # Some processes have negative production amounts (e.g., waste treatment processes that
    # consume 1 kg of waste rather than produce it). We need to get the sign of the production
    # amount to properly normalize impacts to 1 unit of the process.
    # Using sign function: (x > 0) - (x < 0) returns 1 for positive, -1 for negative, 0 for zero
    if demand_amount is None:
        demand_amount = (activity["production amount"] > 0) - (
            activity["production amount"] < 0
        )
    lca = bw2calc.LCA({activity: demand_amount})
    lca.lci()
    for key, method in impacts_py.items():
        lca.switch_method(method)
        lca.lcia()
        results[key] = float(f"{lca.score:.10g}")
        logger.debug(f"{activity}  {key}: {lca.score}")

    return results


def compute_simapro_impacts(activity, method):
    project, library = spproject(activity)
    name = (
        activity["name"]
        if project != "WFLDB"
        # TODO this should probably done through disabling a strategy
        else f"{activity['name']}/{activity['location']} U"
    )
    strprocess = urllib.parse.quote(name, encoding=None, errors=None)
    project = urllib.parse.quote(project, encoding=None, errors=None)
    library = urllib.parse.quote(library, encoding=None, errors=None)
    method = urllib.parse.quote(method, encoding=None, errors=None)
    api_request = f"http://simapro.ecobalyse.fr:8000/impact?process={strprocess}&project={project}&library={library}&method={method}"
    logger.debug(f"SimaPro API request: {api_request}")

    try:
        response = requests.get(api_request)
    except requests.exceptions.ConnectTimeout:
        logger.warning("SimaPro did not answer! Is it started?")
        return {}

    try:
        json_content = json.loads(response.content)

        # If Simapro doesn't return a dict, it's most likely an error
        # (project not found) Don't do anything and return None,
        # BW will be used as a replacement
        if isinstance(json_content, dict):
            return bytrigram(impacts_py, json_content)
    except ValueError:
        pass

    return {}


def get_mass_per_unit(activity: LciActivity, bw_activity) -> float | None:
    """
    Get the mass per unit for an activity.

    For packaging activities with unit "item", extract the mass from the
    PACKAGING_SYSTEM_G parameter in the Brightway activity.
    Otherwise, use the massPerUnit from the activity.
    """
    if activity.mass_per_unit:
        return activity.mass_per_unit

    if activity.is_packaging_item and bw_activity:
        parameters = bw_activity._data.get("parameters", {})

        if "PACKAGING_SYSTEM_G" in parameters:
            return parameters["PACKAGING_SYSTEM_G"].get("amount") / 1000
        elif "PACKAGING_SYSTEM_KG" in parameters:
            return parameters["PACKAGING_SYSTEM_KG"].get("amount")
        else:
            raise ValueError(
                f"Packaging activity with unit 'item' missing PACKAGING_SYSTEM_G or PACKAGING_SYSTEM_KG: {bw_activity}"
            )
    return None


def activity_to_process_with_impacts(
    activity: LciActivity,
    impacts: Impacts | None,
    computed_by: ComputedBy | None,
    bw_activity=None,
) -> Process:
    if bw_activity is None:
        bw_activity = {}
    unit = fix_unit(bw_activity.get("unit"))

    bw_activity["unit"] = unit

    return Process(
        # Some hardcoded activities (when source = Ecobalyse_manual_lcia) don't
        # have a bw_activity
        activity_name=bw_activity.get(
            "name", "This process is not linked to a Brightway activity"
        ),
        bw_activity=bw_activity,
        categories=activity.categories,
        # SimaPro imports store it as `Comment`, EcoSpold imports as `comment`
        comment=activity.comment
        or bw_activity.get("Comment")
        or bw_activity.get("comment", ""),
        computed_by=computed_by,
        display_name=activity.display_name,
        elec_kwh=activity.elec_kwh or 0,
        heat_mj=activity.heat_mj or 0,
        id=activity.id,
        impacts=impacts,
        location=bw_activity.get("location") or activity.location or None,
        mass_per_unit=get_mass_per_unit(activity, bw_activity),
        scopes=activity.scopes,
        source=activity.source,
        unit=activity.unit or bw_activity.get("unit"),
        qty_variation_ratio=activity.qty_variation_ratio
        if activity.qty_variation_ratio is not None
        else bw_activity.get("qtyVariationRatio", 1),
    )
