#!/usr/bin/env python3
"""
Consistency checks on json files.
To add a new check define a new function and set it in the CHECKS dict
"""

# FIXME the currently loaded BAFU DB in Brightway has an incorrect name.
# This will be fixed with the next BAFU update
BAFU_BW_DB_NAME = "BAFU 2025v2"
BAFU_LCI_CAT_DIR_NAME = "bafu-2026-1"

# FIXME (20261104) we need to create or improve schemas for all json files
# and enforce validity

import json
import re
import sys
import tempfile
import uuid
from collections import Counter
from pathlib import Path

from config import DATA_ROOT_DIR, TESTS_FIXTURE_DIR
from ecobalyse_data.export.food import Scenario, scenario


def duplicate_across_records(filename, content, key):
    """Duplicate check across all lci_catalog for `key`"
    ie check if alias `pineapple-default` is unique"""
    values = [act[key] for act in content if key in act]
    counter = Counter(values)
    duplicates = [name for name, count in counter.items() if count > 1 and name]
    if duplicates:
        raise AssertionError(f"Duplicate {key} in {filename}: " + ", ".join(duplicates))


def duplicate_within_value(filename, content, key):
    """Duplicate check for each lci_catalog inside a `key`
    ie check if  "categories": ["material","ingredient", "material"] has duplicates"""
    for act in content:
        counter = Counter(act[key])
        duplicates = [name for name, count in counter.items() if count > 1 and name]
        if duplicates:
            raise AssertionError(
                f"Duplicate {key} in {filename} in {act['alias']}: "
                + ", ".join(duplicates)
            )


def duplicate_alias_in_metadata(filename, content):
    "Duplicate alias check in metadata"
    all_aliases = []

    for activity in content:
        # Collect aliases from metadata only (not top-level)
        metadata = activity.get("metadata") or []
        for meta in metadata:
            if meta.get("alias"):
                scopes_str = ",".join(meta.get("scopes", []))
                all_aliases.append(
                    (
                        meta["alias"],
                        meta.get(
                            "displayName",
                            activity.get("displayName", "unknown"),
                        ),
                        f"metadata[{scopes_str}]",
                    )
                )

    # Check for duplicates
    alias_values = [alias for alias, _, _ in all_aliases]
    counter = Counter(alias_values)
    duplicates = [alias for alias, count in counter.items() if count > 1 and alias]

    if duplicates:
        # Build detailed error message
        error_lines = []
        for dup_alias in duplicates:
            occurrences = [
                f"{display_name} ({location})"
                for alias, display_name, location in all_aliases
                if alias == dup_alias
            ]
            error_lines.append(f"  '{dup_alias}': {', '.join(occurrences)}")

        raise AssertionError(
            f"Duplicate aliases in metadata in {filename}:\n" + "\n".join(error_lines)
        )


def metadata_consistency(filename, activities):
    """
    Check that metadata and scope are consistent in the lci_activity/* files.
    A metadata item can't reference a scope not in activity["scopes"]
    """
    for activity in activities:
        metadata = activity.get("metadata") or []
        activity_scopes = set(activity["scopes"])
        for item in metadata:
            metadata_scopes = set(item.get("scopes", []))
            if not metadata_scopes <= activity_scopes:
                extra = metadata_scopes - activity_scopes
                raise AssertionError(
                    f"Inconsistent metadata-scopes for object {activity['displayName']} in {filename}: metadata item scopes {extra} not in activity scopes {activity_scopes}"
                )


def material_types_consistency(filename, content):
    """If an activity is a material, it should have only one material_types."""

    def check_material_types(categories: list[str]) -> None:
        if "material" in categories:
            material_types = [
                cat for cat in categories if cat.startswith("material_type:")
            ]
            if len(material_types) > 1:
                raise AssertionError(
                    f"Several material_types defined in material `{activity['alias']}` ({activity['id']})"
                )

    for activity in content:
        categories = activity.get("categories", [])
        check_material_types(categories)
        for metadata in activity.get("metadata", []):
            categories = metadata.get("categories", [])
            check_material_types(categories)


def custom_source_consistency(filename, activities):
    """
    Check that source = "Ecobalyse_manual_lcia" if and only if impacts are present
    """
    for activity in activities:
        source = activity["source"]
        display_name = activity["displayName"]
        if "impacts" in activity and source != "Ecobalyse_manual_lcia":
            raise AssertionError(
                f"Manual LCIA source inconsistency : activity {display_name} has hardcoded impacts but source is not 'Ecobalyse_manual_lcia' (source = {source})"
            )
        elif "impacts" not in activity and source == "Ecobalyse_manual_lcia":
            raise AssertionError(
                f"Manual LCIA source inconsistency : activity {display_name} has source = 'Ecobalyse_manual_lcia' but no hardcoded impacts"
            )


