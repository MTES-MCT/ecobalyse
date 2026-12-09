import pytest

from config import DATA_ROOT_DIR
from ecobalyse_data.lci_catalog import load_lci_catalog
from models.lci import LciActivity
from models.process import Scope, UnitEnum

ACTIVITY = {
    "id": "11111111-1111-1111-1111-111111111111",
    "displayName": "Packaging",
    "source": "Agribalyse 3.2",
    "scopes": ["food"],
    "categories": ["packaging"],
    "unit": "item",
    "heatMJ": 1.5,
    "metadata": [
        {"id": "22222222-2222-2222-2222-222222222222", "scopes": ["food"]},
        {"id": "33333333-3333-3333-3333-333333333333", "scopes": ["object"]},
    ],
}


def test_whole_catalog_is_valid():
    assert load_lci_catalog(DATA_ROOT_DIR)


def test_activity_is_read_from_camel_case():
    activity = LciActivity.model_validate(ACTIVITY)

    assert activity.display_name == "Packaging"
    assert activity.heat_mj == 1.5
    assert activity.unit == UnitEnum.ITEM
    assert activity.is_packaging_item
    assert not activity.has_hardcoded_impacts
    assert [m.id for m in activity.metadata_for(Scope.food)] == [
        "22222222-2222-2222-2222-222222222222"
    ]


def test_activity_rejects_unknown_keys():
    with pytest.raises(ValueError, match="elecMJ"):
        LciActivity.model_validate({**ACTIVITY, "elecMJ": 0})


def test_activity_rejects_invalid_id():
    with pytest.raises(ValueError):
        LciActivity.model_validate({**ACTIVITY, "id": "not-a-uuid"})


CARROT = {
    "id": "22222222-2222-2222-2222-222222222222",
    "scopes": ["food"],
    "alias": "carrot-fr",
}
INGREDIENT = {**ACTIVITY, "categories": ["ingredient"], "metadata": [CARROT]}


def test_ingredient_rejects_manual_material_type_tag():
    with pytest.raises(ValueError, match="manual"):
        LciActivity.model_validate(
            {
                **INGREDIENT,
                "categories": ["ingredient", "material_type:fruits_and_vegetables"],
            }
        )


def test_ingredient_rejects_variant_without_alias():
    with pytest.raises(ValueError, match="has no alias"):
        LciActivity.model_validate(
            {
                **INGREDIENT,
                "metadata": [
                    CARROT,
                    {
                        "id": "33333333-3333-3333-3333-333333333333",
                        "scopes": ["food"],
                        "displayName": "no alias",
                    },
                ],
            }
        )


def test_non_ingredient_needs_no_alias_nor_taxonomy():
    activity = LciActivity.model_validate(
        {**ACTIVITY, "categories": ["transformation", "material_type:cereals"]}
    )
    assert activity.metadata[0].alias is None
