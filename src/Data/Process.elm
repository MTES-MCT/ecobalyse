module Data.Process exposing
    ( Id
    , Process
    , Unit(..)
    , available
    , computeImpacts
    , decodeFromId
    , decodeId
    , decodeList
    , encode
    , encodeId
    , findById
    , getDefaultOrigin
    , getDisplayName
    , getImpact
    , getMaterialTypes
    , getTechnicalName
    , hasCategory
    , hasValidMassPerUnit
    , idFromString
    , idToString
    , impactsPerUnit
    , isMassDependent
    , isTransportedCooled
    , listAvailableByCategory
    , listAvailableMaterialTransforms
    , listByCategory
    , unitToString
    )

import Data.Common.DecodeUtils as DU
import Data.Country.Code as CountryCode
import Data.Impact exposing (Impact)
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process.Category as Category exposing (Category)
import Data.Process.Metadata as Metadata exposing (Metadata)
import Data.Sector as Sector exposing (Sector)
import Data.Split exposing (Split)
import Data.Text as Text
import Data.Unit as Unit
import Data.Uuid as Uuid exposing (Uuid)
import Energy exposing (Energy)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Decode.Pipeline as Pipe
import Json.Encode as Encode
import Json.Encode.Extra as EncodeExtra
import List.Extra as LE


type Id
    = Id Uuid


{-| A process is an entry from processes.json or processes\_impacts.json.
-}
type alias Process =
    { activityName : ActivityName
    , alias : Maybe String
    , categories : List Category
    , comment : String
    , displayName : Maybe String
    , elec : Energy
    , heat : Energy
    , id : Id
    , impacts : Impacts
    , landOccupation : Maybe Float
    , location : Maybe String
    , massPerUnit : Maybe Float
    , metadata : Maybe Metadata
    , qtyVariationRatio : Unit.QuantityVariationRatio
    , searchableText : String
    , sectors : List Sector
    , source : String
    , unit : Unit
    , visible : Bool
    }


type ActivityName
    = ActivityName String


type Unit
    = CubicMeter
    | Items
    | Kilogram
    | KilowattHour
    | Liter
    | Megajoule
    | SquareMeter
    | TonKilometer


{-| List processes which ids are not part of the provided list of ids
-}
available : List Id -> List Process -> List Process
available alreadyUsedIds =
    List.filter (\{ id } -> not <| List.member id alreadyUsedIds)
        >> List.sortBy getDisplayName


decodeFromId : List Process -> Decoder Process
decodeFromId processes =
    Uuid.decoder
        |> Decode.andThen (Id >> (\id -> findById id processes) >> DE.fromResult)


getDefaultOrigin : Process -> Maybe CountryCode.Code
getDefaultOrigin =
    .metadata >> Maybe.andThen .defaultOrigin


getImpact : Definition.Trigram -> Process -> Impact
getImpact trigram =
    .impacts >> ImpactSet.getImpact trigram


activityNameFromString : String -> ActivityName
activityNameFromString =
    ActivityName


activityNameToString : ActivityName -> String
activityNameToString (ActivityName string) =
    string


{-| Computes per-unit impacts for this process.

It appears that process impacts can't be computed without the aquatic pollution ratio.

-}
computeImpacts : { elec : Process, heat : Process } -> Split -> Process -> Impacts
computeImpacts { elec, heat } aquaticPollutionRatio process =
    --( etf-c x aquaticPollutionRate
    --+ htc-c x aquaticPollutionRate
    --+ htn-c x aquaticPollutionRate
    --+ autres impacts
    --+ elec.impacts x Energy.inKilowattHours process.elec
    --+ heat.impacts × Energy.inMegajoules  process.heat )
    --    × Amount.toFloat amount
    [ process.impacts |> ImpactSet.applyAquaticPollution aquaticPollutionRatio
    , elec.impacts |> ImpactSet.multiplyBy (Energy.inKilowattHours process.elec)
    , heat.impacts |> ImpactSet.multiplyBy (Energy.inMegajoules process.heat)
    ]
        |> ImpactSet.sumImpacts