def source_path_consistency(activity: dict, activity_path: Path):
    """
    Check that the activities are in the directory corresponding to their source
    """
    source = activity["source"]
    # FIXME this won’t be necessary when BAFU gets next updated.
    if source == BAFU_BW_DB_NAME:
        expected_parent = BAFU_LCI_CAT_DIR_NAME
    else:
        expected_parent = re.sub(r" |\.", "-", source.lower())
    actual_parent = str(activity_path.parent)
    if actual_parent != expected_parent:
        raise AssertionError(
            f"LCI source/path inconsistency: {activity_path} has source = '{source}' but is in the '{actual_parent}' folder"
        )


def invalid_uuid(filename, content, key):
    "Invalid UUID check"
    invalid_uuids = []
    for obj in content:
        try:
            uuid.UUID(obj.get(key))
        except ValueError:
            invalid_uuids.append(f"Invalid UUID: '{obj[key]}' in {filename}\n")
            continue
        except TypeError:
            invalid_uuids.append(f"Missing UUID in {filename}: {obj}\n")
            continue

    if invalid_uuids:
        raise AssertionError("".join(invalid_uuids))


def missing(filename, content, key):
    "Missing check"
    missing_items = []
    for obj in content:
        if key not in obj or not obj[key]:
            missing_items.append(f"Missing '{key}' in {filename}:")
            missing_items.append(f"    {obj}")

    if missing_items:
        raise AssertionError("\n".join(missing_items))


def alias_syntax(filename, content, key):
    "Alias syntax check (lowercase, digits and hyphens only)"
    alias_pattern = re.compile(r"^[a-z0-9-]+$")
    invalid_aliases = []
    for obj in content:
        alias = obj.get(key)
        if alias and not alias_pattern.match(alias):
            invalid_aliases.append(
                f"Invalid alias syntax '{alias}' for '{obj.get('displayName', obj.get('newName', 'unknown'))}' in {filename}"
            )

    if invalid_aliases:
        raise AssertionError("\n".join(invalid_aliases))


def check_ingredient_densities(filename, content, key):
    """check the ingredientDensity is strictly positive"""
    wrong = []
    for obj in content:
        if "ingredient" in obj.get("categories"):
            for metadata in obj.get("metadata", []):
                if "food" not in metadata.get("scopes", []):
                    continue
                if metadata.get("ingredientDensity", 0) <= 0:
                    wrong.append(
                        f"Wrong or missing '{key}' for `{obj['displayName']}` in {filename}"
                    )

    if wrong:
        raise AssertionError("\n".join(wrong))


def check_scenario(filename, content, key):
    """Check scenario consistency"""
    errors = []
    for obj in content:
        if "ingredient" not in obj["categories"]:
            continue
        if not obj.get("ingredientCategories"):
            continue
        # scenario must be there and
        # computed scenario must be the same as stored scenario
        # (at least for now)
        if "scenario" not in obj:
            errors.append(f"No scenario found for `{obj['displayName']}` in {filename}")
        else:
            if obj["scenario"] not in list(Scenario):
                errors.append(
                    f"Wrong scenario: `{obj['scenario']}` for `{obj['displayName']}`"
                )
            if obj.get("scenario") != scenario(obj):
                errors.append(
                    f"Wrong scenario for `{obj['displayName']}` in {filename}"
                )
        # organic scenario is kind of redundant with organic category
        # but check it anyway
        if (
            scenario(obj) == Scenario.ORGANIC
            and "organic" not in obj["ingredientCategories"]
        ):
            errors.append(
                f"The 'ingredientCategories' should contain 'organic' for `{obj['displayName']}` in {filename}"
            )

    if errors:
        raise AssertionError("\n".join(errors))


def check_all(checks_by_file, content_checks_by_file=None):
    for filename, checks_by_key in checks_by_file.items():
        print(f"Checking {filename}")
        with open(DATA_ROOT_DIR / filename) as f:
            content = json.load(f)

            # Run content-level checks (no specific key)
            if content_checks_by_file and filename in content_checks_by_file:
                for function in content_checks_by_file[filename]:
                    function(filename, content)
                    print("  OK: " + function.__doc__)

            # Run key-specific checks
            for key, checks in checks_by_key.items():
                for function in checks:
                    function(filename, content, key)
                    print("  OK: " + function.__doc__ + f" for key '{key}'")
    print("== All checks passed ==")


