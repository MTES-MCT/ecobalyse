#!/usr/bin/env python3
"""Generate the JSON schemas of `schemas/` from the pydantic models.

Run `just generate-schemas` after changing a model: `tests/test_schemas.py`
fails when the committed schemas are not up to date.
"""

from pathlib import Path

from ecobalyse.json import export_json
from pydantic.json_schema import GenerateJsonSchema

from config import DATA_ROOT_DIR
from models.lci import LciActivity
from models.process import ProcessGeneric

SCHEMAS_DIR = DATA_ROOT_DIR.parent / "schemas"


class _WithoutFieldTitles(GenerateJsonSchema):
    """Field titles are derived from the field names: they add nothing."""

    def field_title_should_be_set(self, schema) -> bool:
        return False


def _with_header(schema_id: str, schema: dict) -> dict:
    return {
        "$id": schema_id,
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        **schema,
    }


def build_schemas() -> dict[str, dict]:
    """Schemas by file name."""
    return {
        # The files of `data/lci_catalog/`, read by the exports
        "lci-schema.json": _with_header(
            "lci-schema.json",
            LciActivity.model_json_schema(
                by_alias=True,
                mode="validation",
                schema_generator=_WithoutFieldTitles,
            ),
        ),
        # One item of the exported processes files (legacy and generic ones)
        "process-schema.json": _with_header(
            "process-schema.json",
            ProcessGeneric.model_json_schema(
                by_alias=True,
                mode="serialization",
                schema_generator=_WithoutFieldTitles,
            ),
        ),
    }


def write_schemas(schemas_dir: Path = SCHEMAS_DIR) -> list[Path]:
    paths = []
    for name, schema in build_schemas().items():
        path = schemas_dir / name
        # Same format as `bin/json_formatter.py`, checked by pre-commit
        export_json(schema, path)
        paths.append(path)
    return paths


if __name__ == "__main__":
    for path in write_schemas():
        print(f"Wrote {path}")
