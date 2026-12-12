import json

import pytest

from bin.generate_schemas import SCHEMAS_DIR, build_schemas
from common.impacts import IMPACT_TRIGRAMS


@pytest.mark.parametrize("name,schema", build_schemas().items())
def test_committed_schema_is_up_to_date(name, schema):
    committed = json.loads((SCHEMAS_DIR / name).read_text())
    assert committed == schema, f"Run `just generate-schemas` to update {name}"


def test_process_schema_lists_every_impact():
    schema = build_schemas()["process-schema.json"]
    impacts = schema["$defs"]["Impacts"]
    assert list(impacts["properties"]) == list(IMPACT_TRIGRAMS)
    assert impacts["required"] == ["ecs"]
