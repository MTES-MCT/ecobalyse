"""Models of the LCI catalog (`data/lci_catalog/*/*.json`), the input of the exports."""

import uuid
from typing import Annotated, Any, Self

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, model_validator
from pydantic.alias_generators import to_camel

from common.export import validate_id
from common.infer_metadata import MATERIAL_TYPE_PREFIX
from models.process import ForestManagement, Scope, Source, TextileOrigin, UnitEnum


def validate_uuid(value: str) -> str:
    uuid.UUID(value)
    return value


# Ids stay strings: they are used as keys to join with the exported JSON files
UuidStr = Annotated[str, AfterValidator(validate_uuid)]
Alias = Annotated[str, AfterValidator(validate_id)]


class LciModel(BaseModel):
    model_config = ConfigDict(
        alias_generator=to_camel,
        validate_by_alias=True,
        validate_by_name=True,
        extra="forbid",
    )


class LciCff(LciModel):
    manufacturer_allocation: float
    recycled_quality_ratio: float


class LciMetadata(LciModel):
    """A variant of an activity, exported as an ingredient, a material or a
    generic process depending on its scopes."""

    id: UuidStr
    scopes: list[Scope]
    alias: Alias | None = None
    categories: list[str] | None = None
    display_name: str | None = None
    visible: bool = True

    # Wood
    forest_management: ForestManagement | None = None

    # Legacy textile materials
    cff: LciCff | None = None
    default_country: str | None = None
    geographic_origin: str | None = None
    name: str | None = None
    origin: TextileOrigin | None = None
    primary: bool | None = None
    recycled_from: UuidStr | None = None

    # Legacy food ingredients
    crop_group: str | None = None
    default_origin: str | None = None
    inedible_part: float | None = None
    ingredient_categories: list[str] | None = None
    ingredient_density: float | None = None
    # Hardcoded in a few files, computed with Brightway otherwise
    land_occupation: float | None = None
    raw_to_cooked_ratio: float | None = None
    scenario: str | None = None
    transport_cooling: str | None = None

    # Food documentation, not used by the exports
    animal_group1: str | None = None
    animal_group2: str | None = None
    animal_product: str | None = None
    crop_group_match: dict[str, Any] | None = None
    explain: str | None = None
    inedible_part_match: dict[str, Any] | None = None
    ingredient_density_match: dict[str, Any] | None = None
    raw_to_cooked_ratio_match: dict[str, Any] | None = None
    transport_cooling_match: dict[str, Any] | None = None


class LciMetadataView(LciModel):
    """A typed view of the metadata items of one domain, with the fields that
    domain requires: validating it fails when one of them is missing."""

    model_config = ConfigDict(extra="ignore", from_attributes=True)

    @classmethod
    def from_metadata(cls, metadata: LciMetadata) -> Self:
        return cls.model_validate(metadata)


class LegacyTextileMaterialMetadata(LciMetadataView):
    id: UuidStr
    alias: Alias
    name: str
    origin: TextileOrigin
    geographic_origin: str
    default_country: str
    primary: bool | None = None
    recycled_from: UuidStr | None = None
    cff: LciCff | None = None


class LegacyFoodIngredientMetadata(LciMetadataView):
    id: UuidStr
    alias: Alias
    display_name: str
    default_origin: str
    ingredient_density: float
    inedible_part: float
    transport_cooling: str
    visible: bool
    ingredient_categories: list[str] = []
    crop_group: str | None = None
    land_occupation: float | None = None
    raw_to_cooked_ratio: float | None = None
    scenario: str | None = None


class LciActivity(LciModel):
    """An activity of the LCI catalog, linked to a Brightway activity unless
    its impacts are hardcoded."""

    id: UuidStr
    display_name: str
    source: Source
    scopes: list[Scope]
    categories: list[str]
    metadata: list[LciMetadata] = []

    activity_name: str | None = None
    activity_name_ei: Annotated[str | None, Field(alias="activityNameEI")] = None
    comment: str | None = None
    elec_kwh: float | None = None
    heat_mj: Annotated[float | None, Field(alias="heatMJ")] = None
    impacts: dict[str, float] | None = None
    location: str | None = None
    mass_per_unit: float | None = None
    qty_variation_ratio: float | None = None
    unit: UnitEnum | None = None

    # Computed with Brightway during the export, unless hardcoded
    land_occupation: Annotated[float | None, Field(exclude=True)] = None

    @model_validator(mode="after")
    def check_ingredient(self) -> Self:
        """Ingredients get their material_type from food/taxonomy.json, per
        alias: no manual material_type tag, and an alias on every variant."""
        if "ingredient" not in self.categories:
            return self
        manual_tags = [c for c in self.categories if c.startswith(MATERIAL_TYPE_PREFIX)]
        if manual_tags:
            raise ValueError(
                f"manual {manual_tags[0]} tag on an ingredient activity. "
                "material_type is infered from food/taxonomy.json"
            )
        for metadata in self.metadata:
            if not metadata.alias:
                raise ValueError(
                    f"ingredient variant {metadata.display_name or metadata.id} "
                    "has no alias. material_type inference is per-alias"
                )
        return self

    @property
    def has_hardcoded_impacts(self) -> bool:
        return bool(self.impacts)

    @property
    def is_packaging_item(self) -> bool:
        """Packaging systems counted by item (pot + lid + tray…), whose
        Brightway activity is expressed for the packaged quantity."""
        return "packaging" in self.categories and self.unit == UnitEnum.ITEM

    def metadata_for(self, scope: str) -> list[LciMetadata]:
        """Metadata items that include the given scope."""
        return [m for m in self.metadata if scope in m.scopes]

    def food_ingredients(self) -> list[LegacyFoodIngredientMetadata]:
        """Food metadata items, as typed copies: changes are not kept."""
        return _views(LegacyFoodIngredientMetadata, self.metadata_for(Scope.food))

    def textile_materials(self) -> list[LegacyTextileMaterialMetadata]:
        """Textile metadata items, as typed copies: changes are not kept."""
        return _views(LegacyTextileMaterialMetadata, self.metadata_for(Scope.textile))


def _views[V: LciMetadataView](view: type[V], items: list[LciMetadata]) -> list[V]:
    views = []
    for metadata in items:
        try:
            views.append(view.from_metadata(metadata))
        except ValueError as e:
            raise ValueError(f"metadata {metadata.alias or metadata.id!r}: {e}") from e
    return views
