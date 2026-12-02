module Data.Generic.LifeCycle exposing
    ( EndOfLifeMaterialImpacts
    , LifeCycle
    , ResultedElement
    , applyDurability
    , applyTransforms
    , assembledMass
    , compute
    , computeElementResults
    , computeImpacts
    , computeInitialAmount
    , computeItemResults
    , computePackagingImpacts
    , computeScoring
    , computeTransportDistance
    , computeTransportedMassImpacts
    , computeVolumeFromMass
    , emptyLifeCycle
    , encodeApiResponse
    , encodeLifeCycle
    , getEndOfLifeDetailedImpacts
    , getEndOfLifeSectorCollectionRate
    , getEndOfLifeTotalMass
    , loadEnergyMixes
    , stagesImpacts
    , sumLifeCycleImpacts
    , useProcessAmount
    )

import Data.Common.EncodeUtils as EU
import Data.Complement as Complement exposing (ComplementsImpacts, ComplementsResultsImpacts)
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Generic
    exposing
        ( Component
        , Config
        , Element
        , ExpandedElement
        , ExpandedLocalizedProcess
        , Requirements
        , emptyComponent
        , encodeId
        , expandElement
        , findById
        , getFinalElementCountry
        , massFromProcess
        )
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Generic.Config as Config exposing (EndOfLifeStrategies, EndOfLifeStrategy)
import Data.Generic.Item
    exposing
        ( ExpandedItem
        , Index
        , Item
        , Quantity
        , customElements
        , expandItems
        , quantityToInt
        , scaleElementsToUnitMass
        )
import Data.Generic.Query
    exposing
        ( DistributionProcessError(..)
        , Query
        , TransportOptions
        , expandAssembly
        , expandConsumptions
        , expandPackagings
        , getAssemblyOperations
        , getConsumptions
        , getDeadstocks
        , getDistributionProcess
        , getTransportCooling
        )
import Data.Generic.Results
    exposing
        ( Results(..)
        , Stage(..)
        , addResults
        , emptyResults
        , encodeResults
        , extractComplementsImpacts
        , extractImpacts
        , extractItems
        , extractMass
        , getMaterialDistribution
        , getTotalImpacts
        )
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition exposing (Definitions, Trigram)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category exposing (MaterialDict)
import Data.Scoring as Scoring exposing (Scoring)
import Data.Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Stages exposing (Stages)
import Data.Transport as Transport exposing (Transport)
import Data.Unit as Unit exposing (QuantityVariationRatio)
import Dict.Any as AnyDict
import Energy
import Json.Encode as Encode
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Result.Extra as RE
import Volume exposing (Volume)


type alias EnergyMixes =
    { elec : Process
    , heat : Process
    }


{-| An expanded element, its results, and the parent item quantity
-}
type alias ResultedElement =
    ( Quantity, ExpandedElement, Results )


{-| A data structure exposing detailed impacts at the end of life stage of the lifeCycle
-}
type alias DetailedEndOfLifeImpacts =
    MaterialDict EndOfLifeMaterialImpacts


type alias DistributionResults =
    { impacts : Impacts
    , process : Maybe Process
    , volume : Volume
    }


type alias EndOfLifeMaterialImpacts =
    { collected : ( Mass, EndOfLifeStrategies )
    , nonCollected : ( Mass, EndOfLifeStrategies )
    }


{-| Lifecycle impacts
-}
type alias LifeCycle =
    { assembly : Results
    , distribution : DistributionResults
    , endOfLife : Impacts
    , packaging : List Impacts
    , productMass : Mass
    , production : Results
    , transports : LifeCycleTransport
    , use : List Impacts
    }


type alias LifeCycleTransport =
    -- TODO: rename to TransportsDetails?
    { toAssembly : Transport
    , toDistribution : Transport
    }


{-| Sequencially apply assembly processes to existing Results initialized from product mass.

Notes:

  - Energy mixes are resolved from the assembly country when set, else from config defaults.
  - No transport is applied between operations.

-}
applyAssemblyOperations : Requirements db -> Maybe CountryCode.Code -> List Process -> Results -> Result String Results
applyAssemblyOperations requirements maybeAssemblyCountry processes initialResults =
    processes
        |> validateAssemblyProcessesUnit
        |> Result.andThen
            (\() ->
                requirements.db.countries
                    |> Country.resolveMaybe maybeAssemblyCountry
                    |> Result.andThen
                        (loadEnergyMixes requirements.config
                            >> Result.andThen
                                (\mixes ->
                                    List.foldl
                                        (\process -> Result.map (applyProcessStep AssemblyStage process mixes))
                                        (Ok initialResults)
                                        processes
                                )
                        )
            )


applyComplementsResultsImpacts : Amount -> Impacts -> ComplementsImpacts -> ComplementsResultsImpacts
applyComplementsResultsImpacts amount impacts =
    Complement.mapComplements
        (Maybe.map
            (\complement ->
                impacts
                    |> Complement.applyComplementsToImpacts complement
                    |> ImpactSet.multiplyBy (Amount.toFloat amount)
            )
        )


applyDurability : Maybe Unit.Ratio -> LifeCycle -> Impacts
applyDurability maybeDurability =
    sumLifeCycleImpacts
        >> applyDurabilityToImpacts maybeDurability


applyDurabilityToComplements : Maybe Unit.Ratio -> ComplementsResultsImpacts -> ComplementsResultsImpacts
applyDurabilityToComplements maybeDurability complements =
    case maybeDurability of
        Just durability ->
            complements
                |> Complement.mapComplements (Maybe.map (ImpactSet.divideBy (Unit.ratioToFloat durability)))

        Nothing ->
            complements


