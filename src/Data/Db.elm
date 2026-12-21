module Data.Db exposing
    ( Db
    , Properties
    , RawJsonString
    , RawJsonStrings
    , build
    , buildFromStrings
    , propGetters
    , rawJsonString
    )

import Data.Country as Country exposing (Country)
import Data.Food.Db as FoodDb
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.Db as GenericDb
import Data.Generic.ProductCategory as ProductCategory exposing (ProductCategory)
import Data.Impact.Definition as Definition exposing (Definitions)
import Data.ImpactSet as ImpactSet
import Data.Process as Process exposing (Process)
import Data.Sector as Sector exposing (Sector)
import Data.Textile.Db as TextileDb
import Data.Transport as Transport exposing (Distances)
import Json.Decode as Decode
import Result.Extra as RE


type alias Db =
    { components : List Component
    , countries : List Country
    , definitions : Definitions
    , distances : Distances
    , food : FoodDb.Db
    , generic : GenericDb.Db
    , processes : List Process
    , products : List ProductCategory
    , textile : TextileDb.Db
    }


type alias Properties a =
    { apparelComponents : a
    , apparelExamples : a
    , apparelProductCategories : a
    , countries : a
    , definitions : a
    , food2Components : a
    , food2Examples : a
    , food2ProductCategories : a
    , foodIngredients : a
    , foodProductExamples : a
    , furnitureComponents : a
    , furnitureExamples : a
    , furnitureProductCategories : a
    , objectComponents : a
    , objectExamples : a
    , objectProductCategories : a
    , processes : a
    , textileComponents : a
    , textileMaterials : a
    , textileProductExamples : a
    , textileProducts : a
    , transports : a
    , veliComponents : a
    , veliExamples : a
    , veliProductCategories : a
    }


type RawJsonString
    = RawJsonString String


type alias RawJsonStrings =
    Properties RawJsonString


build : RawJsonStrings -> Result String Db
build json =
    extractJsonString json.processes
        |> Decode.decodeString (Process.decodeList ImpactSet.decodeImpacts)
        |> Result.mapError Decode.errorToString
        |> Result.andThen
            (\processes ->
                Ok Db
                    |> RE.andMap
                        (Sector.all
                            |> List.filterMap (sectorComponents json)
                            |> List.map (extractJsonString >> Component.decodeListFromJsonString)
                            |> RE.combine
                            -- A missing country inherits the process default origin. Resolve it once here at build
                            -- time so component elements always carries an explicit country. A later "unknown" choice
                            -- stays Nothing on the query item and is not filled again. Also a one-time processing
                            -- is more efficient than a per-query one.
                            |> Result.map (List.concat >> List.map (Component.applyDefaultOrigins processes))
                        )
                    |> RE.andMap
                        (extractJsonString json.countries
                            |> Decode.decodeString (Country.decodeList processes)
                            |> Result.mapError Decode.errorToString
                        )
                    |> RE.andMap
                        (extractJsonString json.definitions
                            |> Decode.decodeString Definition.decode
                            |> Result.mapError Decode.errorToString
                        )
                    |> RE.andMap
                        (extractJsonString json.transports
                            |> Decode.decodeString Transport.decodeDistances
                            |> Result.mapError Decode.errorToString
                        )
                    |> RE.andMap
                        (processes
                            |> FoodDb.buildFromJson
                                (extractJsonString json.foodProductExamples)
                                (extractJsonString json.foodIngredients)
                        )
                    |> RE.andMap
                        (Sector.allGeneric
                            |> List.map (\sector -> extractJsonString (sectorGenericExamples json sector))
                            |> GenericDb.buildFromJson processes
                        )
                    |> RE.andMap (Ok processes)
                    |> RE.andMap
                        (Sector.allGeneric
                            |> List.map
                                (\sector ->
                                    sector
                                        |> sectorGenericProductCategories json
                                        |> extractJsonString
                                        |> ProductCategory.decodeListFromJsonString
                                )
                            |> RE.combine
                            |> Result.map List.concat
                        )
                    |> RE.andMap
                        (processes
                            |> TextileDb.buildFromJson
                                (extractJsonString json.textileProductExamples)
                                (extractJsonString json.textileMaterials)
                                (extractJsonString json.textileProducts)
                        )
            )


sectorComponents : RawJsonStrings -> Sector -> Maybe RawJsonString
sectorComponents json sector =
    case sector of
        Sector.Food ->
            Nothing

        Sector.Generic genericSector ->
            Just (sectorGenericComponents json genericSector)

        Sector.Textile ->
            Just json.textileComponents


