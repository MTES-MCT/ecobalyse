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
    , empty
    , encode
    , encodeApiResponse
    , getEndOfLifeDetailedImpacts
    , getEndOfLifeSectorCollectionRate
    , getEndOfLifeTotalMass
    , loadEnergyMixes
    , stagesImpacts
    , sumAllImpacts
    , useProcessAmount
    )

import Data.Common.EncodeUtils as EU
import Data.Complement as Complement exposing (ComplementsImpacts, ComplementsResultsImpacts)
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Generic.AquaticPollution as AquaticPollution
import Data.Generic.Component as Component exposing (Component, Element, ExpandedElement, ExpandedLocalizedProcess)
import Data.Generic.Config as Config exposing (Config, EndOfLifeStrategies, EndOfLifeStrategy)
import Data.Generic.Item as Item exposing (ExpandedItem, Index, Item, Quantity)
import Data.Generic.Query as Query exposing (DistributionProcessError(..), Query, TransportOptions)
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results exposing (Results(..), Stage(..))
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
                        (\maybeCountry ->
                            loadEnergyMixes requirements.config maybeCountry
                                |> Result.andThen
                                    (\mixes ->
                                        List.foldl
                                            (\process -> Result.map (applyProcessStep requirements.config AssemblyStage process mixes maybeCountry))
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


applyDeadstockQtyVariation : Requirements db -> Query -> Mass -> Mass
applyDeadstockQtyVariation requirements query mass =
    mass |> Unit.applyQtyVariationRatio (deadstockQtyVariation requirements query)


applyDeadstockToProductMass : Requirements db -> Query -> LifeCycle -> LifeCycle
applyDeadstockToProductMass requirements query ({ productMass } as lifeCycle) =
    { lifeCycle
        | productMass =
            productMass |> applyDeadstockQtyVariation requirements query
    }


{-| Apply the durability coefficient to every stage impact except the use one:

    ((sum of all stage impacts − use stage impacts) / durability ratio) + use stage impacts.

-}
applyDurability : Maybe Unit.Ratio -> LifeCycle -> Impacts
applyDurability maybeDurability lifeCycle =
    ImpactSet.sumImpacts
        [ sumImpactsExceptUse lifeCycle
            |> applyDurabilityToImpacts maybeDurability
        , sumUseStageImpacts lifeCycle
        ]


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
applyProcessStep : Config -> Stage -> Process -> EnergyMixes -> Maybe Country -> Results -> Results
applyProcessStep config stage process energyMixes maybeCountry (Results { amount, label, impacts, items, mass, complementsImpacts }) =
    let
        aquaticPollutionSplit : Split
        aquaticPollutionSplit =
            Country.aquaticPollutionScenario maybeCountry
                |> AquaticPollution.ratio config.aquaticPollutionScenarios

        stepImpacts =
            process
                |> Process.computeImpacts energyMixes aquaticPollutionSplit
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
                                        (Results.extractMass results)
                                        previousCountry
                                        country
                                    |> Result.map (\results_ -> ( country, applyProcessStep requirements.config TransformStage process mixes country results_ ))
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
        |> Query.getAssemblyOperations requirements
        |> Query.expandAssembly requirements.db.processes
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
                    |> Result.map (List.foldr Results.add Results.empty)
                    |> Result.map (\(Results results) -> { empty | production = Results { results | label = Just "Production" } })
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
            Results.extractMass lifeCycle.production

        operations =
            Query.getAssemblyOperations requirements query
    in
    if List.isEmpty operations then
        Ok
            { lifeCycle
                | assembly = Results.empty

                -- No assembly, no waste: end product mass is the same as the production mass
                , productMass = productionMass
            }

    else
        operations
            |> Query.expandAssembly requirements.db.processes
            |> Result.andThen
                (\expandedProcesses ->
                    assemblyResultsFromMass productionMass
                        |> applyAssemblyOperations requirements assembly.country expandedProcesses
                        |> Result.map
                            (\assemblyResults ->
                                { lifeCycle
                                    | assembly = assemblyResults
                                    , productMass = Results.extractMass assemblyResults
                                }
                            )
                )


computeDistributionImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeDistributionImpacts ({ config } as requirements) query ({ distribution, productMass } as lifeCycle) =
    let
        finalProductVolume =
            computeVolumeFromMass productMass
    in
    case Query.getDistributionProcess requirements query of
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
    Component.expandElement requirements.db
        >> Result.andThen
            (\{ amount, material, transforms } ->
                amount
                    |> computeInitialAmount (List.map (.process >> .qtyVariationRatio) transforms)
                    |> Result.andThen
                        (\initialAmount ->
                            material.process
                                |> computeMaterialResults requirements initialAmount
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


{-| Compute a single component impact
-}
computeImpacts : Requirements db -> TransportOptions -> Component -> Result String Results
computeImpacts requirements transportOptions =
    .elements
        >> List.map (computeElementResults requirements transportOptions)
        >> RE.combine
        >> Result.map (List.foldr Results.add Results.empty)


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


computeItemResults : Requirements db -> TransportOptions -> List QuantityVariationRatio -> Item -> Result String Results
computeItemResults requirements transportOptions assemblyQtyVariationRatios { custom, id, quantity, unitMass } =
    let
        component_ =
            case id of
                Just id_ ->
                    Component.findById id_ requirements.db.components

                Nothing ->
                    Ok Component.empty
    in
    component_
        |> Result.andThen
            (\component ->
                custom
                    |> Item.customElements component
                    |> Item.scaleElementsToUnitMass requirements.db unitMass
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
        |> Result.map (List.foldr Results.add Results.empty)
        |> Result.map
            (\(Results { complementsImpacts, impacts, mass, materialType, items }) ->
                Results
                    { amount = Amount.fromFloat 0
                    , complementsImpacts =
                        complementsImpacts
                            |> List.repeat (Item.quantityToInt quantity)
                            |> Complement.sumComplementsResultsImpacts
                    , impacts =
                        impacts
                            |> List.repeat (Item.quantityToInt quantity)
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
                            |> List.repeat (Item.quantityToInt quantity)
                            |> Quantity.sum
                    , materialType = materialType
                    , quantity = Item.quantityToInt quantity
                    , stage = Nothing
                    }
            )


computeMaterialResults : Requirements db -> Amount -> Process -> Results
computeMaterialResults { config, sector } amount process =
    let
        impacts =
            -- Note: materials impacts embed energy ones
            process.impacts
                |> ImpactSet.multiplyBy (Amount.toFloat amount)

        complementImpacts =
            process.metadata
                |> Maybe.andThen .complements
                |> Maybe.map
                    (config.enabledComplements
                        |> Config.enabledComplementsFor sector
                        |> Complement.applyEnabled
                    )
                |> Maybe.map (applyComplementsResultsImpacts amount ImpactSet.empty)
                |> Maybe.withDefault Complement.emptyComplementsResultsImpacts

        mass =
            Component.massFromProcess amount process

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
        |> Query.expandPackagings db.processes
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
            ( Results.extractImpacts lifeCycle.production
            , lifeCycle.productMass
              -- New metadata complements should always be added and not substracted as before, that’s why we negate it
              -- here to stay compatible with the current implementations for Ecosystemic Services
            , Results.extractComplementsImpacts lifeCycle.production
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
                        Ok { lifeCycle | transports = emptyTransports }

            else
                Result.map2
                    (\toAssembly toDistribution ->
                        { lifeCycle | transports = LifeCycleTransport toAssembly toDistribution }
                    )
                    -- toAssembly
                    (transportElements <|
                        \( quantity, expandedElement, elementResults ) ->
                            -- element masses are per unit; scale by the parent item quantity
                            Results.extractMass elementResults
                                |> Quantity.multiplyBy (toFloat (Item.quantityToInt quantity))
                                |> computeTransportedMassImpacts requirements
                                    -- Notes:
                                    --   - air transport is always disabled before assembly
                                    --   - cooling before assembly is automatic and driven by the material process
                                    { transportOptions
                                        | byAir = Split.zero
                                        , cooling = Just (Process.isTransportedCooled expandedElement.material.process)
                                    }
                                    (Component.getFinalElementCountry expandedElement)
                                    maybeAssemblyCountry
                    )
                    -- toDistribution
                    (lifeCycle.productMass
                        |> computeTransportedMassImpacts requirements
                            { transportOptions | cooling = Just (Query.getTransportCooling requirements query) }
                            maybeAssemblyCountry
                            (Just config.distribution.country)
                    )
        )
        (query.items |> Item.expandItems db |> Result.andThen (getResultedElementList lifeCycle.production))
        (Country.resolveMaybe assembly.country db.countries)
        |> RE.join


computeUseImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeUseImpacts ({ config, db } as requirements) query lifeCycle =
    Query.getConsumptions requirements query
        |> Query.expandConsumptions db.processes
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
                                            Split.full
                                        |> ImpactSet.multiplyBy
                                            (amount
                                                |> useProcessAmount lifeCycle process
                                                |> Amount.toFloat
                                            )
                                )
                }
            )


computeVolumeFromMass : Mass -> Volume
computeVolumeFromMass =
    -- Note: for now, assume the volume in m3 is the same as the mass in kg/1000
    -- TODO: this is a temporary solution, we'll eventually need to get the proper volume per unit from the process
    Quantity.divideBy 1000
        >> Mass.inKilograms
        >> Volume.cubicMeters


deadstockQtyVariation : Requirements db -> Query -> QuantityVariationRatio
deadstockQtyVariation requirements query =
    query
        |> Query.getDeadstocks requirements
        |> Unit.wasteToQtyVariation


empty : LifeCycle
empty =
    { assembly = Results.empty
    , distribution = emptyDistributionResults
    , endOfLife = ImpactSet.empty
    , packaging = []
    , productMass = Quantity.zero
    , production = Results.empty
    , transports = emptyTransports
    , use = []
    }


emptyDistributionResults : DistributionResults
emptyDistributionResults =
    { impacts = ImpactSet.empty
    , process = Nothing
    , volume = Quantity.zero
    }


emptyTransports : LifeCycleTransport
emptyTransports =
    { toAssembly = Transport.default ImpactSet.empty
    , toDistribution = Transport.default ImpactSet.empty
    }


encode : Maybe Trigram -> LifeCycle -> Encode.Value
encode maybeTrigram lifeCycle =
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
        , ( "distribution", encodeDistribution lifeCycle.distribution )
        , ( "production", Results.encode maybeTrigram lifeCycle.production )
        , ( "transport", encodeTransport lifeCycle.transports )
        , ( "use", Encode.list ImpactSet.encode lifeCycle.use )
        ]


encodeApiComposition : Maybe Unit.Ratio -> Query -> LifeCycle -> Encode.Value
encodeApiComposition maybeDurability query lifeCycle =
    List.map2 (encodeApiCompositionItem maybeDurability)
        query.items
        (Results.extractItems lifeCycle.production)
        |> Encode.list identity


encodeApiCompositionItem : Maybe Unit.Ratio -> Item -> Results -> Encode.Value
encodeApiCompositionItem maybeDurability item (Results results) =
    let
        impacts =
            Results.getTotalImpacts (Results results)
                |> applyDurabilityToImpacts maybeDurability

        complements =
            results.complementsImpacts
                |> applyDurabilityToComplements maybeDurability
    in
    EU.optionalPropertiesObject
        [ ( "id", item.id |> Maybe.map Component.encodeId )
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
        impactsWithDurability =
            lifeCycle |> applyDurability query.durability

        complements =
            Results.extractComplementsImpacts lifeCycle.production
                |> applyDurabilityToComplements query.durability
    in
    [ ( "productMass"
      , lifeCycle.productMass
            |> Mass.inKilograms
            |> Encode.float
      )
    , ( "score"
      , complementPoints complements
            |> encodeApiScore (ImpactSet.getImpact Definition.Ecs impactsWithDurability)
      )
    , ( "impacts", impactsWithDurability |> ImpactSet.encodeExcept [ Definition.Ecs ] )
    , ( "complements", complements |> Complement.encodeComplementsResultsAs Definition.Ecs )
    , ( "subscores", lifeCycle |> encodeApiSubscores definitions query.durability impactsWithDurability )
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

        encodeStageEcs applyToStage =
            Maybe.withDefault ImpactSet.empty
                >> applyToStage
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.encode

        encodeCommonStageEcs =
            encodeStageEcs (applyDurabilityToImpacts maybeDurability)

        encodeUseStageEcs =
            encodeStageEcs identity
    in
    Encode.object
        [ ( "materials", encodeCommonStageEcs stages.materials )
        , ( "transform", encodeCommonStageEcs stages.transform )
        , ( "assembly", encodeCommonStageEcs stages.assembly )
        , ( "packaging", encodeCommonStageEcs stages.packaging )
        , ( "transports", encodeCommonStageEcs stages.transports )
        , ( "distribution", encodeCommonStageEcs stages.distribution )
        , ( "usage", encodeUseStageEcs stages.usage )
        , ( "endOfLife", encodeCommonStageEcs stages.endOfLife )
        ]


encodeApiSubscores : Definitions -> Maybe Unit.Ratio -> Impacts -> LifeCycle -> Encode.Value
encodeApiSubscores definitions maybeDurability impactsWithDurability lifeCycle =
    let
        areas =
            ImpactSet.toProtectionAreas definitions impactsWithDurability

        complements =
            Results.extractComplementsImpacts lifeCycle.production
                |> Complement.mergeComplementsResultsImpacts
                |> ImpactSet.getImpact Definition.Ecs
                |> applyDurabilityToImpact maybeDurability
    in
    Encode.object
        [ ( "biodiversity", Impact.encode areas.biodiversity )
        , ( "climate", Impact.encode areas.climate )
        , ( "health", Impact.encode areas.health )
        , ( "resources", Impact.encode areas.resources )
        , ( "complements", Impact.encode complements )
        ]


encodeDistribution : DistributionResults -> Encode.Value
encodeDistribution distribution =
    EU.optionalPropertiesObject
        [ ( "impacts", distribution.impacts |> ImpactSet.encode |> Just )
        , ( "process", distribution.process |> Maybe.map (.id >> Process.encodeId) )
        , ( "volume", distribution.volume |> Volume.inCubicMeters |> Encode.float |> Just )
        ]


encodeTransport : LifeCycleTransport -> Encode.Value
encodeTransport v =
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


{-| Get an element's results at a given location in the results tree.
-}
getElementResult : ( Index, Index ) -> Results -> Result String Results
getElementResult ( itemIndex, elementIndex ) productionResults =
    Results.extractItems productionResults
        |> LE.getAt itemIndex
        |> Result.fromMaybe errors.itemNotFound
        |> Result.andThen (Results.extractItems >> LE.getAt elementIndex >> Result.fromMaybe errors.elementNotFound)


getEndOfLifeDetailedImpacts : Requirements db -> Bool -> LifeCycle -> DetailedEndOfLifeImpacts
getEndOfLifeDetailedImpacts { config, sector } recyclable lifeCycle =
    let
        productionMass =
            Results.extractMass lifeCycle.production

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
        |> Results.getMaterialDistribution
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


{-| The sequence of assembly and deastock quantity variations for a given simulation.

Note: "Unsold" goods are already assembled, so deadstock is inflated before the
assembly losses.

-}
getQueryQtyVariations : Requirements db -> Query -> Result String (List QuantityVariationRatio)
getQueryQtyVariations ({ db } as requirements) query =
    query
        |> Query.getAssemblyOperations requirements
        |> Query.expandAssembly db.processes
        |> Result.map
            (\operations ->
                (operations |> List.map .qtyVariationRatio)
                    -- deadstock is the last quantity variation: unsold goods are already assembled
                    ++ [ deadstockQtyVariation requirements query ]
            )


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
    let
        addScaledImpacts quantity impacts =
            Maybe.map
                (\current ->
                    ImpactSet.sumImpacts
                        [ current
                        , impacts |> ImpactSet.multiplyBy (toFloat quantity)
                        ]
                )

        addStage quantity (Results { impacts, stage }) acc =
            case stage of
                Just AssemblyStage ->
                    { acc | assembly = acc.assembly |> addScaledImpacts quantity impacts }

                Just MaterialStage ->
                    { acc | materials = acc.materials |> addScaledImpacts quantity impacts }

                Just TransformStage ->
                    { acc | transform = acc.transform |> addScaledImpacts quantity impacts }

                Just TransportStage ->
                    { acc | transports = acc.transports |> addScaledImpacts quantity impacts }

                Nothing ->
                    acc
    in
    Results.foldStageNodes
        (\{ node, quantity } -> addStage quantity node)
        { assembly =
            lifeCycle.assembly
                |> Results.extractImpacts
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
        , usage = lifeCycle |> sumUseStageImpacts |> Just
        }
        lifeCycle.production


sumAllImpacts : LifeCycle -> Impacts
sumAllImpacts lifeCycle =
    ImpactSet.sumImpacts
        [ sumImpactsExceptUse lifeCycle
        , sumUseStageImpacts lifeCycle
        ]


sumImpactsExceptUse : LifeCycle -> Impacts
sumImpactsExceptUse lifeCycle =
    ImpactSet.sumImpacts
        [ Results.extractImpacts lifeCycle.production
        , Results.extractComplementsImpacts lifeCycle.production |> Complement.mergeComplementsResultsImpacts
        , Results.extractImpacts lifeCycle.assembly
        , lifeCycle.distribution.impacts
        , lifeCycle.endOfLife
        , lifeCycle.packaging |> ImpactSet.sumImpacts
        , lifeCycle.transports.toAssembly.impacts
        , lifeCycle.transports.toDistribution.impacts
        ]


sumUseStageImpacts : LifeCycle -> Impacts
sumUseStageImpacts lifeCycle =
    lifeCycle.use |> ImpactSet.sumImpacts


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