applyDurabilityToImpact : Maybe Unit.Ratio -> Impact -> Impact
applyDurabilityToImpact maybeDurability impact =
    case maybeDurability of
        Just durability ->
            impact |> Quantity.divideBy (Unit.ratioToFloat durability)

        Nothing ->
            impact


applyDurabilityToImpacts : Maybe Unit.Ratio -> Impacts -> Impacts
applyDurabilityToImpacts maybeDurability impacts =
    case maybeDurability of
        Just durability ->
            impacts |> ImpactSet.divideBy (Unit.ratioToFloat durability)

        Nothing ->
            impacts


{-| Apply a process step to a results, computing its impacts and updating the results accordingly
-}
applyProcessStep : Stage -> Process -> EnergyMixes -> Results -> Results
applyProcessStep stage process { elec, heat } (Results { amount, label, impacts, items, mass, complementsImpacts }) =
    let
        stepImpacts =
            [ process.impacts
            , elec.impacts |> ImpactSet.multiplyBy (Energy.inKilowattHours process.elec)
            , heat.impacts |> ImpactSet.multiplyBy (Energy.inMegajoules process.heat)
            ]
                |> ImpactSet.sumImpacts
                -- Note: impacts are always computed from input amount
                |> ImpactSet.multiplyBy (Amount.toFloat amount)

        outputAmount =
            amount |> Amount.multiplyBy (Unit.qtyVariationRatioToFloat process.qtyVariationRatio)

        outputMass =
            mass |> Unit.applyQtyVariationRatio process.qtyVariationRatio
    in
    Results
        { amount = outputAmount
        , complementsImpacts = complementsImpacts
        , impacts = ImpactSet.sumImpacts [ stepImpacts, impacts ]
        , items =
            items
                ++ [ Results
                        { amount = outputAmount
                        , complementsImpacts = Complement.emptyComplementsResultsImpacts
                        , impacts = stepImpacts
                        , items = []
                        , label = Just <| Process.getDisplayName process
                        , mass = outputMass
                        , materialType = Nothing
                        , quantity = 1
                        , stage = Just stage
                        }
                   ]
        , label = label
        , mass = outputMass
        , materialType = Nothing
        , quantity = 1
        , stage = Nothing
        }


{-| Sequencially apply transforms to existing Results (typically, from material ones).

Transported mass impacts and energy mixes use ones are computed at the transform step level: each step can optionally
specify a country to use its electricity/heat mixes, or fallback to config defaults when absent.

-}
applyTransforms : Requirements db -> TransportOptions -> Maybe Country -> Process.Unit -> List ExpandedLocalizedProcess -> Results -> Result String Results
applyTransforms requirements transportOptions initialCountry unit transforms materialResults =
    validateTransformProcessesUnit unit transforms
        |> Result.andThen
            (RE.foldlWhileOk
                (\{ country, process } ( previousCountry, results ) ->
                    loadEnergyMixes requirements.config country
                        |> Result.andThen
                            (\mixes ->
                                results
                                    |> applyTransportedMassImpacts requirements
                                        -- no intermediary transport to transformation can ever feature air transport
                                        { transportOptions | byAir = Split.zero }
                                        (extractMass results)
                                        previousCountry
                                        country
                                    |> Result.map (\results_ -> ( country, applyProcessStep TransformStage process mixes results_ ))
                            )
                )
                ( initialCountry, materialResults )
            )
        |> Result.map Tuple.second


{-| Add transport impacts for a mass and two optional countries to a results, falling back to transport config
defaults when both are unknown.
-}
applyTransportedMassImpacts : Requirements db -> TransportOptions -> Mass -> Maybe Country -> Maybe Country -> Results -> Result String Results
applyTransportedMassImpacts requirements transportOptions mass maybeFrom maybeTo (Results results) =
    computeTransportedMassImpacts requirements transportOptions maybeFrom maybeTo mass
        |> Result.map
            (\transport ->
                Results
                    { results
                        | impacts = ImpactSet.sumImpacts [ results.impacts, transport.impacts ]
                        , items =
                            results.items
                                ++ [ Results
                                        { amount = results.amount
                                        , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                        , impacts = transport.impacts
                                        , items = []
                                        , label = Just "Transport"
                                        , mass = mass
                                        , materialType = Nothing
                                        , quantity = 1
                                        , stage = Just TransportStage
                                        }
                                   ]
                    }
            )


{-| Computes the final product mass once assembly losses and dead stock are applied
-}
assembledMass : Requirements db -> Query -> Mass -> Mass
assembledMass requirements query mass =
    query
        |> getAssemblyOperations requirements
        |> expandAssembly requirements.db.processes
        |> Result.map (List.foldl (.qtyVariationRatio >> Unit.applyQtyVariationRatio) mass)
        |> Result.withDefault mass
        |> applyDeadstockQtyVariation requirements query


assemblyResultsFromMass : Mass -> Results
assemblyResultsFromMass mass =
    Results
        { amount = mass |> Mass.inKilograms |> Amount.fromFloat
        , complementsImpacts = Complement.emptyComplementsResultsImpacts
        , impacts = ImpactSet.empty
        , items = []
        , label = Just "Assembly"
        , mass = mass
        , materialType = Nothing
        , quantity = 1
        , stage = Nothing
        }


complementPoints : ComplementsResultsImpacts -> Impact
complementPoints =
    Complement.mergeComplementsResultsImpacts
        >> ImpactSet.getImpact Definition.Ecs


applyDeadstockQtyVariation : Requirements db -> Query -> Mass -> Mass
applyDeadstockQtyVariation requirements query mass =
    mass |> Unit.applyQtyVariationRatio (deadstockQtyVariation requirements query)


