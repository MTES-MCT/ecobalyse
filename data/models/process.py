import uuid
from collections.abc import Mapping
from enum import Enum
from typing import Annotated, Any

from pydantic import (
    AfterValidator,
    AliasGenerator,
    BaseModel,
    ConfigDict,
    Field,
    RootModel,
    model_validator,
)
from pydantic.alias_generators import to_camel, to_snake

from common.export import (
    validate_id,
)
from common.impacts import IMPACT_TRIGRAMS


class Scope(str, Enum):
    apparel = "apparel"
    food = "food"
    food2 = "food2"
    furniture = "furniture"
    object = "object"
    textile = "textile"
    veli = "veli"


class GenericScope(str, Enum):
    apparel = "apparel"
    food2 = "food2"
    furniture = "furniture"
    object = "object"
    veli = "veli"


GENERIC_SCOPES = set(GenericScope)


class EcoModel(BaseModel):
    model_config = ConfigDict(
        alias_generator=AliasGenerator(
            validation_alias=to_snake,
            serialization_alias=to_camel,
        ),
    )


class ComputedBy(str, Enum):
    brightway = "brightway"
    hardcoded = "hardcoded"


class UnitEnum(str, Enum):
    KG = "kg"
    TKM = "t⋅km"
    KWH = "kWh"
    MJ = "MJ"
    L = "L"
    ITEM = "item"
    M2 = "m2"
    M3 = "m3"


class ForestManagement(str, Enum):
    intensive_plantation = "intensivePlantation"
    sustainable_management = "sustainableManagement"
    certified_sustainable_management = "certifiedSustainableManagement"
    diversified_forest = "diversifiedForest"
    certified_diversified_forest = "certifiedDiversifiedForest"


class TextileOrigin(str, Enum):
    artificial_from_organic = "ArtificialFromOrganic"
    natural_from_animal = "NaturalFromAnimal"
    natural_from_vegetal = "NaturalFromVegetal"
    synthetic = "Synthetic"


class Impacts(RootModel[dict[str, float]]):
    """Impacts of a process, by trigram.

    The list of trigrams comes from `impacts.json` (see `common.impacts`), so
    adding an impact there is enough: nothing has to change here. Missing
    impacts default to 0 and unknown ones are rejected.
    """

    @model_validator(mode="before")
    @classmethod
    def complete_and_check_trigrams(cls, data: Any) -> Any:
        if not isinstance(data, Mapping):
            # Let pydantic report the type error
            return data

        unknown = set(data) - set(IMPACT_TRIGRAMS)
        if unknown:
            raise ValueError(f"Unknown impacts: {', '.join(sorted(unknown))}")

        return {trigram: data.get(trigram, 0) for trigram in IMPACT_TRIGRAMS}


class Cff(EcoModel):
    manufacturer_allocation: float
    recycled_quality_ratio: float


class Material(EcoModel):
    id: uuid.UUID
    alias: Annotated[str, AfterValidator(validate_id)]
    recycled_from: uuid.UUID | None
    name: str
    origin: TextileOrigin
    primary: bool | None
    geographic_origin: str
    default_country: str
    cff: Cff | None
    process_id: uuid.UUID


class Complements(EcoModel):
    forest: float | None = None
    microfibers: float | None = None
    crop_diversity: float | None = None
    hedges: float | None = None
    permanent_pasture: float | None = None
    plot_size: float | None = None


class IngredientMetadata(EcoModel):
    base_ingredient: str
    crop_group: str | None = None
    scenario: str | None = None
    process_id: uuid.UUID


class ProcessGenericMetadata(EcoModel):
    categories: list[str] | None
    complements: Complements | None = None
    forest_management: ForestManagement | None = None
    ingredient: IngredientMetadata | None = None
    default_origin: str | None = None


class ProcessGeneric(EcoModel):
    activity_name: str
    alias: Annotated[str, AfterValidator(validate_id)] | None = None
    categories: list[str]
    comment: str
    display_name: str
    elec_kwh: Annotated[float, Field(serialization_alias="elecKwh")]
    heat_mj: Annotated[float, Field(serialization_alias="heatMJ")]
    id: uuid.UUID
    impacts: Impacts
    land_occupation: float | None = None
    location: str | None
    mass_per_unit: float | None
    metadata: ProcessGenericMetadata | None = None
    scopes: list[Scope]
    source: str
    unit: UnitEnum | None
    qty_variation_ratio: float
    visible: bool = True


class EcosystemicServices(EcoModel):
    crop_diversity: float
    hedges: float
    permanent_pasture: float | None = None
    plot_size: float


class Ingredient(EcoModel):
    alias: Annotated[str, AfterValidator(validate_id)]
    base_ingredient: str
    categories: list[str]
    crop_group: str | None
    default_origin: str
    density: float
    ecosystemic_services: EcosystemicServices | None
    id: uuid.UUID
    inedible_part: float
    land_occupation: float | None
    name: str
    raw_to_cooked_ratio: float
    scenario: str | None
    location: str | None
    activity_name: str
    transport_cooling: str
    visible: bool
    process_id: uuid.UUID


class Process(EcoModel):
    bw_activity: Any | None
    categories: list[str]
    comment: str
    computed_by: ComputedBy | None
    mass_per_unit: float | None
    display_name: str
    elec_kwh: Annotated[float, Field(serialization_alias="elecKwh")]
    heat_mj: Annotated[float, Field(serialization_alias="heatMJ")]
    id: uuid.UUID | None
    impacts: Impacts | None = None
    location: str | None
    scopes: list[Scope]
    source: str
    # Process identifier in Simapro
    activity_name: str
    unit: UnitEnum | None
    qty_variation_ratio: float
