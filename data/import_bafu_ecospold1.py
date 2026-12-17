#!/usr/bin/env python3

"""Import BAFU from its own EcoSpold 1 package rather than from a SimaPro CSV export.

The two are the same database seen through two exporters, and they do not name flows the
same way. Measured on the raw names, before any normalization: the native names are
ecoinvent flows for 86.9% of the biosphere exchanges, SimaPro's for 69.0%. SimaPro writes
`Chromium (VI)`, `Copper, ion` and `Zinc (II)` where the package writes `Chromium VI`,
`Copper` and `Zinc`, so most of `simapro-biosphere.json` has no object here.
"""

import functools
import zipfile
from pathlib import Path

import bw2data
from bw2io.importers import SingleOutputEcospold1Importer
from bw2io.strategies import (
    assign_only_product_as_production,
    clean_integer_codes,
    drop_unspecified_subcategories,
    migrate_datasets,
    migrate_exchanges,
    normalize_biosphere_categories,
    normalize_biosphere_names,
    normalize_simapro_biosphere_categories,
    normalize_simapro_biosphere_names,
    normalize_units,
    set_code_by_activity_hash,
    strip_biosphere_exc_locations,
    update_ecoinvent_locations,
)

from common import brightway_patch as brightway_patch  # noqa: PLC0414
from common.bw.ecospold1 import (
    LAND_CLASSES,
    UNIT_MIGRATION,
    UNSTATED_ORIGINS,
    capitalize_compartments,
    fix_reference_units,
    locate_suppliers_by_number,
    register_unit_migration,
    rename_flows,
    repair,
    stop_validating_ecospold1,
)
from common.import_ import link_and_write, setup_project
from config import settings
from ecobalyse_data import s3
from ecobalyse_data.logging import logger

# The two `simapro` strategies are here despite their name. Neither is about SimaPro: one
# maps the ecoinvent 2 compartment vocabulary (`Emissions to air/high. pop.`) and the
# other the ecoinvent 2 substance names (`1-Butanol` to `Butanol`), and openLCA wrote both
# into this package. Measured on BAFU 2025 v2, the compartments take the flows that have
# to be fabricated from 2678 to 1114, and the names from 1114 to 1002.
#
# What genuinely does not belong is the rest of the SimaPro chain: there is no `{CH} U`
# suffix to split here, and no product/activity naming to take apart.

# `normalize_units` only renames: it turns `Bq` into `Becquerel` and leaves it there,
# a thousand times smaller than the `kilo Becquerel` the method characterizes. The
# conversions live in a migration, which the SimaPro importer applies and the EcoSpold 1
# one does not. Without one, 1180 radionuclide exchanges of the package are counted as
# zero. bw2io's own table cannot be used as it stands: see `common.bw.ecospold1`.
UNIT_MIGRATIONS = [
    functools.partial(migrate_datasets, migration=UNIT_MIGRATION),
    functools.partial(migrate_exchanges, migration=UNIT_MIGRATION),
]

# Defects of the BAFU 2026 v1 package itself, not of EcoSpold 1. Each correction does
# nothing on a package without the defect, and logs how many datasets or inputs it
# changed: when a new version of the package brings that to zero, drop it from here.
PACKAGE_DEFECTS = [
    fix_reference_units,
    functools.partial(rename_flows, names=UNSTATED_ORIGINS),
    locate_suppliers_by_number,
]

STRATEGIES = [
    normalize_units,
    *UNIT_MIGRATIONS,
    update_ecoinvent_locations,
    assign_only_product_as_production,
    *PACKAGE_DEFECTS,
    # Keyed on the raw compartment, and must run before `normalize_biosphere_names` renames
    # these flows away from their factor.
    functools.partial(rename_flows, names=LAND_CLASSES),
    # The `number` attribute of an EcoSpold 1 dataset is only unique within its file.
    clean_integer_codes,
    drop_unspecified_subcategories,
    strip_biosphere_exc_locations,
    capitalize_compartments,
    normalize_simapro_biosphere_categories,
    normalize_biosphere_categories,
    normalize_biosphere_names,
    normalize_simapro_biosphere_names,
    functools.partial(set_code_by_activity_hash, overwrite=True),
]


def repair_package(source: Path, target: Path) -> int:
    """Copy the package, making each dataset readable on the way. See `common.bw.ecospold1`."""
    datasets = sorted(source.glob("*.xml"))
    if not datasets:
        raise FileNotFoundError(f"no EcoSpold 1 dataset in {source}")
    for dataset in datasets:
        (target / dataset.name).write_text(
            repair(dataset.read_text(encoding="utf-8")), encoding="utf-8"
        )
    return len(datasets)


def import_bafu_ecospold1(
    database_s3_key: str,
    database_md5: str,
    dbname: str,
) -> None:
    stop_validating_ecospold1()
    register_unit_migration()

    local_path = s3.get_file(database_s3_key, database_md5)
    ecospold_folder_path = local_path.parent / local_path.stem

    if not ecospold_folder_path.is_dir():
        logger.debug(f"-> Extracting BAFU zip file to {ecospold_folder_path}")
        with zipfile.ZipFile(local_path) as zf:
            zf.extractall(ecospold_folder_path.parent)
        assert ecospold_folder_path.is_dir()

    repaired = Path(ecospold_folder_path)
    logger.info(f"🟢 Repairing {ecospold_folder_path}")
    count = repair_package(ecospold_folder_path, repaired)
    logger.info(f"🟢 Importing {count} datasets into {dbname}")

    # Single process: a dataset the extractor refuses raises inside the worker, and
    # the pool loses the message trying to pickle it, so the reason is never seen.
    database = SingleOutputEcospold1Importer(str(repaired), dbname, use_mp=False)

    database.statistics()
    database.strategies = STRATEGIES  # ty: ignore[invalid-assignment]
    database.apply_strategies()
    database.statistics()

    link_and_write(database, biosphere=settings.bw.BIOSPHERE)
    logger.info(f"🟢 Finished importing {dbname}")


def main() -> None:
    setup_project()

    if (db := settings.bw.BAFU_ECOSPOLD) not in bw2data.databases:
        import_bafu_ecospold1(
            settings.dbfiles.BAFU_ECOSPOLD,
            settings.dbfiles.BAFU_ECOSPOLD_MD5,
            db,
        )
    else:
        logger.info(f"{db} already imported, skipping.")


if __name__ == "__main__":
    main()
