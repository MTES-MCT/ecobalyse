module Data.Complement exposing
    ( AbstractComplements
    , ComplementsEnabled
    , ComplementsImpacts
    , ComplementsResultsImpacts
    , addComplementsImpacts
    , allComplementsFields
    , allComplementsToList
    , applyComplementsToImpacts
    , applyEnabled
    , complementsImpactAsChartEntries
    , decodeAbstractComplements
    , decodeComplementsImpacts
    , divideComplementsImpactsBy
    , emptyComplementsResultsImpacts
    , encodeComplementsImpacts
    , encodeComplementsResultsAs
    , formatComplementsResultsImpacts
    , getTotalComplementsImpacts
    , impactsWithComplements
    , labels
    , mapComplements
    , mergeComplementsResultsImpacts
    , noComplementsImpacts
    , sumComplementsResultsImpacts
    , sumEcosystemicImpacts
    , totalComplementsImpactAsChartEntry
    )

import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition exposing (Definition)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import Quantity



-- Complements impacts


type alias AbstractComplements a =
    { cropDiversity : a
    , forest : a
    , hedges : a
    , microfibers : a
    , outOfEuropeEOL : a
    , permanentPasture : a
    , plotSize : a
    }


type alias ComplementsEnabled =
    AbstractComplements Bool


type alias ComplementsImpacts =
    AbstractComplements (Maybe Impact)


type alias ComplementsLabels =
    AbstractComplements String


type alias ComplementsIdentifiers =
    AbstractComplements String


type alias ComplementsResultsImpacts =
    AbstractComplements (Maybe Impacts)


addComplementsImpacts : ComplementsImpacts -> ComplementsImpacts -> ComplementsImpacts
addComplementsImpacts a b =
    let
        addComplement maybeA maybeB =
            case ( maybeA, maybeB ) of
                ( Just justA, Just justB ) ->
                    Just <| Quantity.plus justA justB

                ( Nothing, Just justB ) ->
                    Just justB

                ( Just justA, Nothing ) ->
                    Just justA

                ( Nothing, Nothing ) ->
                    Nothing
    in
    mapComplements2 addComplement a b


allComplementsFields : List (AbstractComplements a -> a)
allComplementsFields =
    [ .cropDiversity
    , .forest
    , .hedges
    , .microfibers
    , .outOfEuropeEOL
    , .permanentPasture
    , .plotSize
    ]


allComplementsToList : AbstractComplements a -> List a
allComplementsToList complements =
    allComplementsFields
        |> List.map (\fn -> fn complements)


applyComplementsToImpacts : Impact -> Impacts -> Impacts
applyComplementsToImpacts complement impacts =
    let
        ecoScore =
            ImpactSet.getImpact Definition.Ecs impacts
    in
    impacts
        |> ImpactSet.insertWithoutAggregateComputation Definition.Ecs
            (Quantity.plus ecoScore complement)


{-| Only return complement impacts if they're enabled
-}
applyEnabled : ComplementsEnabled -> ComplementsImpacts -> ComplementsImpacts
applyEnabled enabledComplements =
    mapComplements2
        (\enabled maybeImpact ->
            if enabled then
                maybeImpact

            else
                Nothing
        )
        enabledComplements


complementsImpactAsChartEntries : ComplementsImpacts -> List { color : String, name : String, value : Float }
complementsImpactAsChartEntries c =
    -- Notes:
    -- - We want to sum ecosystemic service components impacts to only have a single entry in the charts
    [ { color = "#606060", name = "Services écosystémiques", value = Impact.toFloat (sumEcosystemicImpacts c) }
    , { color = "#c0c0c0", name = "Complément microfibres", value = c.microfibers |> Maybe.map Impact.toFloat |> Maybe.withDefault 0 }
    , { color = "#e0e0e0", name = "Complément export hors-Europe", value = c.outOfEuropeEOL |> Maybe.map Impact.toFloat |> Maybe.withDefault 0 }
    , { color = "#f1f1f1", name = "Complément " ++ labels.forest, value = c.forest |> Maybe.map Impact.toFloat |> Maybe.withDefault 0 }
    ]