applyDeadstockToProductMass : Requirements db -> Query -> LifeCycle -> LifeCycle
applyDeadstockToProductMass requirements query ({ productMass } as lifeCycle) =
    { lifeCycle
        | productMass =
            productMass |> applyDeadstockQtyVariation requirements query
    }


{-| Computes impacts from a list of available components, processes and specified component items
-}
compute : Requirements db -> Query -> Result String LifeCycle
compute requirements query =
    getQueryQtyVariations requirements query
        |> Result.andThen
            (\queryQtyVariations ->
                query.items
                    |> List.map (computeItemResults requirements query.transportOptions queryQtyVariations)
                    |> RE.combine
                    |> Result.map (List.foldr addResults emptyResults)
                    |> Result.map (\(Results results) -> { emptyLifeCycle | production = Results { results | label = Just "Production" } })
                    |> Result.andThen (computeAssemblyImpacts requirements query)
                    |> Result.map (applyDeadstockToProductMass requirements query)
                    |> Result.andThen (computePackagingImpacts requirements query)
                    |> Result.andThen (computeDistributionImpacts requirements query)
                    |> Result.map (computeEndOfLifeResults requirements query)
                    |> Result.andThen (computeTransports requirements query)
                    |> Result.andThen (computeUseImpacts requirements query)
            )


{-| Compute assembly stage impacts. `productMass` is the mass leaving assembly, before dead stock.
-}
computeAssemblyImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeAssemblyImpacts requirements ({ assembly } as query) lifeCycle =
    let
        productionMass =
            extractMass lifeCycle.production

        operations =
            getAssemblyOperations requirements query
    in
    if List.isEmpty operations then
        Ok
            { lifeCycle
                | assembly = emptyResults

                -- No assembly, no waste: end product mass is the same as the production mass
                , productMass = productionMass
            }

    else
        operations
            |> expandAssembly requirements.db.processes
            |> Result.andThen
                (\expandedProcesses ->
                    assemblyResultsFromMass productionMass
                        |> applyAssemblyOperations requirements assembly.country expandedProcesses
                        |> Result.map
                            (\assemblyResults ->
                                { lifeCycle
                                    | assembly = assemblyResults
                                    , productMass = extractMass assemblyResults
                                }
                            )
                )


computeVolumeFromMass : Mass -> Volume
computeVolumeFromMass =
    -- Note: for now, assume the volume in m3 is the same as the mass in kg/1000
    -- TODO: this is a temporary solution, we'll eventually need to get the proper volume per unit from the process
    Quantity.divideBy 1000
        >> Mass.inKilograms
        >> Volume.cubicMeters


computeDistributionImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeDistributionImpacts ({ config } as requirements) query ({ distribution, productMass } as lifeCycle) =
    let
        finalProductVolume =
            computeVolumeFromMass productMass
    in
    case getDistributionProcess requirements query of
        Err (DistributionGenericError errorMessage) ->
            Err errorMessage

        Err DistributionNothingAvailable ->
            -- No distribution processes are available for this sector, so no added impacts
            Ok { lifeCycle | distribution = { distribution | volume = finalProductVolume } }

        Ok process ->
            Ok
                { lifeCycle
                    | distribution =
                        { impacts =
                            process
                                |> Process.impactsPerUnit config.distribution.country
                                |> ImpactSet.multiplyBy (Volume.inCubicMeters finalProductVolume)
                        , process = Just process
                        , volume = finalProductVolume
                        }
                }


computeElementResults : Requirements db -> TransportOptions -> Element -> Result String Results
computeElementResults requirements transportOptions =
    expandElement requirements.db
        >> Result.andThen
            (\{ amount, material, transforms } ->
                amount
                    |> computeInitialAmount (List.map (.process >> .qtyVariationRatio) transforms)
                    |> Result.andThen
                        (\initialAmount ->
                            material.process
                                |> computeMaterialResults initialAmount
                                |> applyTransforms requirements
                                    -- pre-assembly transport cooling is always driven automatically by the material
                                    -- process, and bypasses any user-provided transportOptions.cooling option
                                    { transportOptions | cooling = Just (Process.isTransportedCooled material.process) }
                                    material.country
                                    material.process.unit
                                    transforms
                        )
            )


computeEndOfLifeResults : Requirements db -> Query -> LifeCycle -> LifeCycle
computeEndOfLifeResults requirements query lifeCycle =
    { lifeCycle
        | endOfLife =
            getEndOfLifeImpacts requirements query.recyclable lifeCycle
    }


{-| Compute an initially required amount from sequentially applied waste ratios
-}
computeInitialAmount : List QuantityVariationRatio -> Amount -> Result String Amount
computeInitialAmount qtyVariationRatios amount =
    if List.member 0 (qtyVariationRatios |> List.map Unit.qtyVariationRatioToFloat) then
        Err "Un ratio de variation de quantité ne peut pas être de 0"

    else
        qtyVariationRatios
            |> List.foldr (Unit.qtyVariationRatioToFloat >> Amount.divideBy) amount
            |> Ok


{-| Compute a single component impact
-}
computeImpacts : Requirements db -> TransportOptions -> Component -> Result String Results
computeImpacts requirements transportOptions =
    .elements
        >> List.map (computeElementResults requirements transportOptions)
        >> RE.combine
        >> Result.map (List.foldr addResults emptyResults)


