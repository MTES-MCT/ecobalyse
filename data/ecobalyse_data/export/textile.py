from pathlib import Path

from data.config import settings

from common.export import export_json
from ecobalyse_data.logging import logger
from models.lci import LciActivity
from models.process import Cff, Material


def activities_to_materials_json(
    activities: list[LciActivity], materials_path: Path
) -> list[Material]:
    materials = activities_to_materials_list(activities)

    materials_dicts = [material.model_dump(by_alias=True) for material in materials]

    materials_dicts.sort(key=lambda x: x["id"])

    export_json(
        materials_dicts, materials_path, number_precision=settings.number_precision
    )

    logger.info(f"-> Exported {len(materials_dicts)} materials to {materials_path}")

    return materials_dicts


def activities_to_materials_list(activities: list[LciActivity]) -> list[Material]:
    materials = []
    for activity in activities:
        materials.extend(activity_to_materials(activity))
    return materials


def activity_to_materials(activity: LciActivity) -> list[Material]:
    return [
        Material(
            alias=metadata.alias,
            id=metadata.id,
            process_id=activity.id,
            recycled_from=metadata.recycled_from,
            origin=metadata.origin,
            name=metadata.name,
            primary=metadata.primary,
            geographic_origin=metadata.geographic_origin,
            default_country=metadata.default_country,
            cff=Cff(**metadata.cff.model_dump()) if metadata.cff else None,
        )
        for metadata in activity.textile_materials()
    ]