sectorGenericComponents : RawJsonStrings -> Sector.GenericSector -> RawJsonString
sectorGenericComponents json sector =
    case sector of
        Sector.Apparel ->
            json.apparelComponents

        Sector.Food2 ->
            json.food2Components

        Sector.Furniture ->
            json.furnitureComponents

        Sector.Object ->
            json.objectComponents

        Sector.Veli ->
            json.veliComponents


sectorGenericExamples : RawJsonStrings -> Sector.GenericSector -> RawJsonString
sectorGenericExamples json sector =
    case sector of
        Sector.Apparel ->
            json.apparelExamples

        Sector.Food2 ->
            json.food2Examples

        Sector.Furniture ->
            json.furnitureExamples

        Sector.Object ->
            json.objectExamples

        Sector.Veli ->
            json.veliExamples


sectorGenericProductCategories : RawJsonStrings -> Sector.GenericSector -> RawJsonString
sectorGenericProductCategories json sector =
    case sector of
        Sector.Apparel ->
            json.apparelProductCategories

        Sector.Food2 ->
            json.food2ProductCategories

        Sector.Furniture ->
            json.furnitureProductCategories

        Sector.Object ->
            json.objectProductCategories

        Sector.Veli ->
            json.veliProductCategories


buildFromStrings : Properties String -> Result String Db
buildFromStrings strings =
    build
        { apparelComponents = rawJsonString strings.apparelComponents
        , apparelExamples = rawJsonString strings.apparelExamples
        , apparelProductCategories = rawJsonString strings.apparelProductCategories
        , countries = rawJsonString strings.countries
        , definitions = rawJsonString strings.definitions
        , food2Components = rawJsonString strings.food2Components
        , food2Examples = rawJsonString strings.food2Examples
        , food2ProductCategories = rawJsonString strings.food2ProductCategories
        , foodIngredients = rawJsonString strings.foodIngredients
        , foodProductExamples = rawJsonString strings.foodProductExamples
        , furnitureComponents = rawJsonString strings.furnitureComponents
        , furnitureExamples = rawJsonString strings.furnitureExamples
        , furnitureProductCategories = rawJsonString strings.furnitureProductCategories
        , objectComponents = rawJsonString strings.objectComponents
        , objectExamples = rawJsonString strings.objectExamples
        , objectProductCategories = rawJsonString strings.objectProductCategories
        , processes = rawJsonString strings.processes
        , textileComponents = rawJsonString strings.textileComponents
        , textileMaterials = rawJsonString strings.textileMaterials
        , textileProductExamples = rawJsonString strings.textileProductExamples
        , textileProducts = rawJsonString strings.textileProducts
        , transports = rawJsonString strings.transports
        , veliComponents = rawJsonString strings.veliComponents
        , veliExamples = rawJsonString strings.veliExamples
        , veliProductCategories = rawJsonString strings.veliProductCategories
        }


extractJsonString : RawJsonString -> String
extractJsonString (RawJsonString string) =
    string


propGetters : List (Properties a -> a)
propGetters =
    .countries
        :: .definitions
        :: .transports
        :: .processes
        :: List.concatMap sectorPropGetters Sector.all


sectorPropGetters : Sector -> List (Properties a -> a)
sectorPropGetters sector =
    case sector of
        Sector.Food ->
            [ .foodIngredients
            , .foodProductExamples
            ]

        Sector.Generic genericSector ->
            sectorGenericPropGetters genericSector

        Sector.Textile ->
            [ .textileComponents
            , .textileMaterials
            , .textileProductExamples
            , .textileProducts
            ]


sectorGenericPropGetters : Sector.GenericSector -> List (Properties a -> a)
sectorGenericPropGetters sector =
    case sector of
        Sector.Apparel ->
            [ .apparelProductCategories
            , .apparelComponents
            , .apparelExamples
            ]

        Sector.Food2 ->
            [ .food2ProductCategories
            , .food2Components
            , .food2Examples
            ]

        Sector.Furniture ->
            [ .furnitureProductCategories
            , .furnitureComponents
            , .furnitureExamples
            ]

        Sector.Object ->
            [ .objectProductCategories
            , .objectComponents
            , .objectExamples
            ]

        Sector.Veli ->
            [ .veliProductCategories
            , .veliComponents
            , .veliExamples
            ]


rawJsonString : String -> RawJsonString
rawJsonString =
    RawJsonString
