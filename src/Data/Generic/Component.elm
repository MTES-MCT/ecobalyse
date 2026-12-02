module Data.Generic.Component exposing
    ( Component
    , Element
    , ExpandedElement
    , ExpandedLocalizedProcess
    , Id
    , amountProcessToString
    , applyDefaultOrigins
    , decode
    , decodeElement
    , decodeId
    , decodeListFromJsonString
    , decodeUnitMass
    , elementMassShare
    , elementToString
    , empty
    , encodeElement
    , encodeId
    , expandElement
    , expandElements
    , findById
    , getElementMass
    , getFinalElementCountry
    , idFromString
    , idToString
    , isEmpty
    , massFromProcess
    , nonLocalizedExpandedProcess
    , nonLocalizedProcess
    , toSearchableString
    , transformListToString
    )

import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Format as DataFormat
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Process as Process exposing (Process)
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Uuid as Uuid exposing (Uuid)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Result.Extra as RE


{-| A Component is a named collection of elements
-}
type alias Component =
    { comment : Maybe String
    , elements : List Element
    , id : Maybe Id
    , name : String
    , published : Bool
    , sectors : List Sector
    }


{-| A Db-like interface holding countries and processes.

Note: `Data.Generic.Requirements.DataContainer` can't be used here to prevent circular imports.

-}
type alias DataContainer db =
    { db
        | countries : List Country
        , processes : List Process
    }


{-| A compact representation of an amount of material and optional transformations of it
-}
type alias Element =
    { amount : Amount
    , material : LocalizedProcess
    , transforms : List LocalizedProcess
    }


{-| A full representation of an amount of material and optional transformations of it

Note: the `country` field is propagated from the parent component item, for convenience

-}
type alias ExpandedElement =
    { amount : Amount
    , material : ExpandedLocalizedProcess
    , transforms : List ExpandedLocalizedProcess
    }


{-| A full process with an optional country
-}
type alias ExpandedLocalizedProcess =
    { country : Maybe Country
    , process : Process
    }


{-| Unique identifier of a Component.
-}
type Id
    = Id Uuid


{-| A process id with an optional country
-}
type alias LocalizedProcess =
    { country : Maybe CountryCode.Code
    , id : Process.Id
    }


amountProcessToString : Amount -> Process -> String
amountProcessToString amount process =
    DataFormat.float 5 (Amount.toFloat amount)
        ++ Process.unitToString process.unit
        ++ " "
        ++ Process.getDisplayName process


{-| Fill unset element countries from each process default origin when known
-}
applyDefaultOrigins : List Process -> Component -> Component
applyDefaultOrigins processes component =
    let
        applyLocalizedProcess ({ country, id } as localizedProcess) =
            case country of
                Just _ ->
                    localizedProcess

                Nothing ->
                    { localizedProcess
                        | country =
                            processes
                                |> Process.findById id
                                |> Result.map Process.getDefaultOrigin
                                |> Result.withDefault Nothing
                    }
    in
    { component
        | elements =
            component.elements
                |> List.map
                    (\({ material, transforms } as element) ->
                        { element
                            | material = applyLocalizedProcess material
                            , transforms = List.map applyLocalizedProcess transforms
                        }
                    )
    }


decode : Decoder Component
decode =
    Decode.succeed Component
        |> DU.strictOptional "comment" Decode.string
        |> Decode.required "elements" (Decode.list decodeElement)
        |> DU.strictOptional "id" decodeId
        |> Decode.required "name" Decode.string
        -- If there is no published field provided, we’re reading the values from
        -- static files and by default, all components in the static files should
        -- be considered as published
        |> Decode.optional "published" Decode.bool True
        |> Decode.required "scopes"
            (Decode.list Sector.decode
                |> Decode.map
                    (\sectors ->
                        if List.isEmpty sectors then
                            -- Always ensure at least one sector is present
                            [ Sector.Generic Sector.Object ]

                        else
                            sectors
                    )
            )


decodeElement : Decoder Element
decodeElement =
    Decode.succeed Element
        |> Decode.required "amount" Amount.decode
        |> Decode.required "material" decodeMaterial
        |> Decode.optional "transforms" decodeTransforms []


decodeId : Decoder Id
decodeId =
    Decode.map Id Uuid.decoder


decodeList : Decoder (List Component)
decodeList =
    Decode.list decode


decodeListFromJsonString : String -> Result String (List Component)
decodeListFromJsonString =
    Decode.decodeString decodeList
        >> Result.mapError Decode.errorToString


decodeLocalizedProcess : Decoder LocalizedProcess
decodeLocalizedProcess =
    Decode.succeed (\country id -> { country = country, id = id })
        |> DU.strictOptional "country" CountryCode.decode
        |> Decode.required "id" Process.decodeId


decodeMaterial : Decoder LocalizedProcess
decodeMaterial =
    Decode.oneOf
        [ decodeLocalizedProcess

        -- Backward-compatible decoder for materials when they were just process ids
        , Process.decodeId |> Decode.map nonLocalizedProcess
        ]


decodeTransforms : Decoder (List LocalizedProcess)
decodeTransforms =
    Decode.oneOf
        [ Decode.list decodeLocalizedProcess

        -- Backward-compatible decoder for transforms when they were just process ids
        , Decode.list (Process.decodeId |> Decode.map nonLocalizedProcess)
        ]


decodeUnitMass : Decoder Mass
decodeUnitMass =
    Decode.float
        |> Decode.andThen
            (\kilograms ->
                if kilograms > 0 then
                    Decode.succeed (Mass.kilograms kilograms)

                else
                    Decode.fail "La masse unitaire doit être strictement positive"
            )


