module Data.Generic.Results exposing
    ( Results(..)
    , Stage(..)
    , add
    , empty
    , encode
    , extractAmount
    , extractComplementsImpacts
    , extractImpacts
    , extractItems
    , extractMass
    , extractStage
    , extractUnitMass
    , getMaterialDistribution
    , getTotalImpacts
    , setAmount
    , setImpacts
    , setMass
    )

import Data.Common.EncodeUtils as EU
import Data.Complement as Complement exposing (ComplementsResultsImpacts)
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Impact as Impact
import Data.Impact.Definition exposing (Trigram)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process.Category as Category exposing (MaterialDict)
import Dict.Any as AnyDict
import Json.Encode as Encode
import Mass exposing (Mass)
import Quantity


{-| A nested data structure carrying the impacts and mass resulting from a computation
-}
type Results
    = Results
        { amount : Amount
        , complementsImpacts : ComplementsResultsImpacts
        , impacts : Impacts
        , items : List Results
        , label : Maybe String
        , mass : Mass
        , materialType : Maybe Category.Material
        , quantity : Int
        , stage : Maybe Stage
        }


{-| Lifecycle stage. Note: End of life stage is handled separately.
-}
type Stage
    = AssemblyStage
    | MaterialStage
    | TransformStage
    | TransportStage


{-| Add two results together
-}
add : Results -> Results -> Results
add (Results results) (Results acc) =
    Results
        { acc
            | complementsImpacts = Complement.sumComplementsResultsImpacts [ results.complementsImpacts, acc.complementsImpacts ]
            , impacts = ImpactSet.sumImpacts [ results.impacts, acc.impacts ]
            , items = Results results :: acc.items
            , mass = Quantity.sum [ results.mass, acc.mass ]
            , stage = Nothing
        }


empty : Results
empty =
    Results
        { amount = Amount.fromFloat 0
        , complementsImpacts = Complement.emptyComplementsResultsImpacts
        , impacts = ImpactSet.empty
        , items = []
        , label = Nothing
        , mass = Quantity.zero
        , materialType = Nothing
        , quantity = 1
        , stage = Nothing
        }


encode : Maybe Trigram -> Results -> Encode.Value
encode maybeTrigram (Results results) =
    EU.optionalPropertiesObject
        [ ( "label", results.label |> Maybe.map Encode.string )
        , ( "stage", results.stage |> Maybe.map (stageToString >> Encode.string) )
        , ( "mass", results.mass |> Mass.inKilograms |> Encode.float |> Just )
        , ( "materialType", results.materialType |> Maybe.map (Category.materialTypeToString >> Encode.string) )
        , ( "quantity", results.quantity |> Encode.int |> Just )
        , ( "complementsImpacts"
          , results.complementsImpacts |> encodeComplementsResultsImpacts maybeTrigram |> Just
          )
        , ( "impacts"
          , Just <|
                case maybeTrigram of
                    Just trigram ->
                        results.impacts
                            |> ImpactSet.getImpact trigram
                            |> Impact.encode

                    Nothing ->
                        ImpactSet.encode results.impacts
          )
        , ( "items", results.items |> Encode.list (encode maybeTrigram) |> Just )
        ]


encodeComplementsResultsImpacts : Maybe Trigram -> ComplementsResultsImpacts -> Encode.Value
encodeComplementsResultsImpacts maybeTrigram complementsResultsImpacts =
    let
        encodeComplement complement =
            case maybeTrigram of
                Just trigram ->
                    complement
                        |> ImpactSet.getImpact trigram
                        |> Impact.encode

                Nothing ->
                    ImpactSet.encode complement
    in
    EU.optionalPropertiesObject
        [ ( "cropDiversity", complementsResultsImpacts.cropDiversity |> Maybe.map encodeComplement )
        , ( "forest", complementsResultsImpacts.forest |> Maybe.map encodeComplement )
        , ( "hedges", complementsResultsImpacts.hedges |> Maybe.map encodeComplement )
        , ( "microfibers", complementsResultsImpacts.microfibers |> Maybe.map encodeComplement )
        , ( "outOfEuropeEOL", complementsResultsImpacts.outOfEuropeEOL |> Maybe.map encodeComplement )
        , ( "permanentPasture", complementsResultsImpacts.permanentPasture |> Maybe.map encodeComplement )
        , ( "plotSize", complementsResultsImpacts.plotSize |> Maybe.map encodeComplement )
        ]


extractAmount : Results -> Amount
extractAmount (Results { amount }) =
    amount


extractComplementsImpacts : Results -> ComplementsResultsImpacts
extractComplementsImpacts (Results { complementsImpacts }) =
    complementsImpacts


extractImpacts : Results -> Impacts
extractImpacts (Results { impacts }) =
    impacts


extractItems : Results -> List Results
extractItems (Results { items }) =
    items


extractMass : Results -> Mass
extractMass (Results { mass }) =
    mass


extractStage : Results -> Maybe Stage
extractStage (Results { stage }) =
    stage


{-| Extracts the unit mass of a Results item line

Note: in case of a quantity of 0, the unit mass is the total mass.

-}
extractUnitMass : Results -> Mass
extractUnitMass (Results { mass, quantity }) =
    if quantity == 0 then
        mass

    else
        mass |> Quantity.divideBy (toFloat quantity)


{-| Compute mass distribution by material types
-}
getMaterialDistribution : Results -> MaterialDict Mass
getMaterialDistribution (Results results) =
    results.items
        -- component level
        -- propagate component quantity to children elements
        |> List.concatMap
            (\(Results { quantity, items }) -> items |> List.map (\item -> ( quantity, item )))
        -- element level
        -- propagate element unit mass to material children
        |> List.concatMap
            (\( quantity, Results { items, mass } ) -> items |> List.map (\item -> ( quantity, mass, item )))
        -- exclude whatever doesn't have a material type and isn't tagged as material
        |> List.filter
            (\( _, _, Results { materialType, stage } ) -> materialType /= Nothing && stage == Just MaterialStage)
        -- sum masses per material types
        |> List.foldl
            (\( quantity, unitMass, Results { materialType } ) acc ->
                let
                    materialCategory =
                        materialType |> Maybe.withDefault Category.OtherMaterial

                    totalMass =
                        unitMass |> Quantity.multiplyBy (toFloat quantity)
                in
                acc
                    |> AnyDict.update materialCategory
                        (Maybe.map (Quantity.plus totalMass)
                            >> Maybe.withDefault totalMass
                            >> Just
                        )
            )
            (AnyDict.empty Category.materialTypeToString)


getTotalImpacts : Results -> Impacts
getTotalImpacts (Results { impacts, complementsImpacts }) =
    ImpactSet.sumImpacts
        [ impacts
        , complementsImpacts |> Complement.mergeComplementsResultsImpacts
        ]


stageToString : Stage -> String
stageToString stage =
    case stage of
        AssemblyStage ->
            "assembly"

        MaterialStage ->
            "material"

        TransformStage ->
            "transformation"

        TransportStage ->
            "transport"


setAmount : Amount -> Results -> Results
setAmount amount (Results inner) =
    Results { inner | amount = amount }


setImpacts : Impacts -> Results -> Results
setImpacts impacts (Results inner) =
    Results { inner | impacts = impacts }


setMass : Mass -> Results -> Results
setMass mass (Results inner) =
    Results { inner | mass = mass }
