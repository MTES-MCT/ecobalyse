import json
from pathlib import Path

from common.infer_metadata import validate_ingredient_activity
from config import DATA_ROOT_DIR
from ecobalyse_data.logging import logger
from models.lci import LciActivity


def load_lci_catalog(root_dir: Path = DATA_ROOT_DIR) -> list[LciActivity]:
    """Load and validate every activity of `lci_catalog/*/*.json`."""
    lci_catalog = root_dir / "lci_catalog"
    logger.debug(f"-> Loading lci_catalog {lci_catalog}")

    activities = []
    for lci_path in sorted(lci_catalog.glob("*/*.json")):
        logger.debug(f"-> {lci_path}")
        with open(lci_path, "r") as file:
            content = json.load(file)
        try:
            validate_ingredient_activity(content)
            activities.append(LciActivity.model_validate(content))
        except ValueError as e:
            raise ValueError(f"{lci_path.name}: {e}") from e
    return activities