computeItemResults : Requirements db -> TransportOptions -> List QuantityVariationRatio -> Item -> Result String Results
computeItemResults requirements transportOptions assemblyQtyVariationRatios { custom, id, quantity, unitMass } =
    let
        component_ =
            case id of
                Just id_ ->
                    findById id_ requirements.db.components

                Nothing ->
                    Ok emptyComponent
    in
    component_
        |> Result.andThen
            (\component ->
                custom
                    |> customElements component
                    |> scaleElementsToUnitMass requirements.db unitMass
                    -- amount input is the *post-assembly* component amount; assembly losses increase
                    -- what must be produced *before* that stage, the same way transform losses do
                    |> Result.andThen
                        (List.map
                            (\element ->
                                element.amount
                                    |> computeInitialAmount assemblyQtyVariationRatios
                                    |> Result.map (\amount -> { element | amount = amount })
                            )
                            >> RE.combine
                        )
                    |> Result.andThen
                        (List.map (computeElementResults requirements transportOptions)
                            >> RE.combine
                        )
            )
        |> Result.map (List.foldr addResults emptyResults)
        |> Result.map
            (\(Results { complementsImpacts, impacts, mass, materialType, items }) ->
                Results
                    { amount = Amount.fromFloat 0
                    , complementsImpacts =
                        complementsImpacts
                            |> List.repeat (quantityToInt quantity)
                            |> Complement.sumComplementsResultsImpacts
                    , impacts =
                        impacts
                            |> List.repeat (quantityToInt quantity)
                            |> ImpactSet.sumImpacts
                    , items = items
                    , label =
                        case custom |> Maybe.andThen .name of
                            Just name ->
                                Just name

                            Nothing ->
                                component_
                                    |> Result.map (.name >> Just)
                                    |> Result.withDefault Nothing
                    , mass =
                        mass
                            |> List.repeat (quantityToInt quantity)
                            |> Quantity.sum
                    , materialType = materialType
                    , quantity = quantityToInt quantity
                    , stage = Nothing
                    }
            )


computeMaterialResults : Amount -> Process -> Results
computeMaterialResults amount process =
    let
        impacts =
            -- Note: materials impacts embed energy ones
            process.impacts
                |> ImpactSet.multiplyBy (Amount.toFloat amount)

        complementImpacts =
            process.metadata
                |> Maybe.andThen .complements
                |> Maybe.map (applyComplementsResultsImpacts amount ImpactSet.empty)
                |> Maybe.withDefault Complement.emptyComplementsResultsImpacts

        mass =
            massFromProcess amount process

        materialType =
            Process.getMaterialTypes process
                |> List.head
                |> Maybe.withDefault Category.OtherMaterial
                |> Just
    in
    -- global result
    Results
        { amount = amount
        , complementsImpacts = complementImpacts
        , impacts = impacts
        , items =
            [ -- material result
              Results
                { amount = amount
                , complementsImpacts = complementImpacts
                , impacts = impacts
                , items = []
                , label = Just <| Process.getDisplayName process
                , mass = mass
                , materialType = materialType
                , quantity = 1
                , stage = Just MaterialStage
                }
            ]
        , label = Just <| "Element: " ++ Process.getDisplayName process
        , mass = mass
        , materialType = materialType
        , quantity = 1
        , stage = Nothing
        }


{-| Compute packaging impacts.

Note: packaging processes are fully aggregated and embed transports and energy impacts, hence why
we don't apply energy mixes or compute transports from their output mass here.

-}
computePackagingImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computePackagingImpacts { db } { packagings } lifeCycle =
    packagings
        |> expandPackagings db.processes
        |> Result.map
            (\expandedQuantifiedProcesses ->
                { lifeCycle
                    | packaging =
                        expandedQuantifiedProcesses
                            |> List.map
                                (\{ amount, process } ->
                                    process.impacts
                                        |> ImpactSet.multiplyBy (Amount.toFloat amount)
                                )
                }
            )


computeScoring : Definitions -> LifeCycle -> Scoring
computeScoring definitions lifeCycle =
    let
        ( totalImpacts, totalMass, complementImpacts ) =
            ( extractImpacts lifeCycle.production
            , lifeCycle.productMass
              -- New metadata complements should always be added and not substracted as before, that’s why we negate it
              -- here to stay compatible with the current implementations for Ecosystemic Services
            , extractComplementsImpacts lifeCycle.production
                |> Complement.mergeComplementsResultsImpacts
                |> ImpactSet.getImpact Definition.Ecs
            )
    in
    totalImpacts
        |> ImpactSet.divideBy (Mass.inKilograms totalMass)
        |> Scoring.compute definitions complementImpacts


computeShareImpacts : Mass -> EndOfLifeStrategy -> Impacts
computeShareImpacts mass { process, split } =
    process
        |> Maybe.map
            (.impacts
                >> ImpactSet.multiplyBy
                    (split
                        |> Split.applyToQuantity mass
                        |> Mass.inKilograms
                    )
            )
        |> Maybe.withDefault ImpactSet.empty


{-| This function is used to configure default distances according to desired options, most notably
cooling and air transport ratio.
-}
computeTransportDefaultDistance : TransportOptions -> Transport -> Transport
computeTransportDefaultDistance { byAir } defaultDistance =
    let
        -- default road transport to hub must be doubled when no distance could be determined
        -- @see https://github.com/MTES-MCT/ecobalyse/issues/2345
        road =
            defaultDistance.road |> Quantity.multiplyBy 2

        -- Full air transport, or full boat, no in-between for now
        ( air, sea ) =
            if byAir == Split.full then
                ( defaultDistance.air, Quantity.zero )

            else
                ( Quantity.zero, defaultDistance.sea )
    in
    { defaultDistance
        | air = air
        , road = road
        , sea = sea
    }