{-| Decode an abstract complements record with optional defaults:

  - `Nothing` requires every field;
  - `Just defaults` fills each omitted field from that record.

-}
decodeAbstractComplements : Decoder a -> Maybe (AbstractComplements a) -> Decoder (AbstractComplements a)
decodeAbstractComplements decoder maybeDefaults =
    let
        decodeField fieldName getDefault =
            case maybeDefaults of
                Just defaults ->
                    DU.strictOptionalWithDefault fieldName decoder (getDefault defaults)

                Nothing ->
                    Decode.required fieldName decoder
    in
    Decode.succeed AbstractComplements
        |> decodeField "cropDiversity" .cropDiversity
        |> decodeField "forest" .forest
        |> decodeField "hedges" .hedges
        |> decodeField "microfibers" .microfibers
        |> decodeField "outOfEuropeEOL" .outOfEuropeEOL
        |> decodeField "permanentPasture" .permanentPasture
        |> decodeField "plotSize" .plotSize


decodeComplementsImpacts : Decoder ComplementsImpacts
decodeComplementsImpacts =
    Decode.succeed AbstractComplements
        |> DU.strictOptional "cropDiversity" Impact.decoder
        |> DU.strictOptional "forest" Impact.decoder
        |> DU.strictOptional "hedges" Impact.decoder
        |> DU.strictOptional "microfibers" Impact.decoder
        |> DU.strictOptional "outOfEuropeEOL" Impact.decoder
        |> DU.strictOptional "permanentPasture" Impact.decoder
        |> DU.strictOptional "plotSize" Impact.decoder


divideComplementsImpactsBy : Float -> ComplementsImpacts -> ComplementsImpacts
divideComplementsImpactsBy n =
    mapComplements (Maybe.map (Quantity.divideBy n))


emptyComplementsResultsImpacts : ComplementsResultsImpacts
emptyComplementsResultsImpacts =
    { cropDiversity = Nothing
    , forest = Nothing
    , hedges = Nothing
    , microfibers = Nothing
    , outOfEuropeEOL = Nothing
    , permanentPasture = Nothing
    , plotSize = Nothing
    }


encodeComplementsImpacts : ComplementsImpacts -> Encode.Value
encodeComplementsImpacts =
    let
        encodeTuple label maybeComplement =
            ( label, maybeComplement |> Maybe.map Impact.encode )
    in
    allComplementsToList
        >> List.map2 encodeTuple (allComplementsToList identifiers)
        >> EU.optionalPropertiesObject


encodeComplementsResultsAs : Definition.Trigram -> ComplementsResultsImpacts -> Encode.Value
encodeComplementsResultsAs trigram =
    let
        encodeTuple label maybeImpacts =
            ( label
            , maybeImpacts
                |> Maybe.map (ImpactSet.getImpact trigram >> Impact.encode)
            )
    in
    allComplementsToList
        >> List.map2 encodeTuple (allComplementsToList identifiers)
        >> EU.optionalPropertiesObject


formatComplement : Definition -> Maybe Impacts -> String -> Maybe String
formatComplement definition maybeComplement label =
    maybeComplement
        |> Maybe.map (ImpactSet.format definition >> (++) (label ++ "\u{00A0}: "))


formatComplementsResultsImpacts : Definition -> ComplementsResultsImpacts -> String
formatComplementsResultsImpacts impact complementsResultsImpacts =
    List.map2 (formatComplement impact)
        (allComplementsToList complementsResultsImpacts)
        (allComplementsToList labels)
        |> List.filterMap identity
        |> String.join "\n"


getTotalComplementsImpacts : ComplementsImpacts -> Impact
getTotalComplementsImpacts =
    allComplementsToList
        >> List.map (Maybe.withDefault Impact.none)
        >> Quantity.sum


impactsWithComplements : ComplementsImpacts -> Impacts -> Impacts
impactsWithComplements complementsImpacts impacts =
    let
        complementsImpact =
            getTotalComplementsImpacts complementsImpacts

        ecsWithComplements =
            ImpactSet.getImpact Definition.Ecs impacts
                -- Reminder: substracting a malus — a.k.a negative complement — adds to the total impact
                |> Quantity.plus complementsImpact
    in
    impacts
        |> ImpactSet.insertWithoutAggregateComputation Definition.Ecs ecsWithComplements


