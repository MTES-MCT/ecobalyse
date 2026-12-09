"""`public/data/impacts.json` is the single source of truth for impacts.

These tests check that what can't be derived from it yet stays consistent.
"""

import pytest
from pydantic import ValidationError

from common.impacts import COMPUTED_IMPACTS, IMPACT_TRIGRAMS, impacts
from models.process import Impacts


def test_brightway_mapping_matches_computed_impacts():
    assert set(impacts) == COMPUTED_IMPACTS


def test_impacts_model_defaults_missing_impacts_to_zero():
    dumped = Impacts({"cch": 1.5}).model_dump(by_alias=True)

    assert list(dumped) == list(IMPACT_TRIGRAMS)
    assert dumped["cch"] == 1.5
    assert dumped["etf-c"] == 0


def test_impacts_model_rejects_unknown_impacts():
    with pytest.raises(ValidationError, match="Unknown impacts: etf-o"):
        Impacts({"cch": 1.5, "etf-o": 2})