{-| Share of an element's mass in a component's unit mass.

When the unit mass is 0, the share is 0.

-}
elementMassShare : Mass -> Mass -> Split
elementMassShare elementMass unitMass =
    if unitMass == Quantity.zero then
        Split.zero

    else
        Mass.inKilograms elementMass
            / Mass.inKilograms unitMass
            |> clamp 0 1
            |> Split.fromFloat
            |> Result.withDefault Split.zero


elementToString : List Process -> Element -> Result String String
elementToString processes element =
    processes
        |> Process.findById element.material.id
        |> Result.map (amountProcessToString element.amount)


elementsToString : DataContainer db -> Component -> Result String String
elementsToString db component =
    component.elements
        |> RE.combineMap (elementToString db.processes)
        |> Result.map (String.join " | ")


empty : Component
empty =
    { comment = Nothing
    , elements = []
    , id = Nothing
    , name = ""
    , published = False
    , sectors = [ Sector.Generic Sector.Object ]
    }


encodeElement : Element -> Encode.Value
encodeElement element =
    EU.optionalPropertiesObject
        [ ( "amount", Amount.encode element.amount |> Just )
        , ( "material", encodeLocalizedProcess element.material |> Just )
        , ( "transforms"
          , if List.isEmpty element.transforms then
                Nothing

            else
                Just (element.transforms |> Encode.list encodeTransform)
          )
        ]


encodeId : Id -> Encode.Value
encodeId =
    idToString >> Encode.string


encodeLocalizedProcess : LocalizedProcess -> Encode.Value
encodeLocalizedProcess localizedProcess =
    case localizedProcess.country of
        Just country ->
            Encode.object
                [ ( "country", CountryCode.encode country )
                , ( "id", Process.encodeId localizedProcess.id )
                ]

        Nothing ->
            Process.encodeId localizedProcess.id


encodeTransform : LocalizedProcess -> Encode.Value
encodeTransform transform =
    encodeLocalizedProcess transform


{-| Turn an Element to an ExpandedElement
-}
expandElement : DataContainer db -> Element -> Result String ExpandedElement
expandElement ({ countries, processes } as db) { amount, material, transforms } =
    Ok (ExpandedElement amount)
        |> RE.andMap
            (Ok (\country process -> { country = country, process = process })
                |> RE.andMap (Country.resolveMaybe material.country countries)
                |> RE.andMap (Process.findById material.id processes)
            )
        |> RE.andMap (expandTransforms db transforms)


{-| Take a list of elements and resolve them with fully qualified processes
-}
expandElements : DataContainer db -> List Element -> Result String (List ExpandedElement)
expandElements db =
    RE.combineMap (expandElement db)


{-| Turn a list of localized processes into expanded localized processes
-}
expandTransforms : DataContainer db -> List LocalizedProcess -> Result String (List ExpandedLocalizedProcess)
expandTransforms { countries, processes } =
    List.map
        (\{ country, id } ->
            Ok ExpandedLocalizedProcess
                |> RE.andMap (Country.resolveMaybe country countries)
                |> RE.andMap (Process.findById id processes)
        )
        >> RE.combine


{-| Lookup a Component from a provided Id
-}
findById : Id -> List Component -> Result String Component
findById id =
    LE.find (.id >> (==) (Just id))
        >> Result.fromMaybe ("Aucun composant avec id=" ++ idToString id)


{-| Compute the mass of an element, as implied by its amount and process
-}
getElementMass : DataContainer db -> Element -> Result String Mass
getElementMass db element =
    expandElement db element
        |> Result.map (\{ amount, material } -> massFromProcess amount material.process)


{-| Get an element's country last transform if any, or the country of its material otherwise.
-}
getFinalElementCountry : ExpandedElement -> Maybe Country
getFinalElementCountry { material, transforms } =
    LE.last transforms
        |> Maybe.map .country
        |> Maybe.withDefault material.country


idFromString : String -> Result String Id
idFromString =
    Uuid.fromString >> Result.map Id


idToString : Id -> String
idToString (Id uuid) =
    Uuid.toString uuid


isEmpty : Component -> Bool
isEmpty component =
    List.isEmpty component.elements


{-| Converts a process amount to a mass in kilograms.

  - Kilogram processes: the amount is already a mass
  - Other units: amount × massPerUnit (density). Missing density yields 0 kg.

-}
massFromProcess : Amount -> Process -> Mass
massFromProcess amount process =
    Mass.kilograms <|
        if process.unit == Process.Kilogram then
            Amount.toFloat amount

        else
            Amount.toFloat amount * Maybe.withDefault 0 process.massPerUnit


nonLocalizedExpandedProcess : Process -> ExpandedLocalizedProcess
nonLocalizedExpandedProcess process =
    { country = Nothing, process = process }


nonLocalizedProcess : Process.Id -> LocalizedProcess
nonLocalizedProcess id =
    { country = Nothing, id = id }


toSearchableString : DataContainer db -> Component -> String
toSearchableString db component =
    String.join " "
        [ component.id |> Maybe.map idToString |> Maybe.withDefault ""
        , component.name
        , component.comment |> Maybe.withDefault ""
        , component |> elementsToString db |> Result.withDefault ""
        ]


transformListToString : List ExpandedLocalizedProcess -> String
transformListToString =
    List.map
        (\{ country, process } ->
            Process.getDisplayName process
                ++ (case country of
                        Just { name } ->
                            " (" ++ name ++ ")"

                        Nothing ->
                            ""
                   )
        )
        >> String.join ", "