computeSearchableText : Process -> Process
computeSearchableText process =
    { process | searchableText = toSearchableText process }


decode : Decoder ImpactSet.Impacts -> Decoder Process
decode impactsDecoder =
    Decode.succeed Process
        |> Pipe.required "activityName" (DU.decodeNonEmptyString |> Decode.map activityNameFromString)
        |> DU.strictOptional "alias" DU.decodeNonEmptyString
        |> Pipe.required "categories" Category.decodeList
        |> Pipe.required "comment" Decode.string
        |> DU.strictOptional "displayName" DU.decodeNonEmptyString
        |> Pipe.required "elecKwh" (Decode.map Energy.kilowattHours Decode.float)
        |> Pipe.required "heatMJ" (Decode.map Energy.megajoules Decode.float)
        |> Pipe.required "id" decodeId
        |> Pipe.required "impacts" impactsDecoder
        |> DU.strictOptional "landOccupation" Decode.float
        |> Pipe.required "location" (Decode.maybe Decode.string)
        |> Pipe.required "massPerUnit" (Decode.maybe Decode.float)
        |> DU.strictOptional "metadata" Metadata.decode
        |> Pipe.required "qtyVariationRatio" Unit.decodeQuantityVariationRatio
        |> Pipe.hardcoded ""
        |> Pipe.required "scopes" (Decode.list Sector.decode)
        |> Pipe.required "source" Decode.string
        |> Pipe.required "unit" (Decode.string |> Decode.andThen (DE.fromResult << unitFromString))
        |> Pipe.optional "visible" Decode.bool True
        |> Decode.andThen (validate >> DE.fromResult)
        |> Decode.map computeSearchableText


encode : Process -> Encode.Value
encode process =
    Encode.object
        [ ( "activityName", encodeActivityName process.activityName )
        , ( "alias", EncodeExtra.maybe Encode.string process.alias )
        , ( "categories", Encode.list Category.encode process.categories )
        , ( "comment", Encode.string process.comment )
        , ( "displayName", EncodeExtra.maybe Encode.string process.displayName )
        , ( "elecKwh", Encode.float (Energy.inKilowattHours process.elec) )
        , ( "heatMJ", Encode.float (Energy.inMegajoules process.heat) )
        , ( "id", encodeId process.id )
        , ( "impacts", ImpactSet.encode process.impacts )
        , ( "landOccupation", EncodeExtra.maybe Encode.float process.landOccupation )
        , ( "location", EncodeExtra.maybe Encode.string process.location )
        , ( "massPerUnit", EncodeExtra.maybe Encode.float process.massPerUnit )
        , ( "metadata", EncodeExtra.maybe Metadata.encode process.metadata )
        , ( "qtyVariationRatio", Unit.encodeQuantityVariationRatio process.qtyVariationRatio )
        , ( "scopes", process.sectors |> Encode.list Sector.encode )
        , ( "source", Encode.string process.source )
        , ( "unit", process.unit |> unitToString |> Encode.string )
        ]


decodeId : Decoder Id
decodeId =
    Decode.map Id Uuid.decoder


decodeList : Decoder ImpactSet.Impacts -> Decoder (List Process)
decodeList =
    decode >> Decode.list


encodeId : Id -> Encode.Value
encodeId (Id uuid) =
    Uuid.encoder uuid


encodeActivityName : ActivityName -> Encode.Value
encodeActivityName =
    activityNameToString >> Encode.string


idFromString : String -> Result String Id
idFromString =
    Uuid.fromString >> Result.map Id


idToString : Id -> String
idToString (Id uuid) =
    Uuid.toString uuid


isMassDependent : Process -> Bool
isMassDependent =
    hasCategory Category.ProductMassDependent


findById : Id -> List Process -> Result String Process
findById id processes =
    processes
        |> LE.find (.id >> (==) id)
        |> Result.fromMaybe ("Procédé introuvable par id : " ++ idToString id)