{-| Computes the transport distance between two countries, including the road distance to hub for each country.
Fallbacks to default config distances in case a country is not defined.

Notes:

  - this only computes the transport distances, not the impacts (as a transported mass would be required)
  - the distance to hub computation logic should eventually be backported to non-generic sectors

-}
computeTransportDistance : Requirements db -> Split -> Maybe Country -> Maybe Country -> Result String (Maybe Transport)
computeTransportDistance { config, db } airTransportRatio maybeFrom maybeTo =
    let
        { defaultDistance } =
            config.transports

        -- When a single country is known (departure or destination), sum its distance to hub and default
        -- road transport
        handleSingleKnownCountry country =
            { defaultDistance
                | road = Quantity.sum [ defaultDistance.road, country.distanceToHub ]
            }
                -- then handle air vs. sea transport
                |> (\transport ->
                        -- When no air transport ratio specified, reset the default air distance entirely
                        if airTransportRatio == Split.zero then
                            { transport | air = Quantity.zero }

                        else
                            -- otherwise, remove sea transport entirely as we can't accumulate plane+boat on a trip
                            { transport | sea = Quantity.zero, seaCooled = Quantity.zero }
                   )
                |> Just
    in
    case ( maybeFrom, maybeTo ) of
        -- only departure country is known
        ( Just from, Nothing ) ->
            Ok <| handleSingleKnownCountry from

        -- only destination country is known
        ( Nothing, Just to ) ->
            Ok <| handleSingleKnownCountry to

        -- both countries are known
        ( Just from, Just to ) ->
            db.distances
                |> Transport.getTransportBetween from to
                |> Result.map (Transport.applyTransportRatios airTransportRatio)
                |> Result.map
                    (\transport ->
                        { transport
                            | road =
                                if from == to then
                                    -- same country, add transport to hub once, ignore distance from transports.json
                                    from.distanceToHub

                                else
                                    -- different countries, add distances to hub at both ends
                                    Quantity.sum
                                        [ from.distanceToHub
                                        , transport.road
                                        , to.distanceToHub
                                        ]
                        }
                    )
                |> Result.map Just

        -- no countries are known; no distances returned
        ( Nothing, Nothing ) ->
            Ok Nothing


{-| Computes the transport distances and impacts from a transported mass.
-}
computeTransportedMassImpacts : Requirements db -> TransportOptions -> Maybe Country -> Maybe Country -> Mass -> Result String Transport
computeTransportedMassImpacts ({ config } as requirements) ({ byAir, cooling } as transportOptions) maybeFrom maybeTo mass =
    computeTransportDistance requirements byAir maybeFrom maybeTo
        -- Unknow distance: fallback to using default distances, adapted to desired options
        |> Result.map
            (config.transports.defaultDistance
                |> computeTransportDefaultDistance transportOptions
                |> Maybe.withDefault
            )
        -- remap cooled transportation modes if needed
        |> Result.map
            (if Maybe.withDefault False cooling then
                Transport.makeCooled

             else
                identity
            )
        -- compute resulting impacts
        |> Result.map (Transport.computeImpacts config.transports.modeProcesses mass)


{-| Computes transports impacts:

  - if we know the country of assembly, the summed impacts of transporting each component's elements to assembly,
    then the summed impacts of transporting the assembled product mass to distribution
  - if we don't know the country of assembly, the summed impacts of each component's elements transported using
    default unknown transport distances, then the assembled product mass to distribution

-}
computeTransports : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeTransports ({ config, db } as requirements) ({ assembly, transportOptions } as query) lifeCycle =
    Result.map2
        (\resultedElements maybeAssemblyCountry ->
            let
                transportElements fn =
                    resultedElements
                        |> List.map fn
                        |> RE.combine
                        |> Result.map Transport.sum
            in
            if List.isEmpty query.items then
                case maybeAssemblyCountry of
                    Just _ ->
                        Err "Une liste de composants vide ne peut être assemblée"

                    Nothing ->
                        Ok { lifeCycle | transports = emptyLifeCycleTransports }

            else
                Result.map2
                    (\toAssembly toDistribution ->
                        { lifeCycle | transports = LifeCycleTransport toAssembly toDistribution }
                    )
                    -- toAssembly
                    (transportElements <|
                        \( quantity, expandedElement, elementResults ) ->
                            -- element masses are per unit; scale by the parent item quantity
                            extractMass elementResults
                                |> Quantity.multiplyBy (toFloat (quantityToInt quantity))
                                |> computeTransportedMassImpacts requirements
                                    -- Notes:
                                    --   - air transport is always disabled before assembly
                                    --   - cooling before assembly is automatic and driven by the material process
                                    { transportOptions
                                        | byAir = Split.zero
                                        , cooling = Just (Process.isTransportedCooled expandedElement.material.process)
                                    }
                                    (getFinalElementCountry expandedElement)
                                    maybeAssemblyCountry
                    )
                    -- toDistribution
                    (lifeCycle.productMass
                        |> computeTransportedMassImpacts requirements
                            { transportOptions | cooling = Just (getTransportCooling requirements query) }
                            maybeAssemblyCountry
                            (Just config.distribution.country)
                    )
        )
        (query.items |> expandItems db |> Result.andThen (getResultedElementList lifeCycle.production))
        (Country.resolveMaybe assembly.country db.countries)
        |> RE.join


computeUseImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeUseImpacts ({ config, db } as requirements) query lifeCycle =
    getConsumptions requirements query
        |> expandConsumptions db.processes
        |> Result.map
            (\expandedQuantifiedProcesses ->
                { lifeCycle
                    | use =
                        expandedQuantifiedProcesses
                            |> List.map
                                (\{ amount, process } ->
                                    process
                                        |> Process.computeImpacts
                                            { elec = config.use.defaultElecProcess
                                            , heat = config.use.defaultHeatProcess
                                            }
                                        |> ImpactSet.multiplyBy
                                            (amount
                                                |> useProcessAmount lifeCycle process
                                                |> Amount.toFloat
                                            )
                                )
                }
            )


