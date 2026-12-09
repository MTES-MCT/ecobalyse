module Data.Generic.LifeCycleTest exposing (..)

import Data.Complement as Complement
import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Generic.Amount as Amount
import Data.Generic.Component as Component
import Data.Generic.Item as Item exposing (Item)
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Query as Query exposing (defaultTransportOptions, empty, emptyAssembly)
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results exposing (Results(..))
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category
import Data.Sector as Sector
import Data.Split as Split
import Data.Transport as Transport
import Data.Unit as Unit
import Dict.Any as AnyDict
import Expect
import GenericFixtures exposing (chair)
import GenericTestUtils as GTU
import Json.Decode as Decode
import Length
import List.Extra as LE
import Mass
import Quantity
import Result.Extra as RE
import Test exposing (..)
import TestUtils
    exposing
        ( decodeJsonThen
        , expectAllSucceed
        , expectFloatDifferent
        , expectFloatMostlyEqual
        , expectOk
        , expectResultErrorContains
        , it
        , itFromResult
        , itFromResult2
        , suiteFromResult
        , suiteFromResult2
        , suiteFromResult3
        , suiteWithDb
        )
import Volume


suite : Test
suite =
    suiteWithDb "Data.Generic.LifeCycle" <|
        \db ->
            let
                -- these will be adapted and used as test transform processes
                ( fading, weaving ) =
                    ( db.textile.wellKnown.fading
                    , db.textile.wellKnown.weaving
                    )

                fixtures =
                    GenericFixtures.fixtures db
            in
            [ describe "applyDurability" <|
                let
                    ecsImpacts impactFloat =
                        ImpactSet.insertWithoutAggregateComputation Definition.Ecs
                            (Impact.fromFloat impactFloat)
                            ImpactSet.empty

                    emptyLifeCycle =
                        LifeCycle.empty

                    lifeCycleEcs { production, use } =
                        { emptyLifeCycle
                            | production =
                                Results
                                    { amount = Amount.fromFloat 0
                                    , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                    , impacts = ecsImpacts production
                                    , items = []
                                    , label = Nothing
                                    , mass = Quantity.zero
                                    , materialType = Nothing
                                    , quantity = 1
                                    , stage = Nothing
                                    }
                            , use = [ ecsImpacts use ]
                        }

                    expectWithDurability durability expected =
                        LifeCycle.applyDurability (durability |> Maybe.map Unit.ratio)
                            >> ImpactSet.getImpact Definition.Ecs
                            >> Impact.toFloat
                            >> expectFloatMostlyEqual expected
                in
                [ -- ((100 + 40) - 40) / 2 + 40 = 90
                  it "should divide every impact except use"
                    (lifeCycleEcs { production = 100, use = 40 }
                        |> expectWithDurability (Just 2) 90
                    )

                -- no custom durability (so == 1), so the sum is kept: 100 + 40 = 140
                , it "should keep the plain sum when durability is omitted"
                    (lifeCycleEcs { production = 100, use = 40 }
                        |> expectWithDurability Nothing 140
                    )

                -- ((0 + 40) - 40) / 2 + 40 = 40
                , it "should leave a use-only score unchanged"
                    (lifeCycleEcs { production = 0, use = 40 }
                        |> expectWithDurability (Just 2) 40
                    )
                ]
            , suiteFromResult "setupRequirements"
                (GTU.createTestRequirements db)
                (\requirements ->
                    [ describe "applyTransforms"
                        [ let
                            getTestMass transforms =
                                Results
                                    { amount = Amount.fromFloat 1
                                    , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                    , impacts = ImpactSet.empty
                                    , items = []
                                    , label = Nothing
                                    , mass = Mass.kilogram
                                    , materialType = Nothing
                                    , quantity = 1
                                    , stage = Nothing
                                    }
                                    |> LifeCycle.applyTransforms requirements
                                        defaultTransportOptions
                                        Nothing
                                        Process.Kilogram
                                        (List.map Component.nonLocalizedExpandedProcess transforms)
                                    |> Result.withDefault Results.empty
                                    |> Results.extractMass
                                    |> Mass.inKilograms
                          in
                          describe "qtyVariationRatio"
                            [ it "should not apply any quantity variation ratio when no transforms are passed"
                                (getTestMass []
                                    |> expectFloatMostlyEqual 1
                                )
                            , it "should apply quantity variation ratio when one transform is passed"
                                (getTestMass [ { weaving | qtyVariationRatio = Unit.qtyVariationRatio 0.2 } ]
                                    |> expectFloatMostlyEqual 0.2
                                )
                            , it "should apply quantity variation superior to 1"
                                (getTestMass [ { weaving | qtyVariationRatio = Unit.qtyVariationRatio 2 } ]
                                    |> expectFloatMostlyEqual 2
                                )
                            , it "should apply quantity variation ratio sequentially when multiple transforms are passed"
                                (getTestMass
                                    [ { weaving | qtyVariationRatio = Unit.qtyVariationRatio 0.5 }
                                    , { weaving | qtyVariationRatio = Unit.qtyVariationRatio 0.5 }
                                    ]
                                    |> expectFloatMostlyEqual 0.25
                                )
                            ]
                        , let
                            getTestEcsImpact transforms =
                                Results
                                    { amount = Amount.fromFloat 1
                                    , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                    , impacts = ImpactSet.empty
                                    , items = []
                                    , label = Nothing
                                    , mass = Mass.kilogram
                                    , materialType = Nothing
                                    , quantity = 1
                                    , stage = Nothing
                                    }
                                    |> LifeCycle.applyTransforms requirements
                                        defaultTransportOptions
                                        Nothing
                                        Process.Kilogram
                                        (List.map Component.nonLocalizedExpandedProcess transforms)
                                    |> Result.withDefault Results.empty
                                    |> GTU.extractEcsImpact
                          in
                          describe "impacts"
                            [ it "should not add impacts when no transforms are passed"
                                (getTestEcsImpact []
                                    |> expectFloatMostlyEqual 0
                                )
                            , it "should add impacts when one transform is passed (no elec, no heat)"
                                (getTestEcsImpact
                                    [ fading
                                        |> resetProcessElecAndHeat
                                        |> setProcessEcsImpact (Impact.fromFloat 10)
                                    ]
                                    |> Expect.within (Expect.Absolute 1) 95
                                )
                            , it "should add impacts when one transform is passed (including elec and heat)"
                                (getTestEcsImpact
                                    [ { fading
                                        | impacts =
                                            fading.impacts
                                                |> ImpactSet.insertWithoutAggregateComputation Definition.Ecs (Impact.fromFloat 10)
                                      }
                                    ]
                                    |> Expect.within (Expect.Absolute 1) 505
                                )
                            , itFromResult "should compute apply custom mix impacts when a transform step country is set"
                                -- fetch first country with mixes different from defaults
                                (requirements.db.countries
                                    |> Sector.anyOf [ requirements.sector ]
                                    |> List.filter
                                        (\{ electricityProcess, heatProcess } ->
                                            (electricityProcess /= requirements.config.production.defaultElecProcess)
                                                || (heatProcess /= requirements.config.production.defaultHeatProcess)
                                        )
                                    |> List.head
                                    |> Result.fromMaybe "No country found with mixes different from defaults"
                                )
                                (\country ->
                                    let
                                        getImpact steps =
                                            Results
                                                { amount = Amount.fromFloat 1
                                                , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                                , impacts = ImpactSet.empty
                                                , items = []
                                                , label = Nothing
                                                , mass = Mass.kilogram
                                                , materialType = Nothing
                                                , quantity = 1
                                                , stage = Nothing
                                                }
                                                |> LifeCycle.applyTransforms requirements
                                                    defaultTransportOptions
                                                    Nothing
                                                    Process.Kilogram
                                                    steps
                                                |> Result.withDefault Results.empty
                                                |> GTU.extractEcsImpact

                                        ( defaultImpact, localizedImpact ) =
                                            ( getImpact [ Component.nonLocalizedExpandedProcess fading ]
                                            , getImpact [ { country = Just country, process = fading } ]
                                            )
                                    in
                                    expectFloatDifferent defaultImpact localizedImpact
                                )
                            , it "should add impacts when multiple transforms are passed (no elec, no heat)"
                                (getTestEcsImpact
                                    [ fading |> resetProcessElecAndHeat |> setProcessEcsImpact (Impact.fromFloat 10)
                                    , fading |> resetProcessElecAndHeat |> setProcessEcsImpact (Impact.fromFloat 20)
                                    ]
                                    |> Expect.within (Expect.Absolute 1) 200
                                )
                            , it "should add impacts when multiple transforms are passed (including elec and heat)"
                                (getTestEcsImpact
                                    [ fading |> setProcessEcsImpact (Impact.fromFloat 10)
                                    , fading |> setProcessEcsImpact (Impact.fromFloat 20)
                                    ]
                                    |> Expect.within (Expect.Absolute 1) 1021
                                )
                            ]
                        , suiteFromResult "unit mismatch"
                            fixtures.injectionMoulding
                            (\transformInKg ->
                                [ it "should reject when the unit of the material and the transforms do not match"
                                    (Results
                                        { amount = Amount.fromFloat 1
                                        , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                        , impacts = ImpactSet.empty
                                        , items = []
                                        , label = Nothing
                                        , mass = Mass.kilogram
                                        , materialType = Nothing
                                        , quantity = 1
                                        , stage = Nothing
                                        }
                                        |> LifeCycle.applyTransforms requirements
                                            defaultTransportOptions
                                            Nothing
                                            Process.CubicMeter
                                            [ Component.nonLocalizedExpandedProcess transformInKg ]
                                        |> Expect.equal (Err "Les procédés de transformation ne partagent pas la même unité que la matière source (m3)\u{00A0}: Moulage par injection (kg)")
                                    )
                                ]
                            )
                        , let
                            getTestResults transforms =
                                Results
                                    { amount = Amount.fromFloat 1
                                    , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                    , impacts = ImpactSet.empty |> ImpactSet.insertWithoutAggregateComputation Definition.Ecs (Impact.fromFloat 100)
                                    , items = []
                                    , label = Nothing
                                    , mass = Mass.kilogram
                                    , materialType = Nothing
                                    , quantity = 1
                                    , stage = Nothing
                                    }
                                    |> LifeCycle.applyTransforms requirements
                                        defaultTransportOptions
                                        Nothing
                                        Process.Kilogram
                                        (List.map Component.nonLocalizedExpandedProcess transforms)
                                    |> Result.withDefault Results.empty
                          in
                          describe "impacts & qtyVariationRatio"
                            [ let
                                noElecAndNoHeat =
                                    getTestResults
                                        [ fading
                                            |> resetProcessElecAndHeat
                                            |> setProcessQtyVariationRatio (Unit.qtyVariationRatio 0.5)
                                            |> setProcessEcsImpact (Impact.fromFloat 10)
                                        , fading
                                            |> resetProcessElecAndHeat
                                            |> setProcessQtyVariationRatio (Unit.qtyVariationRatio 0.5)
                                            |> setProcessEcsImpact (Impact.fromFloat 20)
                                        ]
                              in
                              describe "excluding elec and heat"
                                [ -- Note: impacts are always computed from input mass
                                  -- 100 + (1kg * 10) + (0.5kg * 20) = 120
                                  it "should handle impacts+qtyVariationRatio when applying transforms: impacts"
                                    (noElecAndNoHeat
                                        |> GTU.extractEcsImpact
                                        |> Expect.within (Expect.Absolute 1) 248
                                    )

                                -- (1kg * 0.5) * 0.5 == 0.25
                                , it "should handle impacts+qtyVariationRatio when applying transforms: mass"
                                    (noElecAndNoHeat
                                        |> Results.extractMass
                                        |> Mass.inKilograms
                                        |> Expect.within (Expect.Absolute 0.01) 0.25
                                    )
                                ]
                            , let
                                withElecAndHeat =
                                    getTestResults
                                        [ fading
                                            |> setProcessQtyVariationRatio (Unit.qtyVariationRatio 0.5)
                                            |> setProcessEcsImpact (Impact.fromFloat 10)
                                        , fading
                                            |> setProcessQtyVariationRatio (Unit.qtyVariationRatio 0.5)
                                            |> setProcessEcsImpact (Impact.fromFloat 20)
                                        ]
                              in
                              describe "including elec and heat"
                                [ it "should handle impacts+qtyVariationRatio when applying transforms: impacts"
                                    (withElecAndHeat
                                        |> GTU.extractEcsImpact
                                        |> Expect.within (Expect.Absolute 1) 863
                                    )
                                , it "should handle impacts+qtyVariationRatio when applying transforms: mass"
                                    (withElecAndHeat
                                        |> Results.extractMass
                                        |> Mass.inKilograms
                                        |> Expect.within (Expect.Absolute 0.01) 0.25
                                    )
                                ]
                            ]
                        , describe "transports" <|
                            let
                                extractTransportStagesCount kind results =
                                    results
                                        |> Results.extractItems
                                        |> List.filter (Results.extractStage >> (==) (Just kind))
                                        |> List.length

                                extractStages results =
                                    results
                                        |> Results.extractItems
                                        |> List.filterMap Results.extractStage

                                getResults cooling localizedTransforms =
                                    Results
                                        { amount = Amount.fromFloat 1
                                        , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                        , impacts = ImpactSet.empty
                                        , items = []
                                        , label = Nothing
                                        , mass = Mass.kilogram
                                        , materialType = Nothing
                                        , quantity = 1
                                        , stage = Nothing
                                        }
                                        |> LifeCycle.applyTransforms requirements
                                            cooling
                                            Nothing
                                            Process.Kilogram
                                            localizedTransforms
                                        |> Result.withDefault Results.empty
                            in
                            [ it "should add one transport stage per transform step"
                                (getResults defaultTransportOptions
                                    [ Component.nonLocalizedExpandedProcess fading
                                    , Component.nonLocalizedExpandedProcess fading
                                    ]
                                    |> extractTransportStagesCount Results.TransportStage
                                    |> Expect.equal 2
                                )
                            , it "should add no transport stage when no transform is applied"
                                (getResults defaultTransportOptions []
                                    |> extractTransportStagesCount Results.TransportStage
                                    |> Expect.equal 0
                                )
                            , it "should insert transport before each transform stage"
                                (getResults defaultTransportOptions
                                    [ Component.nonLocalizedExpandedProcess fading
                                    , Component.nonLocalizedExpandedProcess fading
                                    ]
                                    |> extractStages
                                    |> Expect.equal
                                        [ Results.TransportStage
                                        , Results.TransformStage
                                        , Results.TransportStage
                                        , Results.TransformStage
                                        ]
                                )
                            , itFromResult "should never feature air transport for intermediary transport, even when byAir is set"
                                (db.countries |> Country.findByCode CountryCode.france)
                                (\france ->
                                    let
                                        getEcsForByAir byAir =
                                            getResults { defaultTransportOptions | byAir = byAir }
                                                [ { country = Just france, process = fading }
                                                , { country = Just france, process = fading }
                                                ]
                                                |> GTU.extractEcsImpact
                                    in
                                    -- forcing air transport ratio to full must not change the result, as it's always
                                    -- reset to zero at the transform step level
                                    getEcsForByAir Split.full
                                        |> expectFloatMostlyEqual (getEcsForByAir Split.zero)
                                )
                            ]
                        ]
                    , describe "assembledMass"
                        [ itFromResult2 "should keep the displayed component mass as post-assembly mass"
                            fixtures.confection
                            (Process.idFromString GTU.nonExistentUuid)
                            (\confection missingId ->
                                let
                                    preAssemblyMass =
                                        Mass.kilograms 1.25

                                    queryWith operations =
                                        { empty
                                            | assembly = { emptyAssembly | operations = Just operations }
                                        }
                                in
                                expectAllSucceed
                                    [ preAssemblyMass
                                        |> LifeCycle.assembledMass requirements (queryWith [ confection.id ])
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual
                                            (1.25 * Unit.qtyVariationRatioToFloat confection.qtyVariationRatio)
                                    , preAssemblyMass
                                        |> LifeCycle.assembledMass requirements (queryWith [ missingId ])
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual 1.25
                                    , preAssemblyMass
                                        |> LifeCycle.assembledMass requirements empty
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual 1.25
                                    ]
                            )
                        ]
                    , describe "compute"
                        [ it "should compute results from decoded component items"
                            (chair
                                |> Result.andThen (computeItemsWithRequirements requirements)
                                |> Result.map (.production >> GTU.extractEcsImpact)
                                |> TestUtils.expectResultMostlyEqual 276.8147824
                            )
                        , it "should compute results from decoded component items with custom component elements"
                            ("""[
                                    {
                                        "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                                        "quantity": 4,
                                        "custom": {
                                            "elements": [
                                                {
                                                    "amount": 0.00044,
                                                    "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                                                    "transforms": []
                                                }
                                            ]
                                        }
                                    }
                                    , { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }
                                    , { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                ]"""
                                |> decodeJsonThen (Decode.list Item.decode) (computeItemsWithRequirements requirements)
                                |> Result.map (.production >> GTU.extractEcsImpact)
                                |> TestUtils.expectResultMostlyEqual 282.4819824
                            )
                        , suiteFromResult "distribution impacts"
                            -- setup
                            chair
                            -- tests
                            (\chairItems ->
                                let
                                    requirementsDb =
                                        requirements.db
                                in
                                [ suiteFromResult "when no default distribution process is available"
                                    -- setup
                                    (chairItems
                                        |> computeItemsWithRequirements
                                            { requirements
                                                | db =
                                                    { requirementsDb
                                                        | processes =
                                                            requirementsDb.processes
                                                                -- Filter out all distribution processes so we can test a fallback
                                                                |> LE.removeWhen (.categories >> List.member Category.Distribution)
                                                    }
                                            }
                                    )
                                    -- tests
                                    (\lifeCycle ->
                                        [ it "should compute volume"
                                            (lifeCycle.distribution.volume
                                                |> Volume.inCubicMeters
                                                |> Expect.greaterThan 0
                                            )
                                        , it "should expose no process"
                                            (lifeCycle.distribution.process
                                                |> Expect.equal Nothing
                                            )
                                        , it "should compute empty impacts"
                                            (lifeCycle.distribution.impacts
                                                |> Expect.equal ImpactSet.empty
                                            )
                                        ]
                                    )
                                , suiteFromResult "when an explicit distribution process is specified"
                                    -- setup
                                    (requirementsDb.processes
                                        |> List.head
                                        |> Result.fromMaybe "no processes available"
                                        |> Result.map
                                            (\randomProcess ->
                                                let
                                                    -- update a random process to be our test distribution one
                                                    testDistributionProcess =
                                                        { randomProcess
                                                            | categories = [ Category.Distribution ]
                                                            , sectors = [ requirements.sector ]
                                                            , unit = Process.CubicMeter
                                                        }
                                                in
                                                ( testDistributionProcess
                                                , { requirements
                                                    | db =
                                                        { requirementsDb
                                                            | processes = testDistributionProcess :: requirementsDb.processes
                                                        }
                                                  }
                                                )
                                            )
                                    )
                                    -- tests
                                    (\( testDistributionProcess, testRequirements ) ->
                                        [ suiteFromResult "distribution result tests"
                                            (empty
                                                |> Query.setItems chairItems
                                                |> Query.updateDistribution (Just testDistributionProcess.id)
                                                |> LifeCycle.compute testRequirements
                                                |> Result.map .distribution
                                            )
                                            (\distribution ->
                                                [ it "should compute volume"
                                                    (distribution.volume
                                                        |> Volume.inCubicMeters
                                                        |> Expect.greaterThan 0
                                                    )
                                                , it "should expose the process"
                                                    (distribution.process
                                                        |> Expect.equal (Just testDistributionProcess)
                                                    )
                                                , it "should compute non-empty impacts"
                                                    (distribution.impacts
                                                        |> ImpactSet.getImpact Definition.Ecs
                                                        |> Impact.toFloat
                                                        |> Expect.greaterThan 0
                                                    )
                                                ]
                                            )
                                        ]
                                    )
                                , it "should propagate the error for an unknown explicit distribution process"
                                    -- Non-existing distribution process id
                                    (Process.idFromString GTU.nonExistentUuid
                                        |> Result.map
                                            (\missingDistributionId ->
                                                empty
                                                    |> Query.setItems chairItems
                                                    |> Query.updateDistribution (Just missingDistributionId)
                                                    |> LifeCycle.compute requirements
                                            )
                                        |> Result.withDefault (Err "Invalid process id fixture")
                                        |> expectResultErrorContains "Procédé introuvable par id"
                                    )
                                ]
                            )
                        , suiteFromResult3 "should apply dead stock after assembly losses"
                            -- fixtures
                            ("T-shirt/Polo" |> GTU.findProductCategoryByLabel requirements)
                            ("Pied 70 cm (plein bois)" |> findComponentByName requirements)
                            ("Fake assembly process with 50% waste" |> GTU.findProcessByLabel requirements)
                            -- tests
                            (\deadstockCategory component halfWaste ->
                                [ suiteFromResult "should compute the lifecycle"
                                    (LifeCycle.compute requirements
                                        { empty
                                            | assembly = { emptyAssembly | operations = Just [ halfWaste.id, halfWaste.id ] }
                                            , items = [ Item.createItem component.id ]
                                            , product = Just deadstockCategory.id
                                        }
                                    )
                                    (\{ assembly, productMass, production } ->
                                        let
                                            assemblyMass =
                                                assembly |> Results.extractMass |> Mass.inKilograms

                                            assemblyRatio =
                                                Unit.qtyVariationRatioToFloat halfWaste.qtyVariationRatio

                                            deadstockRatio =
                                                Split.fifteen |> Unit.wasteToQtyVariation |> Unit.qtyVariationRatioToFloat

                                            soldMass =
                                                productMass |> Mass.inKilograms
                                        in
                                        [ it "should \"sell\" outgoing assembly mass, minus deadstocks"
                                            (soldMass
                                                |> expectFloatMostlyEqual (assemblyMass * deadstockRatio)
                                            )
                                        , it "should produce enough to cover both assembly losses and deadstocks"
                                            (production
                                                |> Results.extractMass
                                                |> Mass.inKilograms
                                                |> expectFloatMostlyEqual (soldMass / assemblyRatio / assemblyRatio / deadstockRatio)
                                            )
                                        ]
                                    )
                                ]
                            )
                        ]
                    , describe "computeElementResults"
                        [ suiteFromResult "basic tests"
                            -- setup
                            (GTU.findProcessByLabel requirements "Production de fibres de coton"
                                |> Result.andThen
                                    (\cotton ->
                                        LifeCycle.computeElementResults requirements
                                            defaultTransportOptions
                                            { amount = Amount.fromFloat 1
                                            , material = { country = Nothing, id = cotton.id }

                                            -- Note: weaving waste: 0.06253, fading: 0
                                            , transforms =
                                                [ Component.nonLocalizedProcess weaving.id
                                                , Component.nonLocalizedProcess fading.id
                                                ]
                                            }
                                    )
                            )
                            -- tests
                            (\elementResults ->
                                [ it "should compute element impacts"
                                    (elementResults
                                        |> GTU.extractEcsImpact
                                        |> Expect.within (Expect.Absolute 1) 2391
                                    )
                                , it "should compute element mass"
                                    (elementResults
                                        |> Results.extractMass
                                        |> Mass.inKilograms
                                        |> Expect.within (Expect.Absolute 0.000001) 1
                                    )
                                ]
                            )
                        , suiteFromResult2 "unit preservation"
                            fixtures.wood
                            fixtures.sawing
                            (\materialInCubicMeters transformInCubicMeters ->
                                let
                                    results =
                                        { amount = Amount.fromFloat 1
                                        , material = { country = Nothing, id = materialInCubicMeters.id }
                                        , transforms = [ Component.nonLocalizedProcess transformInCubicMeters.id ]
                                        }
                                            |> LifeCycle.computeElementResults requirements defaultTransportOptions
                                in
                                [ it "should compute impacts according on material unit"
                                    (results
                                        |> Result.map GTU.extractEcsImpact
                                        |> Result.withDefault 0
                                        |> Expect.within (Expect.Absolute 1) 125656.36
                                    )
                                , it "should compute mass according on material unit"
                                    (results
                                        |> Result.map (Results.extractMass >> Mass.inKilograms)
                                        |> Result.withDefault 0
                                        |> Expect.within (Expect.Absolute 1) 660
                                    )
                                ]
                            )
                        , suiteFromResult "missing massPerUnit defaults to 0"
                            (fixtures.wood
                                |> Result.andThen
                                    (\woodProcess ->
                                        { amount = Amount.fromFloat 1
                                        , material = { country = Nothing, id = woodProcess.id }
                                        , transforms = []
                                        }
                                            |> LifeCycle.computeElementResults
                                                (GTU.updateRequirementsProcess woodProcess (\p -> { p | massPerUnit = Nothing }) requirements)
                                                defaultTransportOptions
                                    )
                            )
                            (\results ->
                                [ it "should compute mass as 0 when a non-kg process features an unknown massPerUnit"
                                    (results
                                        |> Results.extractMass
                                        |> Mass.inKilograms
                                        |> Expect.equal 0
                                    )
                                ]
                            )
                        , suiteFromResult2 "compute metadata complements"
                            fixtures.wood
                            fixtures.sawing
                            (\materialInCubicMeters transformInCubicMeters ->
                                let
                                    results =
                                        { amount = Amount.fromFloat 1
                                        , material = { country = Nothing, id = materialInCubicMeters.id }
                                        , transforms = [ Component.nonLocalizedProcess transformInCubicMeters.id ]
                                        }
                                            |> LifeCycle.computeElementResults requirements defaultTransportOptions
                                in
                                [ it "should compute complements impacts according on material unit"
                                    (results
                                        |> Result.map extractComplementEcsImpact
                                        |> Result.withDefault 0
                                        |> expectFloatMostlyEqual 1.4146
                                    )
                                ]
                            )
                        , suiteFromResult "microfibers complement is apparel-only"
                            -- Cotton featuring microfibers
                            (GTU.findProcessByUuidString requirements "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
                            (\cotton ->
                                let
                                    cottonComplementEcsFor sector =
                                        { amount = Amount.fromFloat 1
                                        , material = { country = Nothing, id = cotton.id }
                                        , transforms = []
                                        }
                                            |> LifeCycle.computeElementResults
                                                { requirements | sector = Sector.Generic sector }
                                                defaultTransportOptions
                                            |> Result.map extractComplementEcsImpact
                                in
                                [ it "should include microfibers for apparel"
                                    (cottonComplementEcsFor Sector.Apparel
                                        |> expectOk (expectFloatMostlyEqual 42)
                                    )
                                , it "should exclude microfibers for furniture"
                                    (cottonComplementEcsFor Sector.Furniture
                                        |> expectOk (expectFloatMostlyEqual 0)
                                    )
                                , it "should exclude microfibers for object"
                                    (cottonComplementEcsFor Sector.Object
                                        |> expectOk (expectFloatMostlyEqual 0)
                                    )
                                ]
                            )
                        ]
                    , describe "computeInitialAmount"
                        [ it "should sequentially apply splits"
                            (Amount.fromFloat 100
                                |> LifeCycle.computeInitialAmount [ Unit.qtyVariationRatio 0.8, Unit.qtyVariationRatio 0.5 ]
                                -- 100 / 0.8 / 0.5 = 250
                                |> Expect.equal (Ok <| Amount.fromFloat 250)
                            )
                        , it "should succeed with initial amount when no transforms is applied"
                            (Amount.fromFloat 100
                                |> LifeCycle.computeInitialAmount []
                                |> Expect.equal (Ok <| Amount.fromFloat 100)
                            )
                        , it "should error when a quantity variation ratio is 0"
                            (Amount.fromFloat 100
                                |> LifeCycle.computeInitialAmount [ Unit.qtyVariationRatio 0 ]
                                |> expectResultErrorContains "Un ratio de variation de quantité ne peut pas être de 0"
                            )
                        ]
                    , describe "computeItemResults"
                        (let
                            toComputedResults =
                                decodeJsonThen Item.decode
                                    (LifeCycle.computeItemResults requirements defaultTransportOptions [])

                            combineMapBoth_ fn =
                                -- RE.combineMapBoth with fn applied to the two tuple members
                                RE.combineMapBoth fn fn
                         in
                         [ it "should compute item results from a valid input"
                            ("""{"id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1}"""
                                |> toComputedResults
                                |> Expect.ok
                            )
                         , it "should reject an invalid component id"
                            ("""{"id": "invalid", "quantity": 1}"""
                                |> toComputedResults
                                |> expectResultErrorContains "Not a valid UUID"
                            )
                         , it "should reject an invalid quantity"
                            ("""{"id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": -1}"""
                                |> toComputedResults
                                |> expectResultErrorContains "La quantité doit être un nombre entier positif"
                            )
                         , it "should reject an non-existent component id"
                            ("""{"id": "b28ff7a0-017c-44b1-b84a-3c7dc1f4fe66", "quantity": 1}"""
                                -- Note: b28ff7a0-017c-44b1-b84a-3c7dc1f4fe66 doesn't exist
                                |> toComputedResults
                                |> expectResultErrorContains "Aucun composant avec id=b28ff7a0-017c-44b1-b84a-3c7dc1f4fe66"
                            )
                         , it "should compute expected custom result impacts"
                            (( -- Original amount (0.00022)
                               """{"id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1}"""
                               -- Doubling amount (0.00044)
                             , """{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                                    "quantity": 1,
                                    "custom": {
                                      "elements": [
                                        {
                                          "amount": 0.00044,
                                          "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                        }
                                      ]
                                    }
                                  }"""
                             )
                                |> combineMapBoth_ (toComputedResults >> Result.map GTU.extractEcsImpact)
                                |> (\result ->
                                        case result of
                                            Ok ( a, b ) ->
                                                expectFloatMostlyEqual b (a * 2)

                                            Err err ->
                                                Expect.fail err
                                   )
                            )
                         , itFromResult "should equal extractMass when quantity is 1"
                            ("""{"id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1}"""
                                |> toComputedResults
                            )
                            (\results ->
                                expectFloatMostlyEqual
                                    (Results.extractUnitMass results |> Mass.inKilograms)
                                    (Results.extractMass results |> Mass.inKilograms)
                            )
                         , itFromResult2 "should keep unit mass unchanged when quantity is scaled"
                            ("""{"id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1}"""
                                |> toComputedResults
                            )
                            ("""{"id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 2}"""
                                |> toComputedResults
                            )
                            (\unitResults doubledResults ->
                                expectAllSucceed
                                    [ expectFloatMostlyEqual
                                        (Results.extractUnitMass unitResults |> Mass.inKilograms)
                                        (Results.extractUnitMass doubledResults |> Mass.inKilograms)
                                    , expectFloatMostlyEqual
                                        ((Results.extractMass unitResults |> Mass.inKilograms) * 2)
                                        (Results.extractMass doubledResults |> Mass.inKilograms)
                                    , expectFloatMostlyEqual
                                        ((Results.getTotalImpacts unitResults |> GTU.getEcsImpact) * 2)
                                        (Results.getTotalImpacts doubledResults |> GTU.getEcsImpact)
                                    ]
                            )
                         , itFromResult "should split unit mass evenly across two 1kg elements"
                            ("""{ "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973",
                                  "quantity": 1,
                                  "custom": {
                                    "elements": [
                                      { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" },
                                      { "amount": 1, "material": "59b42284-3e45-5343-8a20-1d7d66137461" }
                                    ]
                                  }
                                }"""
                                |> toComputedResults
                            )
                            (\results ->
                                let
                                    unitMass =
                                        Results.extractUnitMass results

                                    elementShares =
                                        Results.extractItems results
                                            |> List.map
                                                (\elementResults ->
                                                    unitMass
                                                        |> Component.elementMassShare (Results.extractMass elementResults)
                                                )
                                in
                                expectAllSucceed
                                    [ Mass.inKilograms unitMass
                                        |> expectFloatMostlyEqual 2
                                    , elementShares
                                        |> Expect.equal [ Split.half, Split.half ]
                                    ]
                            )
                         , itFromResult2 "should keep element mass shares unchanged when quantity is scaled"
                            -- initial quantity
                            ("""{ "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973",
                                  "quantity": 1,
                                  "custom": {
                                    "elements": [
                                      { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" },
                                      { "amount": 1, "material": "59b42284-3e45-5343-8a20-1d7d66137461" }
                                    ]
                                  }
                                }"""
                                |> toComputedResults
                            )
                            -- doubled quantity
                            ("""{ "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973",
                                  "quantity": 2,
                                  "custom": {
                                    "elements": [
                                      { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" },
                                      { "amount": 1, "material": "59b42284-3e45-5343-8a20-1d7d66137461" }
                                    ]
                                  }
                                }"""
                                |> toComputedResults
                            )
                            (\unitResults doubledResults ->
                                let
                                    extractShares results =
                                        let
                                            unitMass =
                                                Results.extractUnitMass results
                                        in
                                        Results.extractItems results
                                            |> List.map
                                                (\elementResults ->
                                                    unitMass
                                                        |> Component.elementMassShare (Results.extractMass elementResults)
                                                )
                                in
                                expectAllSucceed
                                    [ extractShares doubledResults
                                        |> Expect.equal (extractShares unitResults)
                                    , extractShares doubledResults
                                        |> Expect.equal [ Split.half, Split.half ]
                                    , Results.extractUnitMass doubledResults
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual (Results.extractUnitMass unitResults |> Mass.inKilograms)
                                    ]
                            )
                         ]
                        )
                    , describe "computePackagingImpacts"
                        (let
                            computePackagingEcsImpacts packagings =
                                LifeCycle.empty
                                    |> LifeCycle.computePackagingImpacts requirements
                                        (empty |> (\query -> { query | packagings = packagings }))
                                    |> Result.map (.packaging >> List.map GTU.getEcsImpact)
                         in
                         [ itFromResult "should compute no packaging impacts for a query without packagings"
                            (computePackagingEcsImpacts [])
                            (Expect.equal [])
                         , itFromResult2 "should compute packaging impacts from their amount"
                            (fixtures.chipsBag
                                |> Result.map (.impacts >> ImpactSet.getImpact Definition.Ecs >> Impact.toFloat)
                            )
                            (fixtures.chipsBag
                                |> Result.andThen
                                    (\chipsBagProcess ->
                                        computePackagingEcsImpacts
                                            [ Query.packaging (Amount.fromFloat 2) chipsBagProcess.id ]
                                    )
                                |> Result.map (List.head >> Maybe.withDefault -99)
                            )
                            (\chipsBagEcsImpactFloat packagingImpacts ->
                                -- As we added 2 bags, check that the packaging impacts is strictly twice one bag ecs impact
                                Expect.within (Expect.Absolute 0.0001) (2 * chipsBagEcsImpactFloat) packagingImpacts
                            )
                         , it "should propagate the error for an unknown packaging process"
                            -- unknown process id
                            (Process.idFromString GTU.nonExistentUuid
                                |> Result.andThen
                                    (\missingPackagingId ->
                                        computePackagingEcsImpacts [ Query.packaging (Amount.fromFloat 1) missingPackagingId ]
                                    )
                                |> expectResultErrorContains "Procédé introuvable par id"
                            )
                         ]
                        )
                    , describe "computeAssemblyImpacts"
                        [ suiteFromResult "should keep product mass unchanged when no assembly operations are defined"
                            ("""{ "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }] }"""
                                |> decodeAndComputeQueryThen requirements
                                |> Result.map
                                    (\lifeCycle ->
                                        ( Results.extractMass lifeCycle.production
                                            |> Mass.inKilograms
                                        , Mass.inKilograms lifeCycle.productMass
                                        , lifeCycle.assembly |> Results.extractImpacts |> GTU.getEcsImpact
                                        )
                                    )
                            )
                            (\( productionMass, productMass, assemblyImpact ) ->
                                [ it "should keep product mass unchanged" <|
                                    expectFloatMostlyEqual productionMass productMass
                                , it "should keep assembly impacts unchanged" <|
                                    expectFloatMostlyEqual assemblyImpact 0
                                ]
                            )
                        , itFromResult "should apply category default assembly operations when computing results"
                            (GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg"
                                |> Result.andThen
                                    (\categoryProduct ->
                                        """{ "components": [{ "id": "9178fe2e-6944-41d5-ad1b-7abbe8905c48", "quantity": 1 }] }"""
                                            |> decodeJsonThen (Query.decode db.processes)
                                                (\query ->
                                                    query
                                                        |> Query.updateProduct (Just categoryProduct)
                                                        |> LifeCycle.compute requirements
                                                )
                                    )
                            )
                            (Expect.all
                                [ .assembly >> Results.extractItems >> List.length >> Expect.equal 1
                                , .assembly >> Results.extractImpacts >> GTU.getEcsImpact >> Expect.greaterThan 0
                                ]
                            )
                        , suiteFromResult "should apply 50% waste ratios sequentially"
                            ("""{
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }],
                                  "assembly": {
                                    "operations": [
                                      "b8d0dc25-170d-4c6a-93e5-ee31347316cc",
                                      "b8d0dc25-170d-4c6a-93e5-ee31347316cc"
                                    ]
                                  }
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            (\lifeCycle ->
                                let
                                    -- fake assembly process qty variation ratio
                                    qtyVariationRatioFloat =
                                        0.5

                                    productionMass =
                                        lifeCycle.production
                                            |> Results.extractMass
                                            |> Mass.inKilograms

                                    operationMasses =
                                        lifeCycle.assembly
                                            |> Results.extractItems
                                            |> List.map (Results.extractMass >> Mass.inKilograms)

                                    firstMass =
                                        operationMasses
                                            |> LE.getAt 0
                                            |> Result.fromMaybe "No first operation mass"

                                    secondMass =
                                        operationMasses
                                            |> LE.getAt 1
                                            |> Result.fromMaybe "No second operation mass"
                                in
                                [ itFromResult "should halve mass after the first 50% waste operation"
                                    firstMass
                                    (expectFloatMostlyEqual
                                        (productionMass * qtyVariationRatioFloat)
                                    )
                                , it "should reduce end product mass to a quarter after two 50% waste operations" <|
                                    expectFloatMostlyEqual
                                        (productionMass * qtyVariationRatioFloat * qtyVariationRatioFloat)
                                        (Mass.inKilograms lifeCycle.productMass)
                                , itFromResult "should apply the second 50% waste ratio on the remaining mass"
                                    secondMass
                                    (expectFloatMostlyEqual
                                        (productionMass * qtyVariationRatioFloat * qtyVariationRatioFloat)
                                    )
                                ]
                            )
                        , itFromResult2 "should localize energy mixes to the assembly country when it is set"
                            (computeAssemblyEcsImpact requirements
                                """{
                                     "assembly": {
                                       "country": "FR",
                                       "operations": [
                                         "b8d0dc25-170d-4c6a-93e5-ee31347316cc"
                                       ]
                                     },
                                     "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]
                                   }"""
                            )
                            (computeAssemblyEcsImpact requirements
                                """{
                                     "assembly": {
                                       "operations": [
                                         "b8d0dc25-170d-4c6a-93e5-ee31347316cc"
                                       ]
                                     },
                                     "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]
                                   }"""
                            )
                            (\frAssemblyImpact defaultEnergyMixImpact ->
                                -- The FR electricity mix and the default mix are different processes.
                                frAssemblyImpact
                                    |> expectFloatDifferent defaultEnergyMixImpact
                            )
                        , itFromResult "should decode a legacy assemblyCountry field"
                            ("""{
                                  "assemblyCountry": "FR",
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]
                                }"""
                                |> decodeJsonThen (Query.decode db.processes) Ok
                                |> Result.map .assembly
                            )
                            (.country >> Expect.equal (Just CountryCode.france))
                        , itFromResult2 "should apply assembly losses backwards onto the element amount"
                            fixtures.confection
                            -- Cotton, woven then assembled as confection (20% waste)
                            ("""{
                                  "components": [{
                                    "quantity": 1,
                                    "elements": [{
                                      "amount": 1,
                                      "material": "f0dbe27b-1e74-55d0-88a2-bda812441744",
                                      "transforms": ["235b3488-6157-50ed-b74a-45e5d447dd85"]
                                    }]
                                  }],
                                  "assembly": { "operations": ["dc05647f-1dbd-4bf8-a89d-18c5b47aad2d"] }
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            (\confectionProcess lifeCycle ->
                                let
                                    confectionRatio =
                                        Unit.qtyVariationRatioToFloat confectionProcess.qtyVariationRatio

                                    weavingRatio =
                                        Unit.qtyVariationRatioToFloat weaving.qtyVariationRatio

                                    element =
                                        Results.extractItems lifeCycle.production
                                            |> List.head
                                            |> Maybe.andThen (Results.extractItems >> List.head)
                                in
                                case element of
                                    Just elementResults ->
                                        case elementResults |> Results.extractItems |> List.head of
                                            Just material ->
                                                expectAllSucceed
                                                    [ material
                                                        |> Results.extractAmount
                                                        |> Amount.toFloat
                                                        |> expectFloatMostlyEqual (1 / weavingRatio / confectionRatio)
                                                    , Results.extractMass elementResults
                                                        |> Mass.inKilograms
                                                        |> expectFloatMostlyEqual (1 / confectionRatio)
                                                    , lifeCycle.productMass
                                                        |> Mass.inKilograms
                                                        |> expectFloatMostlyEqual 1
                                                    ]

                                            Nothing ->
                                                Expect.fail "missing material amount"

                                    Nothing ->
                                        Expect.fail "missing element results"
                            )
                        , suiteFromResult2 "should propagate assembly waste down to distribution and EoL stages"
                            -- no assembly operations, hence no assembly waste
                            ("""{
                                  "components": [
                                    { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 4 },
                                    { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 },
                                    { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                  ],
                                  "recyclable": true
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            --  assembly operations featuring waste
                            ("""{
                                  "components": [
                                    { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 4 },
                                    { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 },
                                    { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                  ],
                                  "recyclable": true,
                                  "assembly": {
                                    "operations": [
                                      "b8d0dc25-170d-4c6a-93e5-ee31347316cc",
                                      "b8d0dc25-170d-4c6a-93e5-ee31347316cc"
                                    ]
                                  }
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            (\lifeCycle withAssemblyWaste ->
                                let
                                    -- Two 50% waste operations: post-assembly mass stays, incoming mass x4
                                    incomingMassRatio =
                                        4

                                    baseProductionMass =
                                        Results.extractMass lifeCycle.production
                                            |> Mass.inKilograms

                                    baseDistributionVolume =
                                        Volume.inCubicMeters lifeCycle.distribution.volume

                                    baseEndOfLifeMass =
                                        LifeCycle.getEndOfLifeTotalMass requirements lifeCycle

                                    baseEndOfLifeImpact =
                                        GTU.getEcsImpact lifeCycle.endOfLife

                                    baseToAssemblyImpact =
                                        GTU.getEcsImpact lifeCycle.transports.toAssembly.impacts

                                    baseToDistributionImpact =
                                        GTU.getEcsImpact lifeCycle.transports.toDistribution.impacts
                                in
                                [ it "should keep the post-assembly product mass equal to the case without assembly waste"
                                    (withAssemblyWaste.productMass
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual (Mass.inKilograms lifeCycle.productMass)
                                    )
                                , it "should grow production mass by the inverse combined assembly ratio"
                                    (withAssemblyWaste.production
                                        |> Results.extractMass
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual (baseProductionMass * incomingMassRatio)
                                    )
                                , it "should keep EoL stage material masses equal to the case without assembly waste"
                                    (withAssemblyWaste
                                        |> LifeCycle.getEndOfLifeTotalMass requirements
                                        |> expectFloatMostlyEqual baseEndOfLifeMass
                                    )
                                , it "should keep EoL stage impacts equal to the case without assembly waste"
                                    (withAssemblyWaste.endOfLife
                                        |> GTU.getEcsImpact
                                        |> expectFloatMostlyEqual baseEndOfLifeImpact
                                    )
                                , it "should keep distribution stage volume equal to the case without assembly waste"
                                    (withAssemblyWaste.distribution.volume
                                        |> Volume.inCubicMeters
                                        |> expectFloatMostlyEqual baseDistributionVolume
                                    )
                                , it "should keep transport to distribution impacts equal to the case without assembly waste"
                                    (withAssemblyWaste.transports.toDistribution.impacts
                                        |> GTU.getEcsImpact
                                        |> expectFloatMostlyEqual baseToDistributionImpact
                                    )
                                , it "should grow transport to assembly impacts by the inverse combined assembly ratio"
                                    (expectAllSucceed
                                        [ baseToAssemblyImpact |> Expect.greaterThan 0
                                        , withAssemblyWaste.transports.toAssembly.impacts
                                            |> GTU.getEcsImpact
                                            |> expectFloatMostlyEqual (baseToAssemblyImpact * incomingMassRatio)
                                        ]
                                    )
                                , it "should keep EoL stage masses consistent with product mass"
                                    (withAssemblyWaste
                                        |> LifeCycle.getEndOfLifeTotalMass requirements
                                        |> expectFloatMostlyEqual (Mass.inKilograms withAssemblyWaste.productMass)
                                    )
                                ]
                            )
                        ]
                    , describe "computeTransports"
                        [ suiteFromResult2 "unknown locations"
                            -- setup
                            ("""[{ "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }]"""
                                |> decodeJsonThen (Decode.list Item.decode) (computeItemsWithRequirements requirements)
                            )
                            ("""[ { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }
                                , { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                ]"""
                                |> decodeJsonThen (Decode.list Item.decode) (computeItemsWithRequirements requirements)
                            )
                            -- tests
                            (\singleItem multipleItems ->
                                [ it "should add transports to assembly when a single item is shipped"
                                    (singleItem
                                        |> .transports
                                        |> .toAssembly
                                        |> .impacts
                                        |> ImpactSet.getImpact Definition.Ecs
                                        |> Impact.toFloat
                                        |> Expect.greaterThan 0
                                    )
                                , it "should add transports to assembly when multiple items are shipped"
                                    (multipleItems
                                        |> .transports
                                        |> .toAssembly
                                        |> .impacts
                                        |> ImpactSet.getImpact Definition.Ecs
                                        |> Impact.toFloat
                                        |> Expect.greaterThan 0
                                    )
                                ]
                            )
                        , suiteFromResult "assembly country handling"
                            -- setup
                            ("""{
                                  "assembly": { "country": "FR" },
                                  "components": [
                                    { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 },
                                    { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                  ]
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            -- tests
                            (\productAssembledInFrance ->
                                [ it "should add both assembly and distribution transport impacts when assembly country is specified"
                                    (let
                                        ( assemblyImpact, distributionImpact ) =
                                            ( productAssembledInFrance
                                                |> .transports
                                                |> .toAssembly
                                                |> .impacts
                                                |> GTU.getEcsImpact
                                            , productAssembledInFrance
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> GTU.getEcsImpact
                                            )
                                     in
                                     ( assemblyImpact, distributionImpact )
                                        |> Expect.all
                                            [ Tuple.first >> Expect.greaterThan 0
                                            , Tuple.second >> Expect.greaterThan 0
                                            ]
                                    )
                                ]
                            )
                        , suiteFromResult "single item distribution transport"
                            -- setup
                            ("""{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]}"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            -- tests
                            (\singleItemProduct ->
                                [ it "should add transport to assembly when shipping a single item"
                                    (singleItemProduct
                                        |> .transports
                                        |> .toAssembly
                                        |> .impacts
                                        |> GTU.getEcsImpact
                                        |> Expect.greaterThan 0
                                    )
                                , it "should add transport impacts to distribution when shipping a single item"
                                    (singleItemProduct
                                        |> .transports
                                        |> .toDistribution
                                        |> .impacts
                                        |> GTU.getEcsImpact
                                        |> Expect.greaterThan 0
                                    )
                                ]
                            )
                        , suiteFromResult2 "single item quantity scaling"
                            -- setup
                            ("""{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]}"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            ("""{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 2 }]}"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            doubledQuantitiesExpectations
                        , suiteFromResult2 "single item quantity scaling with assembly country"
                            -- setup
                            ("""{
                                  "assembly": { "country": "FR" },
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            ("""{
                                  "assembly": { "country": "FR" },
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 2 }]
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            doubledQuantitiesExpectations
                        , suiteFromResult2 "multi-element item quantity scaling"
                            -- setup
                            ("""{"components": [{ "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 }]}"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            ("""{"components": [{ "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 2 }]}"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            doubledQuantitiesExpectations
                        , it "should reject an empty component list with an assembly country"
                            ("""{
                                  "assembly": { "country": "FR" },
                                  "components": []
                                }"""
                                |> decodeAndComputeQueryThen requirements
                                |> expectResultErrorContains "Une liste de composants vide ne peut être assemblée"
                            )
                        , suiteFromResult "empty component list without assembly country"
                            ("""{ "components": [] }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            (\emptyProduct ->
                                [ it "should not add transport to assembly"
                                    (emptyProduct
                                        |> .transports
                                        |> .toAssembly
                                        |> .impacts
                                        |> GTU.getEcsImpact
                                        |> Expect.equal 0
                                    )
                                , it "should not add transport to distribution"
                                    (emptyProduct
                                        |> .transports
                                        |> .toDistribution
                                        |> .impacts
                                        |> GTU.getEcsImpact
                                        |> Expect.equal 0
                                    )
                                ]
                            )
                        , suiteFromResult "single item air transport to distribution"
                            -- setup
                            ("""{
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }],
                                  "transportOptions": { "byAir": 100 }
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            -- tests
                            (\singleItemProduct ->
                                [ it "should never add air transport to assembly"
                                    (singleItemProduct
                                        |> .transports
                                        |> .toAssembly
                                        |> .air
                                        |> Length.inKilometers
                                        |> Expect.equal 0
                                    )
                                , it "should add air transport to distribution"
                                    (singleItemProduct
                                        |> .transports
                                        |> .toDistribution
                                        |> .air
                                        |> Length.inKilometers
                                        |> Expect.greaterThan 0
                                    )
                                ]
                            )
                        , suiteFromResult "multiple items air transport to assembly"
                            -- setup
                            ("""{
                                  "components": [
                                    { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 },
                                    { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                  ],
                                  "assembly": { "country": "PT" },
                                  "transportOptions": { "byAir": 100 }
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            -- tests
                            (\multipleItemsProducs ->
                                [ it "should never add air transport to assembly"
                                    (multipleItemsProducs
                                        |> .transports
                                        |> .toAssembly
                                        |> .air
                                        |> Length.inKilometers
                                        |> Expect.equal 0
                                    )
                                , it "should add air transport to distribution"
                                    (multipleItemsProducs
                                        |> .transports
                                        |> .toDistribution
                                        |> .air
                                        |> Length.inKilometers
                                        |> Expect.greaterThan 0
                                    )
                                ]
                            )
                        , suiteFromResult2 "multiple items without assembly country"
                            -- setup
                            ("""{
                                  "components": [
                                    { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 },
                                    { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                  ]
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            ("""{
                                  "components": [
                                    { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 },
                                    { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 2 }
                                  ]
                                }"""
                                |> decodeAndComputeQueryThen requirements
                            )
                            -- tests
                            (\productAssembledInUnknownCountry heavierProductAssembledInUnknownCountry ->
                                [ it "should add both assembly and distribution transports when multiple items have no assembly country"
                                    (let
                                        ( assemblyImpact, distributionImpact ) =
                                            ( productAssembledInUnknownCountry
                                                |> .transports
                                                |> .toAssembly
                                                |> .impacts
                                                |> GTU.getEcsImpact
                                            , productAssembledInUnknownCountry
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> GTU.getEcsImpact
                                            )
                                     in
                                     ( assemblyImpact, distributionImpact )
                                        |> Expect.all
                                            [ Tuple.first >> Expect.greaterThan 0
                                            , Tuple.second >> Expect.greaterThan 0
                                            ]
                                    )
                                , it "should increase distribution transport impacts when total transported mass increases"
                                    (let
                                        productAssembledInUnknownCountryImpacts =
                                            productAssembledInUnknownCountry
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> GTU.getEcsImpact

                                        heavierProductAssembledInUnknownCountryImpacts =
                                            heavierProductAssembledInUnknownCountry
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> GTU.getEcsImpact
                                     in
                                     heavierProductAssembledInUnknownCountryImpacts
                                        |> Expect.greaterThan productAssembledInUnknownCountryImpacts
                                    )
                                , it "should increase assembly transport impacts when total transported mass increases"
                                    (let
                                        productAssembledInUnknownCountryImpacts =
                                            productAssembledInUnknownCountry
                                                |> .transports
                                                |> .toAssembly
                                                |> .impacts
                                                |> GTU.getEcsImpact

                                        heavierProductAssembledInUnknownCountryImpacts =
                                            heavierProductAssembledInUnknownCountry
                                                |> .transports
                                                |> .toAssembly
                                                |> .impacts
                                                |> GTU.getEcsImpact
                                     in
                                     heavierProductAssembledInUnknownCountryImpacts
                                        |> Expect.greaterThan productAssembledInUnknownCountryImpacts
                                    )
                                ]
                            )
                        , itFromResult2 "should include transport stage impacts when applying transforms"
                            -- setup
                            -- test country
                            (requirements.db.countries
                                |> Sector.anyOf [ requirements.sector ]
                                |> List.head
                                |> Result.fromMaybe ("No test country available sectored " ++ Sector.toString requirements.sector)
                            )
                            -- cotton
                            (GTU.findProcessByLabel requirements "Production de fibres de coton")
                            -- tests
                            (\country cotton ->
                                { amount = Amount.fromFloat 1
                                , material = { country = Just country.code, id = cotton.id }
                                , transforms =
                                    [ { id = fading.id
                                      , country = Just country.code
                                      }
                                    ]
                                }
                                    |> LifeCycle.computeElementResults requirements defaultTransportOptions
                                    |> Result.map Results.extractItems
                                    |> Result.map (List.any (Results.extractStage >> (==) (Just Results.TransportStage)))
                                    |> Expect.equal (Ok True)
                            )
                        , let
                            getTransportStageEcs =
                                LifeCycle.stagesImpacts >> .transports >> Maybe.map GTU.getEcsImpact >> Maybe.withDefault 0
                          in
                          describe "transport options"
                            [ itFromResult2 "should handle transport cooling"
                                ("""{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]}"""
                                    |> decodeAndComputeQueryThen requirements
                                    |> Result.map getTransportStageEcs
                                )
                                ("""{
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }],
                                  "transportOptions": { "cooling": true }
                                }"""
                                    |> decodeAndComputeQueryThen requirements
                                    |> Result.map getTransportStageEcs
                                )
                                (\noTransportCooling withTransportCooling ->
                                    -- Cooled transport uses Agribalyse processes, which score above the Ecoinvent defaults.
                                    withTransportCooling
                                        |> Expect.greaterThan noTransportCooling
                                )
                            , itFromResult2 "should handle air transport"
                                ("""{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]}"""
                                    |> decodeAndComputeQueryThen requirements
                                    |> Result.map getTransportStageEcs
                                )
                                ("""{
                                  "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }],
                                  "transportOptions": { "byAir": 100 }
                                }"""
                                    |> decodeAndComputeQueryThen requirements
                                    |> Result.map getTransportStageEcs
                                )
                                (\noAirTransport withAirTransport ->
                                    -- Long-haul air scores above the default sea itinerary.
                                    withAirTransport
                                        |> Expect.greaterThan noAirTransport
                                )
                            , itFromResult "should cool pre-assembly transports for a `transported_cooled` material, even when cooling is disabled"
                                -- note: using wood as an example, which is not tagged as transported_cooled
                                fixtures.wood
                                (\woodProcess ->
                                    let
                                        testSpecificReqs =
                                            requirements
                                                |> GTU.updateRequirementsProcess woodProcess
                                                    -- tag the process as transported_cooled
                                                    (\process -> { process | categories = Category.TransportedCooled :: process.categories })
                                    in
                                    """{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]}"""
                                        |> decodeJsonThen (Query.decode db.processes) (LifeCycle.compute testSpecificReqs)
                                        |> Result.map (.transports >> .toAssembly >> .roadCooled >> Length.inKilometers)
                                        |> Result.withDefault 0
                                        |> Expect.greaterThan 0
                                )
                            , itFromResult "should not cool pre-assembly transport through the cooling option for a non-tagged material"
                                ("""{
                                      "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }],
                                      "transportOptions": { "cooling": true }
                                    }"""
                                    |> decodeAndComputeQueryThen requirements
                                )
                                (\product ->
                                    product.transports.toAssembly.roadCooled
                                        |> Length.inKilometers
                                        |> Expect.equal 0
                                )
                            , itFromResult "should cool assembly to distribution transpoerts when the cooling option is enabled"
                                ("""{
                                      "components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }],
                                      "transportOptions": { "cooling": true }
                                    }"""
                                    |> decodeAndComputeQueryThen requirements
                                )
                                (\product ->
                                    product.transports.toDistribution.roadCooled
                                        |> Length.inKilometers
                                        |> Expect.greaterThan 0
                                )
                            ]
                        ]
                    , suiteFromResult2 "computeTransportDistance"
                        (db.countries |> Country.findByCode (CountryCode.fromString "PT"))
                        (db.countries |> Country.findByCode CountryCode.france)
                        (\france portugal ->
                            [ it "should compute distance between two countries"
                                (LifeCycle.computeTransportDistance requirements Split.zero (Just portugal) (Just france)
                                    |> Result.map (Maybe.withDefault Transport.noTransport)
                                    |> Result.map
                                        (\{ air, road, sea } ->
                                            ( Length.inKilometers air > 0
                                            , Length.inKilometers road > 0
                                            , Length.inKilometers sea > 0
                                            )
                                        )
                                    |> Expect.equal (Ok ( False, True, False ))
                                )
                            , it "should compute distance between two countries accounting transport to hubs"
                                (LifeCycle.computeTransportDistance requirements
                                    Split.zero
                                    -- Note: exagerating distances to hub, to make this test resilient to future data updates
                                    (Just { portugal | distanceToHub = Length.kilometers 20000 })
                                    (Just { france | distanceToHub = Length.kilometers 10000 })
                                    |> Result.map (Maybe.withDefault Transport.noTransport)
                                    |> Result.map (.road >> Length.inKilometers)
                                    |> Result.withDefault 0
                                    |> Expect.greaterThan 30000
                                )
                            , it "should handle both countries unknown"
                                (LifeCycle.computeTransportDistance requirements Split.zero Nothing Nothing
                                    |> Expect.equal (Ok Nothing)
                                )
                            , let
                                getRoad from to =
                                    LifeCycle.computeTransportDistance requirements Split.zero from to
                                        |> Result.map (Maybe.map (.road >> Length.inKilometers) >> Maybe.withDefault -99)
                                        |> Result.withDefault -99
                              in
                              describe "single unknown country"
                                [ it "should handle unknown country of departure"
                                    (getRoad Nothing (Just france)
                                        |> Expect.within (Expect.Absolute 1)
                                            ([ france.distanceToHub, requirements.config.transports.defaultDistance.road ]
                                                |> Quantity.sum
                                                |> Length.inKilometers
                                            )
                                    )
                                , it "should handle unknown country of destination"
                                    (getRoad (Just portugal) Nothing
                                        |> Expect.within (Expect.Absolute 1)
                                            ([ portugal.distanceToHub, requirements.config.transports.defaultDistance.road ]
                                                |> Quantity.sum
                                                |> Length.inKilometers
                                            )
                                    )
                                ]
                            ]
                        )
                    , suiteFromResult2 "computeTransportedMassImpacts"
                        (db.countries |> Country.findByCode (CountryCode.fromString "PT"))
                        (db.countries |> Country.findByCode CountryCode.france)
                        (\portugal france ->
                            [ it "should compute transported mass impacts"
                                (Mass.kilogram
                                    |> LifeCycle.computeTransportedMassImpacts requirements
                                        defaultTransportOptions
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.impacts >> GTU.getEcsImpact)
                                    |> Result.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should never include air transport with default transport options"
                                (Mass.kilogram
                                    |> LifeCycle.computeTransportedMassImpacts requirements
                                        defaultTransportOptions
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.air >> Length.inKilometers)
                                    |> Result.withDefault 1
                                    |> Expect.equal 0
                                )
                            , it "should include air transport when the option is set"
                                (Mass.kilogram
                                    |> LifeCycle.computeTransportedMassImpacts requirements
                                        { defaultTransportOptions | byAir = Split.full }
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.air >> Length.inKilometers)
                                    |> Result.withDefault -99
                                    |> Expect.greaterThan 0
                                )
                            , it "should include cooled transport when the option is set"
                                (Mass.kilogram
                                    |> LifeCycle.computeTransportedMassImpacts requirements
                                        { defaultTransportOptions | cooling = Just True }
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.roadCooled >> Length.inKilometers)
                                    |> Result.withDefault -99
                                    |> Expect.greaterThan 0
                                )
                            ]
                        )
                    , describe "computeVolumeFromMass"
                        [ it "should compute a volume from a mass"
                            -- Remember, this is a temporary situation until we obtain volume per unit data in processes db
                            (LifeCycle.computeVolumeFromMass (Mass.kilograms 1000)
                                |> Expect.equal (Volume.cubicMeters 1)
                            )
                        ]
                    , suiteFromResult "getEndOfLifeDetailedImpacts"
                        -- setup
                        (chair
                            |> Result.andThen (computeItemsWithRequirements requirements)
                            |> Result.map
                                (\lifeCycle ->
                                    lifeCycle
                                        |> LifeCycle.getEndOfLifeDetailedImpacts requirements True
                                )
                        )
                        -- tests
                        (\chairMaterialGroups ->
                            [ it "should group materials"
                                (chairMaterialGroups
                                    |> AnyDict.keys
                                    |> Expect.equal [ Category.RigidPlastics, Category.Wood ]
                                )
                            , it "should group materials collected masses"
                                (chairMaterialGroups
                                    |> AnyDict.values
                                    |> List.map (.collected >> Tuple.first >> Mass.inKilograms)
                                    |> List.all (\x -> x > 0)
                                    |> Expect.equal True
                                )
                            , it "should group materials non-collected masses"
                                (chairMaterialGroups
                                    |> AnyDict.values
                                    |> List.map (.nonCollected >> Tuple.first >> Mass.inKilograms)
                                    |> List.all (\x -> x > 0)
                                    |> Expect.equal True
                                )
                            , it "should group materials collected impacts"
                                (chairMaterialGroups
                                    |> AnyDict.values
                                    |> List.map
                                        (.collected
                                            >> Tuple.second
                                            >> .incinerating
                                            >> .impacts
                                            >> ImpactSet.getImpact Definition.Ecs
                                            >> Impact.toFloat
                                        )
                                    |> List.all (\x -> x > 0)
                                    |> Expect.equal True
                                )
                            , it "should group materials non-collected impacts"
                                (chairMaterialGroups
                                    |> AnyDict.values
                                    |> List.map
                                        (.nonCollected
                                            >> Tuple.second
                                            >> .incinerating
                                            >> .impacts
                                            >> ImpactSet.getImpact Definition.Ecs
                                            >> Impact.toFloat
                                        )
                                    |> List.all (\x -> x > 0)
                                    |> Expect.equal True
                                )
                            ]
                        )
                    , suiteFromResult "stagesImpacts"
                        ("""{
                              "components": [
                                { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1}
                              ],
                              "consumptions": [
                                { "amount": 1, "processId": "931c9bb0-619a-5f75-b41b-ab8061e2ad92" }
                              ],
                              "packagings": [
                                { "amount": 1, "processId": "4a80c078-9f86-4a7d-b402-73db3381e33b" }
                              ],
                              "recyclable": true
                            }"""
                            |> decodeAndComputeQueryThen requirements
                            |> Result.map (\results -> ( results, LifeCycle.stagesImpacts results ))
                        )
                        (\( lifeCycle, stagesImpacts ) ->
                            [ it "should compute material stage impacts"
                                (stagesImpacts.materials
                                    |> Maybe.map GTU.getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute transformation stage impacts"
                                (stagesImpacts.transform
                                    |> Maybe.map GTU.getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute packaging impacts"
                                (stagesImpacts.endOfLife
                                    |> Maybe.map GTU.getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute end of life stage impacts"
                                (stagesImpacts.endOfLife
                                    |> Maybe.map GTU.getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute use stage consumption impacts"
                                (stagesImpacts.usage
                                    |> Maybe.map GTU.getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should have total stages impacts equal total impacts"
                                ([ stagesImpacts.materials, stagesImpacts.transform, stagesImpacts.transports ]
                                    |> List.filterMap identity
                                    |> ImpactSet.sumImpacts
                                    |> GTU.getEcsImpact
                                    |> expectFloatMostlyEqual
                                        ([ Results.extractImpacts lifeCycle.production
                                         , lifeCycle.transports.toAssembly.impacts
                                         , lifeCycle.transports.toDistribution.impacts
                                         ]
                                            |> ImpactSet.sumImpacts
                                            |> GTU.getEcsImpact
                                        )
                                )
                            ]
                        )
                    , suiteFromResult "nonRecyclableImpacts"
                        ("""{
                              "components": [
                                { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 }
                              ],
                              "recyclable": false
                            }"""
                            |> decodeAndComputeQueryThen requirements
                            |> Result.map LifeCycle.stagesImpacts
                        )
                        (\stagesImpacts ->
                            [ it "should also compute end of life stage impacts when not recyclable"
                                (stagesImpacts.endOfLife
                                    |> Maybe.map GTU.getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            ]
                        )
                    , suiteFromResult2 "useProcessAmount"
                        (chair |> Result.andThen (computeItemsWithRequirements requirements))
                        fixtures.lowVoltageElec
                        (\lifeCycle lowVoltageElecProcess ->
                            let
                                productMassInKg =
                                    Mass.inKilograms lifeCycle.productMass

                                massDependentProcess =
                                    { lowVoltageElecProcess
                                        | categories = Category.ProductMassDependent :: lowVoltageElecProcess.categories
                                        , unit = Process.Kilogram
                                    }
                            in
                            [ it "should ignore provided amount and use product mass when using a mass-dependent process"
                                (LifeCycle.useProcessAmount lifeCycle massDependentProcess (Amount.fromFloat 999)
                                    |> Amount.toFloat
                                    |> expectFloatMostlyEqual productMassInKg
                                )
                            , it "should return the given amount for a regular, non-mass-dependent process"
                                (LifeCycle.useProcessAmount lifeCycle lowVoltageElecProcess (Amount.fromFloat 3)
                                    |> Amount.toFloat
                                    |> expectFloatMostlyEqual 3
                                )
                            ]
                        )
                    ]
                )
            ]


doubledQuantitiesExpectations : LifeCycle -> LifeCycle -> List Test
doubledQuantitiesExpectations base doubled =
    let
        expectDoubledImpacts a b =
            GTU.getEcsImpact b
                |> expectFloatMostlyEqual (GTU.getEcsImpact a * 2)

        expectDistancesUntouched expected =
            Expect.all
                [ .air >> Expect.equal expected.air
                , .road >> Expect.equal expected.road
                , .roadCooled >> Expect.equal expected.roadCooled
                , .sea >> Expect.equal expected.sea
                , .seaCooled >> Expect.equal expected.seaCooled
                ]
    in
    [ it "should double transport to assembly impacts when quantity doubles"
        (doubled.transports.toAssembly.impacts
            |> expectDoubledImpacts base.transports.toAssembly.impacts
        )
    , it "should keep distances to assembly unchanged when quantity doubles"
        (doubled.transports.toAssembly
            |> expectDistancesUntouched base.transports.toAssembly
        )
    , it "should double transport to distribution impacts when quantity doubles"
        (doubled.transports.toDistribution.impacts
            |> expectDoubledImpacts base.transports.toDistribution.impacts
        )
    , it "should keep distances to distribution unchanged when quantity doubles"
        (doubled.transports.toDistribution
            |> expectDistancesUntouched base.transports.toDistribution
        )
    ]


computeAssemblyEcsImpact : Requirements db -> String -> Result String Float
computeAssemblyEcsImpact requirements =
    decodeJsonThen (Query.decode requirements.db.processes) (LifeCycle.compute requirements)
        >> Result.map (.assembly >> Results.extractImpacts >> GTU.getEcsImpact)


computeItemsWithRequirements : Requirements db -> List Item -> Result String LifeCycle
computeItemsWithRequirements requirements items =
    empty
        |> Query.setItems items
        |> LifeCycle.compute requirements


extractComplementEcsImpact : Results -> Float
extractComplementEcsImpact =
    Results.extractComplementsImpacts
        >> Complement.mergeComplementsResultsImpacts
        >> GTU.getEcsImpact


decodeAndComputeQueryThen : Requirements db -> String -> Result String LifeCycle
decodeAndComputeQueryThen ({ db } as requirements) =
    decodeJsonThen
        (Query.decode db.processes)
        (LifeCycle.compute requirements)


resetProcessElecAndHeat : Process -> Process
resetProcessElecAndHeat process =
    { process
        | elec = Quantity.zero
        , heat = Quantity.zero
    }


setProcessEcsImpact : Impact -> Process -> Process
setProcessEcsImpact ecs process =
    { process
        | impacts =
            process.impacts
                |> ImpactSet.insertWithoutAggregateComputation Definition.Ecs ecs
    }


setProcessQtyVariationRatio : Unit.QuantityVariationRatio -> Process -> Process
setProcessQtyVariationRatio qtyVariationRatio process =
    { process | qtyVariationRatio = qtyVariationRatio }


findComponentByName { db } name =
    db.components
        |> List.filter (.name >> (==) name)
        |> List.head
        |> Result.fromMaybe ("Composant introuvable name=" ++ name)