getDisplayName : Process -> String
getDisplayName process =
    case process.displayName of
        Just displayName ->
            displayName

        Nothing ->
            getTechnicalName process


getMaterialTypes : Process -> List Category.Material
getMaterialTypes =
    .categories
        >> List.filterMap
            (\category ->
                case category of
                    Category.MaterialType materialType ->
                        Just materialType

                    _ ->
                        Nothing
            )


getTechnicalName : Process -> String
getTechnicalName { activityName } =
    activityNameToString activityName


hasCategory : Category -> Process -> Bool
hasCategory category process =
    List.member category process.categories


impactsPerUnit : { country | electricityProcess : Process, heatProcess : Process } -> Process -> Impacts
impactsPerUnit { electricityProcess, heatProcess } { elec, heat, impacts } =
    ImpactSet.sumImpacts
        [ impacts
        , electricityProcess.impacts |> ImpactSet.multiplyBy (Energy.inKilowattHours elec)
        , heatProcess.impacts |> ImpactSet.multiplyBy (Energy.inMegajoules heat)
        ]


isTransportedCooled : Process -> Bool
isTransportedCooled =
    hasCategory Category.TransportedCooled


hasValidMassPerUnit : Process -> Bool
hasValidMassPerUnit process =
    process.unit == Kilogram || process.massPerUnit /= Nothing


listAvailableByCategory : Sector -> Category -> List Process -> List Process
listAvailableByCategory sector category processes =
    processes
        |> List.filter .visible
        |> Sector.anyOf [ sector ]
        |> listByCategory category
        |> List.sortBy getDisplayName


listAvailableMaterialTransforms : Process -> List Process -> List Process
listAvailableMaterialTransforms material =
    let
        -- no, this isn't available in List.Extra :(
        intersect a b =
            List.filter (\x -> List.member x b) a

        materialTypes =
            getMaterialTypes material
    in
    listByCategory Category.Transform
        >> List.filterMap
            (\process ->
                case getMaterialTypes process of
                    [] ->
                        Nothing

                    transformMaterialTypes ->
                        if not <| List.isEmpty (intersect materialTypes transformMaterialTypes) then
                            Just process

                        else
                            Nothing
            )
        >> listByUnit material.unit


listByCategory : Category -> List Process -> List Process
listByCategory category =
    List.filter (hasCategory category)


listByUnit : Unit -> List Process -> List Process
listByUnit unit =
    List.filter (.unit >> (==) unit)


toSearchableString : Process -> String
toSearchableString process =
    String.join " "
        [ idToString process.id
        , getDisplayName process
        , getTechnicalName process
        , process.categories |> List.map Category.toLabel |> String.join " "
        , process.sectors |> List.map Sector.toString |> String.join " "
        , process.comment
        , process.source
        ]


toSearchableText : Process -> String
toSearchableText =
    toSearchableString >> Text.toSearchable


unitToString : Unit -> String
unitToString unit =
    case unit of
        CubicMeter ->
            "m3"

        Items ->
            "Item(s)"

        Kilogram ->
            "kg"

        KilowattHour ->
            "kWh"

        Liter ->
            "L"

        Megajoule ->
            "MJ"

        SquareMeter ->
            "m2"

        TonKilometer ->
            "t⋅km"


unitFromString : String -> Result String Unit
unitFromString string =
    case string of
        "item" ->
            Ok Items

        "kg" ->
            Ok Kilogram

        "kWh" ->
            Ok KilowattHour

        "L" ->
            Ok Liter

        "m2" ->
            Ok SquareMeter

        "m3" ->
            Ok CubicMeter

        "MJ" ->
            Ok Megajoule

        "t⋅km" ->
            Ok TonKilometer

        _ ->
            Err ("Invalid or non-supported process unit: " ++ string)


validate : Process -> Result String Process
validate process =
    if List.member Category.ProductMassDependent process.categories && process.unit /= Kilogram then
        Err "A ProductMassDependent process with a non-mass unit makes no sense"

    else
        Ok process