emptyDistributionResults : DistributionResults
emptyDistributionResults =
    { impacts = ImpactSet.empty
    , process = Nothing
    , volume = Quantity.zero
    }


emptyLifeCycle : LifeCycle
emptyLifeCycle =
    { assembly = emptyResults
    , distribution = emptyDistributionResults
    , endOfLife = ImpactSet.empty
    , packaging = []
    , productMass = Quantity.zero
    , production = emptyResults
    , transports = emptyLifeCycleTransports
    , use = []
    }


emptyLifeCycleTransports : LifeCycleTransport
emptyLifeCycleTransports =
    { toAssembly = Transport.default ImpactSet.empty
    , toDistribution = Transport.default ImpactSet.empty
    }


encodeApiComposition : Maybe Unit.Ratio -> Query -> LifeCycle -> Encode.Value
encodeApiComposition maybeDurability query lifeCycle =
    List.map2 (encodeApiCompositionItem maybeDurability)
        query.items
        (extractItems lifeCycle.production)
        |> Encode.list identity


encodeApiCompositionItem : Maybe Unit.Ratio -> Item -> Results -> Encode.Value
encodeApiCompositionItem maybeDurability item (Results results) =
    let
        impacts =
            getTotalImpacts (Results results)
                |> applyDurabilityToImpacts maybeDurability

        complements =
            results.complementsImpacts
                |> applyDurabilityToComplements maybeDurability
    in
    EU.optionalPropertiesObject
        [ ( "id", item.id |> Maybe.map encodeId )
        , ( "name", results.label |> Maybe.map Encode.string )
        , ( "quantity", results.quantity |> Encode.int |> Just )
        , ( "mass", results.mass |> Mass.inKilograms |> Encode.float |> Just )
        , ( "score"
          , complementPoints complements
                |> encodeApiScore (ImpactSet.getImpact Definition.Ecs impacts)
                |> Just
          )
        , ( "impacts", impacts |> ImpactSet.encodeExcept [ Definition.Ecs ] |> Just )
        , ( "complements"
          , complements
                |> Complement.encodeComplementsResultsAs Definition.Ecs
                |> Just
          )
        ]


encodeApiResponse : Definitions -> Query -> LifeCycle -> List ( String, Encode.Value )
encodeApiResponse definitions query lifeCycle =
    let
        lifeCycleImpacts =
            sumLifeCycleImpacts lifeCycle

        impacts =
            lifeCycleImpacts
                |> applyDurabilityToImpacts query.durability

        complements =
            extractComplementsImpacts lifeCycle.production
                |> applyDurabilityToComplements query.durability
    in
    [ ( "productMass"
      , lifeCycle.productMass
            |> Mass.inKilograms
            |> Encode.float
      )
    , ( "score"
      , complementPoints complements
            |> encodeApiScore (ImpactSet.getImpact Definition.Ecs impacts)
      )
    , ( "impacts", impacts |> ImpactSet.encodeExcept [ Definition.Ecs ] )
    , ( "complements", complements |> Complement.encodeComplementsResultsAs Definition.Ecs )
    , ( "subscores", lifeCycle |> encodeApiSubscores definitions query.durability lifeCycleImpacts )
    , ( "stages", lifeCycle |> encodeApiStages query.durability )
    , ( "composition", lifeCycle |> encodeApiComposition query.durability query )
    ]


encodeApiScore : Impact -> Impact -> Encode.Value
encodeApiScore ecs complements =
    Encode.object
        [ ( "ecs", Impact.encode ecs )
        , ( "complements", Impact.encode complements )
        ]


encodeApiStages : Maybe Unit.Ratio -> LifeCycle -> Encode.Value
encodeApiStages maybeDurability lifeCycle =
    let
        stages =
            stagesImpacts lifeCycle

        getEcs =
            Maybe.withDefault ImpactSet.empty
                >> applyDurabilityToImpacts maybeDurability
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.encode
    in
    Encode.object
        [ ( "materials", getEcs stages.materials )
        , ( "transform", getEcs stages.transform )
        , ( "assembly", getEcs stages.assembly )
        , ( "packaging", getEcs stages.packaging )
        , ( "transports", getEcs stages.transports )
        , ( "distribution", getEcs stages.distribution )
        , ( "usage", getEcs stages.usage )
        , ( "endOfLife", getEcs stages.endOfLife )
        ]


encodeApiSubscores : Definitions -> Maybe Unit.Ratio -> Impacts -> LifeCycle -> Encode.Value
encodeApiSubscores definitions maybeDurability lifeCycleImpacts lifeCycle =
    let
        areas =
            ImpactSet.toProtectionAreas definitions lifeCycleImpacts

        complements =
            extractComplementsImpacts lifeCycle.production
                |> Complement.mergeComplementsResultsImpacts
                |> ImpactSet.getImpact Definition.Ecs

        getEcs impact =
            impact
                |> applyDurabilityToImpact maybeDurability
                |> Impact.encode
    in
    Encode.object
        [ ( "biodiversity", getEcs areas.biodiversity )
        , ( "climate", getEcs areas.climate )
        , ( "health", getEcs areas.health )
        , ( "resources", getEcs areas.resources )
        , ( "complements", getEcs complements )
        ]


encodeLifeCycle : Maybe Trigram -> LifeCycle -> Encode.Value
encodeLifeCycle maybeTrigram lifeCycle =
    Encode.object
        [ ( "endOfLife"
          , case maybeTrigram of
                Just trigram ->
                    lifeCycle.endOfLife
                        |> ImpactSet.getImpact trigram
                        |> Impact.encode

                Nothing ->
                    ImpactSet.encode lifeCycle.endOfLife
          )
        , ( "distribution", encodeLifeCycleDistribution lifeCycle.distribution )
        , ( "production", encodeResults maybeTrigram lifeCycle.production )
        , ( "transport", encodeLifeCycleTransport lifeCycle.transports )
        , ( "use", Encode.list ImpactSet.encode lifeCycle.use )
        ]