identifiers : ComplementsIdentifiers
identifiers =
    { cropDiversity = "cropDiversity"
    , forest = "forest"
    , hedges = "hedges"
    , microfibers = "microfibers"
    , outOfEuropeEOL = "outOfEuropeEOL"
    , permanentPasture = "permanentPasture"
    , plotSize = "plotSize"
    }


labels : ComplementsLabels
labels =
    { cropDiversity = "Diversité culturale"
    , forest = "Forêt"
    , hedges = "Haies"
    , microfibers = "Microfibres"
    , outOfEuropeEOL = "Export hors-Europe"
    , permanentPasture = "Prairies permanentes"
    , plotSize = "Taille de parcelles"
    }


mapComplements : (a -> b) -> AbstractComplements a -> AbstractComplements b
mapComplements fn results =
    { cropDiversity = fn results.cropDiversity
    , forest = fn results.forest
    , hedges = fn results.hedges
    , microfibers = fn results.microfibers
    , outOfEuropeEOL = fn results.outOfEuropeEOL
    , permanentPasture = fn results.permanentPasture
    , plotSize = fn results.plotSize
    }


mapComplements2 : (a -> b -> c) -> AbstractComplements a -> AbstractComplements b -> AbstractComplements c
mapComplements2 fn a b =
    { cropDiversity = fn a.cropDiversity b.cropDiversity
    , forest = fn a.forest b.forest
    , hedges = fn a.hedges b.hedges
    , microfibers = fn a.microfibers b.microfibers
    , outOfEuropeEOL = fn a.outOfEuropeEOL b.outOfEuropeEOL
    , permanentPasture = fn a.permanentPasture b.permanentPasture
    , plotSize = fn a.plotSize b.plotSize
    }


mergeComplementsResultsImpacts : ComplementsResultsImpacts -> Impacts
mergeComplementsResultsImpacts =
    allComplementsToList
        >> List.filterMap identity
        >> ImpactSet.sumImpacts


noComplementsImpacts : ComplementsImpacts
noComplementsImpacts =
    { cropDiversity = Nothing
    , forest = Nothing
    , hedges = Nothing
    , microfibers = Nothing
    , outOfEuropeEOL = Nothing
    , permanentPasture = Nothing
    , plotSize = Nothing
    }


sumComplementsResultsImpacts : List ComplementsResultsImpacts -> ComplementsResultsImpacts
sumComplementsResultsImpacts =
    let
        sumImpacts complementsResultsImpacts complement =
            ImpactSet.mapImpacts
                (\trigram impact ->
                    Quantity.sum
                        [ ImpactSet.getImpact trigram (complementsResultsImpacts |> complement |> Maybe.withDefault ImpactSet.empty)
                        , impact
                        ]
                )

        getNewImpact acc results complement =
            let
                newImpact =
                    acc
                        |> complement
                        |> Maybe.withDefault ImpactSet.empty
                        |> sumImpacts results complement
            in
            if newImpact == ImpactSet.empty then
                Nothing

            else
                Just newImpact
    in
    List.foldl
        (\acc complementsResultsImpacts ->
            { cropDiversity = getNewImpact acc complementsResultsImpacts .cropDiversity
            , forest = getNewImpact acc complementsResultsImpacts .forest
            , hedges = getNewImpact acc complementsResultsImpacts .hedges
            , microfibers = getNewImpact acc complementsResultsImpacts .microfibers
            , outOfEuropeEOL = getNewImpact acc complementsResultsImpacts .outOfEuropeEOL
            , permanentPasture = getNewImpact acc complementsResultsImpacts .permanentPasture
            , plotSize = getNewImpact acc complementsResultsImpacts .plotSize
            }
        )
        emptyComplementsResultsImpacts


sumEcosystemicImpacts : ComplementsImpacts -> Impact
sumEcosystemicImpacts c =
    Quantity.sum
        [ c.cropDiversity |> Maybe.withDefault Impact.none
        , c.hedges |> Maybe.withDefault Impact.none
        , c.permanentPasture |> Maybe.withDefault Impact.none
        , c.plotSize |> Maybe.withDefault Impact.none
        ]


totalComplementsImpactAsChartEntry : ComplementsImpacts -> { color : String, name : String, value : Float }
totalComplementsImpactAsChartEntry complementsImpacts =
    { color = "#808080"
    , name = "Compléments"
    , value = Impact.toFloat (getTotalComplementsImpacts complementsImpacts)
    }