def creation_alias_matches_export_alias(activities_fp):
    """Check that creation aliases in custom_lci.json match export aliases in lci_catalog/__alias__.json.

    For each activity in lci_catalog/* whose activityName contains {{alias}},
    the alias inside {{...}} must match the activity.alias,
    and must correspond to an entry in custom_lci.json.
    """
    with open(DATA_ROOT_DIR / "custom_lci.json") as f:
        atc = json.load(f)
    activities = json.load(activities_fp)

    atc_aliases = {entry["alias"] for entry in atc}
    errors = []

    # Live animal activities intentionally reuse a created process (with its
    # {{creation_alias}}) but are exported under their own alias.
    alias_mismatch_exceptions = {
        "broiler-br-max-live",
        "broiler-fr-feed-live",
        "broiler-fr-organic-live",
        "broiler-default",
        "beef-organic",
        "broiler-organic",
        "lamb-organic",
        "pork-organic",
        "pork-default",
    }

    for activity in activities:
        activity_name = activity.get("activityName", "")
        match = re.search(r"\{\{(.+?)\}\}", activity_name)
        if not match:
            continue

        creation_alias = match.group(1)
        export_alias = activity["alias"]

        if (
            creation_alias != export_alias
            and export_alias not in alias_mismatch_exceptions
        ):
            errors.append(
                f"Alias mismatch for '{activity.get('displayName', 'unknown')}': "
                f"creation alias '{{{{{creation_alias}}}}}' != export alias '{export_alias}'"
            )

        if creation_alias not in atc_aliases:
            errors.append(
                f"Creation alias '{creation_alias}' in activityName of "
                f"'{activity.get('displayName', 'unknown')}' not found in custom_lci.json"
            )

    if errors:
        raise AssertionError(
            "Creation/export alias inconsistencies:\n" + "\n".join(errors)
        )
    print("  OK: Creation alias matches export alias")


def _concat_lci(activities_file_path: Path):
    activities = []
    for lci_path in activities_file_path.glob("*/*.json"):
        if lci_path.is_file():
            with open(lci_path, "r") as file:
                activity = json.load(file)
                activity["alias"] = lci_path.stem
                activities.append(activity)
    return activities


def test():
    LCI_DIR = DATA_ROOT_DIR / "lci_catalog"
    with tempfile.NamedTemporaryFile(
        mode="w+", prefix="activities-"
    ) as activities_temp:
        json.dump(_concat_lci(LCI_DIR), activities_temp)
        activities_temp.seek(0)

        with tempfile.NamedTemporaryFile(
            mode="w+", prefix="test-activities-"
        ) as test_activities_temp:
            json.dump(
                _concat_lci(TESTS_FIXTURE_DIR / "lci_catalog"), test_activities_temp
            )
            test_activities_temp.seek(0)

            # Key-specific checks: validate specific fields
            CHECKS = {
                "custom_lci.json": {
                    "alias": (duplicate_across_records, missing, alias_syntax),
                    "newName": (duplicate_across_records, missing),
                },
                activities_temp.name: {
                    "id": (duplicate_across_records, invalid_uuid, missing),
                    "displayName": (duplicate_across_records,),
                    "alias": (duplicate_across_records, alias_syntax),  # TODO
                    "scenario": (check_scenario,),
                    "ingredientDensity": (check_ingredient_densities,),
                    "categories": (duplicate_within_value,),
                },
                "tests/custom_lci.json": {
                    "alias": (duplicate_across_records, alias_syntax),
                    "newName": (duplicate_across_records, missing),
                },
                test_activities_temp.name: {
                    # "displayName": (duplicate,),
                    "alias": (duplicate_across_records, alias_syntax),  # TODO
                },
                "../public/data/food/ingredients.json": {
                    "id": (duplicate_across_records, invalid_uuid, missing),
                    "alias": (missing, duplicate_across_records, alias_syntax),
                    "name": (missing, duplicate_across_records),
                },
                "export/processes_legacy.json": {
                    "id": (duplicate_across_records, invalid_uuid, missing),
                    "displayName": (duplicate_across_records,),
                    "categories": (duplicate_within_value,),
                },
                "export/processes_generic.json": {
                    "id": (duplicate_across_records, invalid_uuid, missing),
                    "displayName": (duplicate_across_records,),
                    "categories": (duplicate_within_value,),
                },
                "../public/data/processes.json": {
                    "id": (duplicate_across_records, invalid_uuid, missing),
                    "categories": (duplicate_within_value,),
                },
                "../public/data/textile/materials.json": {
                    "id": (duplicate_across_records, missing),
                    "name": (missing,),
                    "processId": (missing, duplicate_across_records, invalid_uuid),
                },
            }

            # Content-level checks: validate relationships across the entire content
            CONTENT_CHECKS = {
                activities_temp.name: (
                    metadata_consistency,
                    material_types_consistency,
                    custom_source_consistency,
                    duplicate_alias_in_metadata,
                ),
            }

            check_all(CHECKS, CONTENT_CHECKS)
            creation_alias_matches_export_alias(activities_temp)

    # FIXME Plan some refactorization here; tests until now were run on an aggregation
    # of all activity files (which is mainly a remnant of the time when they
    # were all stored in a unique file).
    # For this particular test, though, we need to check the path of the real file

    for lci in LCI_DIR.glob("*/*.json"):
        activity_relative_path = lci.relative_to(LCI_DIR)
        with open(lci) as fd:
            activity = json.load(fd)
            source_path_consistency(activity, activity_relative_path)


if __name__ == "__main__":
    print("Running consistency tests on json files...")
    try:
        test()
        print("\n🎉 All checks have passed!")
    except AssertionError as e:
        print(f"\n❌ Test failed: {e}")
        sys.exit(1)