encodeLifeCycleDistribution : DistributionResults -> Encode.Value
encodeLifeCycleDistribution distribution =
    EU.optionalPropertiesObject
        [ ( "impacts", distribution.impacts |> ImpactSet.encode |> Just )
        , ( "process", distribution.process |> Maybe.map (.id >> Process.encodeId) )
        , ( "volume", distribution.volume |> Volume.inCubicMeters |> Encode.float |> Just )
        ]


encodeLifeCycleTransport : LifeCycleTransport -> Encode.Value
encodeLifeCycleTransport v =
    Encode.object
        [ ( "toAssembly", Transport.encode v.toAssembly )
        , ( "toDistribution", Transport.encode v.toDistribution )
        ]


{-| Common reusable error strings
-}
errors :
    { elementNotFound : String
    , itemNotFound : String
    }
errors =
    { elementNotFound = "Élément introuvable"
    , itemNotFound = "Item introuvable"
    }


deadstockQtyVariation : Requirements db -> Query -> QuantityVariationRatio
deadstockQtyVariation requirements query =
    query
        |> getDeadstocks requirements
        |> Unit.wasteToQtyVariation


{-| The sequence of assembly and deastock quantity variations for a given simulation.

Note: "Unsold" goods are already assembled, so deadstock is inflated before the
assembly losses.

-}
getQueryQtyVariations : Requirements db -> Query -> Result String (List QuantityVariationRatio)
getQueryQtyVariations ({ db } as requirements) query =
    query
        |> getAssemblyOperations requirements
        |> expandAssembly db.processes
        |> Result.map
            (\operations ->
                (operations |> List.map .qtyVariationRatio)
                    -- deadstock is the last quantity variation: unsold goods are already assembled
                    ++ [ deadstockQtyVariation requirements query ]
            )


{-| Get an element's results at a given location in the results tree.
-}
getElementResult : ( Index, Index ) -> Results -> Result String Results
getElementResult ( itemIndex, elementIndex ) productionResults =
    extractItems productionResults
        |> LE.getAt itemIndex
        |> Result.fromMaybe errors.itemNotFound
        |> Result.andThen (extractItems >> LE.getAt elementIndex >> Result.fromMaybe errors.elementNotFound)


getEndOfLifeDetailedImpacts : Requirements db -> Bool -> LifeCycle -> DetailedEndOfLifeImpacts
getEndOfLifeDetailedImpacts { config, sector } recyclable lifeCycle =
    let
        productionMass =
            extractMass lifeCycle.production

        -- Note: Assembly losses and dead stock increase each element's incoming mass, so
        -- `productionMass` is the mass before those losses. End-of-life impacts are per material
        -- category, so scale every category by the same factor to bring those masses back to `productMass`
        massScaleRatio =
            if lifeCycle.productMass == Quantity.zero then
                1

            else
                Mass.inKilograms lifeCycle.productMass / Mass.inKilograms productionMass

        collectionRatio =
            sector |> getEndOfLifeSectorCollectionRate config recyclable

        nonCollectionRatio =
            Split.complement collectionRatio

        applyStrategies : Mass -> EndOfLifeStrategies -> ( Mass, EndOfLifeStrategies )
        applyStrategies mass { incinerating, landfilling, recycling } =
            ( mass
            , { incinerating = { incinerating | impacts = incinerating |> computeShareImpacts mass }
              , landfilling = { landfilling | impacts = landfilling |> computeShareImpacts mass }
              , recycling = { recycling | impacts = recycling |> computeShareImpacts mass }
              }
            )
    in
    lifeCycle.production
        |> getMaterialDistribution
        |> AnyDict.map
            (\materialCategory mass ->
                let
                    -- Bring this category's pre-assembly mass back to the finished product
                    scaledMass =
                        mass |> Quantity.multiplyBy massScaleRatio
                in
                { collected =
                    config.endOfLife.strategies.collected
                        |> AnyDict.get materialCategory
                        |> Maybe.withDefault config.endOfLife.strategies.default
                        |> applyStrategies (collectionRatio |> Split.applyToQuantity scaledMass)
                , nonCollected =
                    config.endOfLife.strategies.nonCollected
                        |> AnyDict.get materialCategory
                        |> Maybe.withDefault config.endOfLife.strategies.default
                        |> applyStrategies (nonCollectionRatio |> Split.applyToQuantity scaledMass)
                }
            )
        |> AnyDict.toList
        |> AnyDict.fromList Category.materialTypeToString


getEndOfLifeImpacts : Requirements db -> Bool -> LifeCycle -> Impacts
getEndOfLifeImpacts ({ config, sector } as requirements) recyclable lifeCycle =
    if config.endOfLife |> Config.sectorEnabled sector then
        lifeCycle
            |> getEndOfLifeDetailedImpacts requirements recyclable
            |> AnyDict.map
                (\_ { collected, nonCollected } ->
                    let
                        ( collectedStrategies, nonCollectedStrategies ) =
                            ( Tuple.second collected, Tuple.second nonCollected )
                    in
                    [ collectedStrategies.incinerating
                    , collectedStrategies.landfilling
                    , collectedStrategies.recycling
                    , nonCollectedStrategies.incinerating
                    , nonCollectedStrategies.landfilling
                    , nonCollectedStrategies.recycling
                    ]
                        |> List.map .impacts
                        |> ImpactSet.sumImpacts
                )
            |> AnyDict.values
            |> ImpactSet.sumImpacts

    else
        ImpactSet.empty


getEndOfLifeSectorCollectionRate : Config -> Bool -> Sector -> Split
getEndOfLifeSectorCollectionRate { endOfLife } recyclable sector =
    if recyclable then
        endOfLife.sectorCollectionRates
            |> AnyDict.get sector
            -- Assume every material is fully collected by default
            |> Maybe.withDefault Split.full

    else
        Split.zero


getEndOfLifeTotalMass : Requirements db -> LifeCycle -> Float
getEndOfLifeTotalMass requirements =
    getEndOfLifeDetailedImpacts requirements True
        >> AnyDict.values
        >> List.concatMap
            (\{ collected, nonCollected } ->
                [ Mass.inKilograms <| Tuple.first collected
                , Mass.inKilograms <| Tuple.first nonCollected
                ]
            )
        >> List.sum


{-| Create a list of expanded elements with their associated results and parent item quantity.
-}
getResultedElementList : Results -> List ExpandedItem -> Result String (List ResultedElement)
getResultedElementList productionResults =
    List.indexedMap
        (\itemIndex expandedItem ->
            expandedItem.elements
                |> List.indexedMap
                    (\elementIndex expandedElement ->
                        productionResults
                            |> getElementResult ( itemIndex, elementIndex )
                            |> Result.map (\results -> ( expandedItem.quantity, expandedElement, results ))
                    )
        )
        >> List.concat
        >> RE.combine


getTotalTransportImpacts : LifeCycleTransport -> Impacts
getTotalTransportImpacts transports =
    ImpactSet.sumImpacts
        [ transports.toAssembly.impacts
        , transports.toDistribution.impacts
        ]


loadEnergyMixes : Config -> Maybe Country -> Result String EnergyMixes
loadEnergyMixes config =
    Maybe.map
        (\{ electricityProcess, heatProcess } -> Ok <| EnergyMixes electricityProcess heatProcess)
        >> Maybe.withDefault
            (Ok
                { elec = config.production.defaultElecProcess
                , heat = config.production.defaultHeatProcess
                }
            )


stagesImpacts : LifeCycle -> Stages (Maybe Impacts)
stagesImpacts lifeCycle =
    lifeCycle.production
        |> extractItems
        -- component level
        |> List.concatMap extractItems
        -- element level
        |> List.concatMap extractItems
        |> List.foldl
            (\(Results { impacts, stage }) acc ->
                case stage of
                    Just AssemblyStage ->
                        { acc | assembly = acc.assembly |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Just MaterialStage ->
                        { acc | materials = acc.materials |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Just TransformStage ->
                        { acc | transform = acc.transform |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Just TransportStage ->
                        { acc | transports = acc.transports |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Nothing ->
                        acc
            )
            { assembly =
                lifeCycle.assembly
                    |> extractImpacts
                    |> (\impacts ->
                            if impacts == ImpactSet.empty then
                                Nothing

                            else
                                Just impacts
                       )
            , distribution = lifeCycle.distribution.impacts |> Just
            , endOfLife = lifeCycle.endOfLife |> Just
            , materials = Just ImpactSet.empty
            , packaging = lifeCycle.packaging |> ImpactSet.sumImpacts |> Just
            , transform = Just ImpactSet.empty
            , transports = getTotalTransportImpacts lifeCycle.transports |> Just
            , trims = Nothing
            , usage = lifeCycle.use |> ImpactSet.sumImpacts |> Just
            }


sumLifeCycleImpacts : LifeCycle -> Impacts
sumLifeCycleImpacts lifeCycle =
    ImpactSet.sumImpacts
        [ extractImpacts lifeCycle.production
        , extractComplementsImpacts lifeCycle.production |> Complement.mergeComplementsResultsImpacts
        , extractImpacts lifeCycle.assembly
        , lifeCycle.distribution.impacts
        , lifeCycle.endOfLife
        , lifeCycle.packaging |> ImpactSet.sumImpacts
        , lifeCycle.transports.toAssembly.impacts
        , lifeCycle.transports.toDistribution.impacts
        , lifeCycle.use |> ImpactSet.sumImpacts
        ]


{-| Return an Amount depending on the process category. If the process is mass dependent,
ignore provided amount and return the product mass in kilograms. Otherwise, return the amount.
-}
useProcessAmount : LifeCycle -> Process -> Amount -> Amount
useProcessAmount lifeCycle process amount =
    if List.member Category.ProductMassDependent process.categories then
        Amount.fromFloat <| Mass.inKilograms lifeCycle.productMass

    else
        amount


validateAssemblyProcessesUnit : List Process -> Result String ()
validateAssemblyProcessesUnit processes =
    if not <| List.all (.unit >> (==) Process.Kilogram) processes then
        "Les procédés d’assemblage doivent être exprimés en kg\u{00A0}: "
            ++ (processes
                    |> List.filter (.unit >> (/=) Process.Kilogram)
                    |> List.map (\process -> Process.getDisplayName process ++ " (" ++ Process.unitToString process.unit ++ ")")
                    |> String.join ", "
               )
            |> Err

    else
        Ok ()


validateTransformProcessesUnit : Process.Unit -> List ExpandedLocalizedProcess -> Result String (List ExpandedLocalizedProcess)
validateTransformProcessesUnit unit transforms =
    if not <| List.all (.process >> .unit >> (==) unit) transforms then
        "Les procédés de transformation ne partagent pas la même unité que la matière source ("
            ++ Process.unitToString unit
            ++ ")\u{00A0}: "
            ++ (transforms
                    |> List.filter (.process >> .unit >> (/=) unit)
                    |> List.map (\{ process } -> Process.getDisplayName process ++ " (" ++ Process.unitToString process.unit ++ ")")
                    |> String.join ", "
               )
            |> Err

    else
        Ok transforms
