module Data.ComponentTest exposing (..)

import Data.Common.EncodeUtils as EU
import Data.Complement as Complement
import Data.Component as Component
    exposing
        ( Component
        , Item
        , LifeCycle
        , Requirements
        , defaultTransportOptions
        , emptyAssembly
        , emptyQuery
        )
import Data.Component.Amount as Amount
import Data.Component.ProductCategory as Product exposing (ProductCategory)
import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category
import Data.Sector as Sector
import Data.Split as Split
import Data.Transport as Transport
import Data.Unit as Unit
import Dict.Any as AnyDict
import Expect
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode
import Length
import List.Extra as LE
import Mass
import Quantity
import Result.Extra as RE
import Test exposing (..)
import TestUtils
    exposing
        ( expectAllSucceed
        , expectFloatDifferent
        , expectFloatMostlyEqual
        , expectOk
        , expectResultErrorContains
        , expectStringContains
        , it
        , itFromResult
        , itFromResult2
        , suiteFromResult
        , suiteFromResult2
        , suiteFromResult3
        , suiteFromResult4
        , suiteWithDb
        )
import Volume


suite : Test
suite =
    suiteWithDb "Data.Component" <|
        \db ->
            let
                -- these will be adapted and used as test transform processes
                ( fading, weaving ) =
                    ( db.textile.wellKnown.fading
                    , db.textile.wellKnown.weaving
                    )

                fixtures =
                    { chairBack = findComponentById db "ad9d7f23-076b-49c5-93a4-ee1cd7b53973"
                    , chipsBag = findProcessById db "4a80c078-9f86-4a7d-b402-73db3381e33b"
                    , confection = findProcessById db "dc05647f-1dbd-4bf8-a89d-18c5b47aad2d"
                    , dryDistribution = findProcessById db "29118025-efa0-47bb-94e2-f5ccba31a903"
                    , injectionMoulding = findProcessById db "111539de-deea-588a-9581-6f6ceaa2dfa9"
                    , lowVoltageElec = findProcessById db "931c9bb0-619a-5f75-b41b-ab8061e2ad92"
                    , sawing = findProcessById db "c172d131-b5d1-5d9b-822b-5762afb91c66"
                    , sofaFabric = findComponentById db "8ca2ca05-8aec-4121-acaa-7cdcc03150a9"
                    , steel = findProcessById db "6527710e-2434-5347-9bef-2205e0aa4f66"
                    , wood = findProcessById db "17431e06-2973-516e-b043-be9ad405e4fb"
                    }
            in
            [ suiteFromResult "setupRequirements"
                (createTestRequirements db)
                (\requirements ->
                    [ describe "applyDefaultOrigins"
                        [ suiteFromResult "process default origin handling"
                            (findComponentByName requirements "Purée de tomate FR")
                            (\mashedTomato ->
                                let
                                    withoutMaterialCountry =
                                        { mashedTomato
                                            | elements =
                                                mashedTomato.elements
                                                    |> List.map
                                                        (\element ->
                                                            { element
                                                                | material =
                                                                    { country = Nothing
                                                                    , id = element.material.id
                                                                    }
                                                            }
                                                        )
                                        }
                                in
                                [ it "should pick the material process default origin"
                                    (mashedTomato.elements
                                        |> List.head
                                        |> Maybe.map (.material >> .country)
                                        |> Expect.equal (Just (Just CountryCode.france))
                                    )
                                , it "should leave a transform without a default origin unset"
                                    (mashedTomato.elements
                                        |> List.head
                                        |> Maybe.andThen (.transforms >> List.head)
                                        |> Maybe.map .country
                                        |> Expect.equal (Just Nothing)
                                    )
                                , itFromResult "should expose that origin once the component is expanded"
                                    (Component.expandElements requirements.db mashedTomato.elements)
                                    (List.head
                                        >> Maybe.andThen (.material >> .country)
                                        >> Maybe.map (\country -> ( country.code, country.name ))
                                        >> Expect.equal (Just ( CountryCode.france, "France" ))
                                    )
                                , itFromResult2 "should include that origin in the component score"
                                    (mashedTomato
                                        |> Component.computeImpacts requirements Component.defaultTransportOptions
                                        |> Result.map extractEcsImpact
                                    )
                                    (withoutMaterialCountry
                                        |> Component.computeImpacts requirements Component.defaultTransportOptions
                                        |> Result.map extractEcsImpact
                                    )
                                    (\withDefaultOrigin withoutOrigin ->
                                        withoutOrigin
                                            |> Expect.greaterThan withDefaultOrigin
                                    )
                                ]
                            )
                        , suiteFromResult "explicit countries and missing defaults"
                            (Ok
                                (\tomato cooking ->
                                    """
                                    {
                                      "elements": [
                                        { "amount": 1, "material": "{{tomatoId}}", "transforms": ["{{cookingId}}"] },
                                        {
                                          "amount": 1,
                                          "material": { "country": "CN", "id": "{{tomatoId}}" },
                                          "transforms": [{ "country": "DE", "id": "{{cookingId}}" }]
                                        },
                                        { "amount": 1, "material": "{{cookingId}}", "transforms": ["{{unknownId}}"] }
                                      ],
                                      "name": "fixture",
                                      "scopes": ["food2"]
                                    }
                                    """
                                        |> String.replace "{{tomatoId}}" (Process.idToString tomato.id)
                                        |> String.replace "{{cookingId}}" (Process.idToString cooking.id)
                                        |> String.replace "{{unknownId}}" nonExistentUuid
                                )
                                |> RE.andMap (findProcessByLabel requirements "Tomate FR")
                                |> RE.andMap (findProcessByLabel requirements "Cuisson des fruits et légumes frais")
                                |> Result.andThen (decodeJson Component.decode)
                            )
                            (\fixture ->
                                let
                                    countryAt elementIndex selector =
                                        fixture
                                            |> Component.applyDefaultOrigins requirements.db.processes
                                            |> .elements
                                            |> LE.getAt elementIndex
                                            |> Maybe.andThen selector
                                in
                                [ it "should copy a default origin onto an unset material"
                                    (countryAt 0 (.material >> .country)
                                        |> Expect.equal (Just CountryCode.france)
                                    )
                                , it "should keep an explicit material country"
                                    (countryAt 1 (.material >> .country)
                                        |> Expect.equal (Just (CountryCode.fromString "CN"))
                                    )
                                , it "should keep an explicit transform country"
                                    (countryAt 1 (.transforms >> List.head >> Maybe.andThen .country)
                                        |> Expect.equal (Just (CountryCode.fromString "DE"))
                                    )
                                , it "should leave a process with no default origin unset"
                                    (countryAt 0 (.transforms >> List.head >> Maybe.map .country)
                                        |> Expect.equal (Just Nothing)
                                    )
                                , it "should leave an unknown process id unset"
                                    (countryAt 2 (.transforms >> List.head >> Maybe.map .country)
                                        |> Expect.equal (Just Nothing)
                                    )
                                ]
                            )
                        ]
                    , suiteFromResult3 "addElement"
                        -- setup
                        fixtures.chairBack
                        fixtures.steel
                        fixtures.injectionMoulding
                        -- tests
                        (\testComponent validMaterial invalidMaterial ->
                            [ itFromResult "should add a new element using a valid material"
                                (chair
                                    |> Result.andThen (Component.addElement ( testComponent, 1 ) validMaterial)
                                    |> Result.map
                                        (\items ->
                                            items
                                                -- get second component item
                                                |> LE.getAt 1
                                                -- access its custom property
                                                |> Maybe.andThen .custom
                                                -- access the second element
                                                |> Maybe.andThen (.elements >> LE.getAt 1)
                                                -- and its material process id
                                                |> Maybe.map (.material >> .id)
                                        )
                                )
                                -- it should be equal to the one we swapped in
                                (Expect.equal (Just validMaterial.id))
                            , itFromResult "should not overwrite the item name when adding an element"
                                (chair
                                    |> Result.andThen (Component.addElement ( testComponent, 1 ) validMaterial)
                                    |> Result.map (LE.getAt 1 >> Maybe.andThen .custom >> Maybe.andThen .name)
                                )
                                (Expect.equal Nothing)
                            , itFromResult "should preserve an existing custom name when adding an element"
                                ([ Component.createItem Nothing ]
                                    |> Component.addElement ( Component.emptyComponent, 0 ) validMaterial
                                    |> Result.map (Component.updateItemCustomName ( Component.emptyComponent, 0 ) "custom label")
                                    |> Result.andThen (Component.addElement ( Component.emptyComponent, 0 ) validMaterial)
                                    |> Result.map (LE.getAt 0 >> Maybe.andThen .custom >> Maybe.andThen .name)
                                )
                                (Expect.equal (Just "custom label"))
                            , itFromResult "should use raw material name when adding the first element to an item"
                                ([ Component.createItem Nothing ]
                                    |> Component.addElement ( Component.emptyComponent, 0 ) validMaterial
                                    |> Result.map (LE.getAt 0 >> Maybe.andThen .custom >> Maybe.andThen .name)
                                )
                                (Expect.equal validMaterial.displayName)
                            , it "should reject an invalid element material"
                                (chair
                                    |> Result.andThen (Component.addElement ( testComponent, 1 ) invalidMaterial)
                                    |> expectResultErrorContains "L'ajout d'un élément ne peut se faire qu'à partir d'un procédé matière"
                                )
                            ]
                        )
                    , suiteFromResult3 "addElementTransform"
                        -- setup
                        fixtures.chairBack
                        fixtures.injectionMoulding
                        fixtures.wood
                        -- tests
                        (\testComponent validTransformProcess invalidTransformProcess ->
                            [ itFromResult "should add a valid transformation process to a component element"
                                (chair
                                    |> Result.andThen (Component.addElementTransform ( ( testComponent, 1 ), 0 ) Nothing validTransformProcess)
                                    |> Result.map
                                        (\items ->
                                            items
                                                -- get second component item
                                                |> LE.getAt 1
                                                -- access its custom property
                                                |> Maybe.andThen .custom
                                                -- access the first element
                                                |> Maybe.andThen (.elements >> LE.getAt 0)
                                                -- and its material process id
                                                |> Maybe.map .transforms
                                        )
                                )
                                (Expect.equal (Just [ Component.nonLocalizedProcess validTransformProcess.id ]))
                            , it "should reject an invalid transformation process"
                                (chair
                                    |> Result.andThen (Component.addElementTransform ( ( testComponent, 1 ), 0 ) Nothing invalidTransformProcess)
                                    |> expectResultErrorContains "Seuls les procédés de catégorie `transformation` sont mobilisables comme procédés de transformation"
                                )
                            ]
                        )
                    , suiteFromResult3 "addOrSetProcess transform default country"
                        fixtures.chairBack
                        fixtures.injectionMoulding
                        fixtures.sawing
                        (\testComponent firstTransform secondTransform ->
                            let
                                targetItem =
                                    ( testComponent, 0 )

                                itemsWithMaterialCountry =
                                    decodeJson (Decode.list Component.decodeItem) <|
                                        """ [ { "quantity": 1, "custom": { "name": "Test", "elements": [
                                            { "amount": 1, "material": { "id": "6527710e-2434-5347-9bef-2205e0aa4f66", "country": "FR" }, "transforms": [] }
                                        ] } } ] """

                                itemsWithExistingTransform =
                                    decodeJson (Decode.list Component.decodeItem) <|
                                        """ [ { "quantity": 1, "custom": { "name": "Test", "elements": [
                                            { "amount": 1, "material": { "id": "6527710e-2434-5347-9bef-2205e0aa4f66", "country": "FR" }, "transforms": [
                                                { "id": "111539de-deea-588a-9581-6f6ceaa2dfa9", "country": "DE" }
                                            ] }
                                        ] } } ] """
                            in
                            [ itFromResult "should default a new transform country to the element material country"
                                (itemsWithMaterialCountry
                                    |> Result.andThen (Component.addOrSetProcess requirements.db Category.Transform targetItem (Just 0) firstTransform)
                                    |> Result.map (elementTransformCountryAt 0 0 0)
                                )
                                (Expect.equal (Just CountryCode.france))
                            , itFromResult "should default a new transform country to the last transform country"
                                (itemsWithExistingTransform
                                    |> Result.andThen (Component.addOrSetProcess requirements.db Category.Transform targetItem (Just 0) secondTransform)
                                    |> Result.map (elementTransformCountryAt 0 0 1)
                                )
                                (Expect.equal (Just (CountryCode.fromString "DE")))
                            ]
                        )
                    , suiteFromResult "addItem"
                        fixtures.chairBack
                        (\testComponent ->
                            [ it "should allow adding the same component twice"
                                ([]
                                    |> Component.addItem testComponent.id
                                    |> Component.addItem testComponent.id
                                    |> List.length
                                    |> Expect.equal 2
                                )
                            ]
                        )
                    , describe "applyTransforms"
                        [ let
                            getTestMass transforms =
                                Component.Results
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
                                    |> Component.applyTransforms requirements
                                        defaultTransportOptions
                                        Nothing
                                        Process.Kilogram
                                        (List.map Component.nonLocalizedExpandedProcess transforms)
                                    |> Result.withDefault Component.emptyResults
                                    |> Component.extractMass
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
                                Component.Results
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
                                    |> Component.applyTransforms requirements
                                        defaultTransportOptions
                                        Nothing
                                        Process.Kilogram
                                        (List.map Component.nonLocalizedExpandedProcess transforms)
                                    |> Result.withDefault Component.emptyResults
                                    |> extractEcsImpact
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
                                            Component.Results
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
                                                |> Component.applyTransforms requirements
                                                    defaultTransportOptions
                                                    Nothing
                                                    Process.Kilogram
                                                    steps
                                                |> Result.withDefault Component.emptyResults
                                                |> extractEcsImpact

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
                                    (Component.Results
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
                                        |> Component.applyTransforms requirements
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
                                Component.Results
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
                                    |> Component.applyTransforms requirements
                                        defaultTransportOptions
                                        Nothing
                                        Process.Kilogram
                                        (List.map Component.nonLocalizedExpandedProcess transforms)
                                    |> Result.withDefault Component.emptyResults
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
                                        |> extractEcsImpact
                                        |> Expect.within (Expect.Absolute 1) 248
                                    )

                                -- (1kg * 0.5) * 0.5 == 0.25
                                , it "should handle impacts+qtyVariationRatio when applying transforms: mass"
                                    (noElecAndNoHeat
                                        |> Component.extractMass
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
                                        |> extractEcsImpact
                                        |> Expect.within (Expect.Absolute 1) 863
                                    )
                                , it "should handle impacts+qtyVariationRatio when applying transforms: mass"
                                    (withElecAndHeat
                                        |> Component.extractMass
                                        |> Mass.inKilograms
                                        |> Expect.within (Expect.Absolute 0.01) 0.25
                                    )
                                ]
                            ]
                        , describe "transports" <|
                            let
                                extractTransportStagesCount kind results =
                                    results
                                        |> Component.extractItems
                                        |> List.filter (Component.extractStage >> (==) (Just kind))
                                        |> List.length

                                extractStages results =
                                    results
                                        |> Component.extractItems
                                        |> List.filterMap Component.extractStage

                                getResults cooling localizedTransforms =
                                    Component.Results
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
                                        |> Component.applyTransforms requirements
                                            cooling
                                            Nothing
                                            Process.Kilogram
                                            localizedTransforms
                                        |> Result.withDefault Component.emptyResults
                            in
                            [ it "should add one transport stage per transform step"
                                (getResults defaultTransportOptions
                                    [ Component.nonLocalizedExpandedProcess fading
                                    , Component.nonLocalizedExpandedProcess fading
                                    ]
                                    |> extractTransportStagesCount Component.TransportStage
                                    |> Expect.equal 2
                                )
                            , it "should add no transport stage when no transform is applied"
                                (getResults defaultTransportOptions []
                                    |> extractTransportStagesCount Component.TransportStage
                                    |> Expect.equal 0
                                )
                            , it "should insert transport before each transform stage"
                                (getResults defaultTransportOptions
                                    [ Component.nonLocalizedExpandedProcess fading
                                    , Component.nonLocalizedExpandedProcess fading
                                    ]
                                    |> extractStages
                                    |> Expect.equal
                                        [ Component.TransportStage
                                        , Component.TransformStage
                                        , Component.TransportStage
                                        , Component.TransformStage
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
                                                |> extractEcsImpact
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
                            (Process.idFromString nonExistentUuid)
                            (\confection missingId ->
                                let
                                    preAssemblyMass =
                                        Mass.kilograms 1.25

                                    queryWith operations =
                                        { emptyQuery
                                            | assembly = { emptyAssembly | operations = Just operations }
                                        }
                                in
                                expectAllSucceed
                                    [ preAssemblyMass
                                        |> Component.assembledMass requirements (queryWith [ confection.id ])
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual
                                            (1.25 * Unit.qtyVariationRatioToFloat confection.qtyVariationRatio)
                                    , preAssemblyMass
                                        |> Component.assembledMass requirements (queryWith [ missingId ])
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual 1.25
                                    , preAssemblyMass
                                        |> Component.assembledMass requirements emptyQuery
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual 1.25
                                    ]
                            )
                        ]
                    , describe "compute"
                        [ it "should compute results from decoded component items"
                            (chair
                                |> Result.andThen (computeItemsWithRequirements requirements)
                                |> Result.map (.production >> extractEcsImpact)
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
                                |> decodeJsonThen (Decode.list Component.decodeItem) (computeItemsWithRequirements requirements)
                                |> Result.map (.production >> extractEcsImpact)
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
                                            (emptyQuery
                                                |> Component.setQueryItems chairItems
                                                |> Component.updateDistribution (Just testDistributionProcess.id)
                                                |> Component.compute testRequirements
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
                                    (Process.idFromString nonExistentUuid
                                        |> Result.map
                                            (\missingDistributionId ->
                                                emptyQuery
                                                    |> Component.setQueryItems chairItems
                                                    |> Component.updateDistribution (Just missingDistributionId)
                                                    |> Component.compute requirements
                                            )
                                        |> Result.withDefault (Err "Invalid process id fixture")
                                        |> expectResultErrorContains "Procédé introuvable par id"
                                    )
                                ]
                            )
                        , suiteFromResult3 "should apply dead stock after assembly losses"
                            -- fixtures
                            ("T-shirt/Polo" |> findProductCategoryByLabel requirements)
                            ("Pied 70 cm (plein bois)" |> findComponentByName requirements)
                            ("Fake assembly process with 50% waste" |> findProcessByLabel requirements)
                            -- tests
                            (\deadstockCategory component halfWaste ->
                                [ suiteFromResult "should compute the lifecycle"
                                    (Component.compute requirements
                                        { emptyQuery
                                            | assembly = { emptyAssembly | operations = Just [ halfWaste.id, halfWaste.id ] }
                                            , items = [ Component.createItem component.id ]
                                            , product = Just deadstockCategory.id
                                        }
                                    )
                                    (\{ assembly, productMass, production } ->
                                        let
                                            assemblyMass =
                                                assembly |> Component.extractMass |> Mass.inKilograms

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
                                                |> Component.extractMass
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
                            (findProcessByLabel requirements "Production de fibres de coton"
                                |> Result.andThen
                                    (\cotton ->
                                        Component.computeElementResults requirements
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
                                        |> extractEcsImpact
                                        |> Expect.within (Expect.Absolute 1) 2391
                                    )
                                , it "should compute element mass"
                                    (elementResults
                                        |> Component.extractMass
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
                                            |> Component.computeElementResults requirements defaultTransportOptions
                                in
                                [ it "should compute impacts according on material unit"
                                    (results
                                        |> Result.map extractEcsImpact
                                        |> Result.withDefault 0
                                        |> Expect.within (Expect.Absolute 1) 125656.36
                                    )
                                , it "should compute mass according on material unit"
                                    (results
                                        |> Result.map (Component.extractMass >> Mass.inKilograms)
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
                                            |> Component.computeElementResults
                                                (updateRequirementsProcess woodProcess (\p -> { p | massPerUnit = Nothing }) requirements)
                                                defaultTransportOptions
                                    )
                            )
                            (\results ->
                                [ it "should compute mass as 0 when a non-kg process features an unknown massPerUnit"
                                    (results
                                        |> Component.extractMass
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
                                            |> Component.computeElementResults requirements defaultTransportOptions
                                in
                                [ it "should compute complements impacts according on material unit"
                                    (results
                                        |> Result.map extractComplementEcsImpact
                                        |> Result.withDefault 0
                                        |> expectFloatMostlyEqual 1.4146
                                    )
                                ]
                            )
                        ]
                    , describe "computeInitialAmount"
                        [ it "should sequentially apply splits"
                            (Amount.fromFloat 100
                                |> Component.computeInitialAmount [ Unit.qtyVariationRatio 0.8, Unit.qtyVariationRatio 0.5 ]
                                -- 100 / 0.8 / 0.5 = 250
                                |> Expect.equal (Ok <| Amount.fromFloat 250)
                            )
                        , it "should succeed with initial amount when no transforms is applied"
                            (Amount.fromFloat 100
                                |> Component.computeInitialAmount []
                                |> Expect.equal (Ok <| Amount.fromFloat 100)
                            )
                        , it "should error when a quantity variation ratio is 0"
                            (Amount.fromFloat 100
                                |> Component.computeInitialAmount [ Unit.qtyVariationRatio 0 ]
                                |> expectResultErrorContains "Un ratio de variation de quantité ne peut pas être de 0"
                            )
                        ]
                    , describe "computeItemResults"
                        (let
                            toComputedResults =
                                decodeJsonThen Component.decodeItem
                                    (Component.computeItemResults requirements defaultTransportOptions [])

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
                                |> combineMapBoth_ (toComputedResults >> Result.map extractEcsImpact)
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
                                    (Component.extractUnitMass results |> Mass.inKilograms)
                                    (Component.extractMass results |> Mass.inKilograms)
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
                                        (Component.extractUnitMass unitResults |> Mass.inKilograms)
                                        (Component.extractUnitMass doubledResults |> Mass.inKilograms)
                                    , expectFloatMostlyEqual
                                        ((Component.extractMass unitResults |> Mass.inKilograms) * 2)
                                        (Component.extractMass doubledResults |> Mass.inKilograms)
                                    , expectFloatMostlyEqual
                                        ((Component.getTotalImpacts unitResults |> getEcsImpact) * 2)
                                        (Component.getTotalImpacts doubledResults |> getEcsImpact)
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
                                        Component.extractUnitMass results

                                    elementShares =
                                        Component.extractItems results
                                            |> List.map
                                                (\elementResults ->
                                                    unitMass
                                                        |> Component.elementMassShare (Component.extractMass elementResults)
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
                                                Component.extractUnitMass results
                                        in
                                        Component.extractItems results
                                            |> List.map
                                                (\elementResults ->
                                                    unitMass
                                                        |> Component.elementMassShare (Component.extractMass elementResults)
                                                )
                                in
                                expectAllSucceed
                                    [ extractShares doubledResults
                                        |> Expect.equal (extractShares unitResults)
                                    , extractShares doubledResults
                                        |> Expect.equal [ Split.half, Split.half ]
                                    , Component.extractUnitMass doubledResults
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual (Component.extractUnitMass unitResults |> Mass.inKilograms)
                                    ]
                            )
                         ]
                        )
                    , describe "Unit mass handling" <|
                        unitMassTestSuite requirements fixtures
                    , describe "elementMassShare"
                        [ it "should be 50% when element mass is half of unit mass"
                            (Component.elementMassShare (Mass.kilograms 1) (Mass.kilograms 2)
                                |> Expect.equal Split.half
                            )
                        , it "should be 0 when unit mass is 0"
                            (Component.elementMassShare (Mass.kilograms 1) Quantity.zero
                                |> Expect.equal Split.zero
                            )
                        , it "should be 0 when element mass is 0"
                            (Component.elementMassShare Quantity.zero (Mass.kilograms 2)
                                |> Expect.equal Split.zero
                            )
                        , it "should be 100% when element mass equals unit mass"
                            (Component.elementMassShare (Mass.kilograms 2) (Mass.kilograms 2)
                                |> Expect.equal Split.full
                            )
                        ]
                    , describe "computePackagingImpacts"
                        (let
                            computePackagingEcsImpacts packagings =
                                Component.emptyLifeCycle
                                    |> Component.computePackagingImpacts requirements
                                        (emptyQuery |> (\query -> { query | packagings = packagings }))
                                    |> Result.map (.packaging >> List.map getEcsImpact)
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
                                            [ Component.packaging (Amount.fromFloat 2) chipsBagProcess.id ]
                                    )
                                |> Result.map (List.head >> Maybe.withDefault -99)
                            )
                            (\chipsBagEcsImpactFloat packagingImpacts ->
                                -- As we added 2 bags, check that the packaging impacts is strictly twice one bag ecs impact
                                Expect.within (Expect.Absolute 0.0001) (2 * chipsBagEcsImpactFloat) packagingImpacts
                            )
                         , it "should propagate the error for an unknown packaging process"
                            -- unknown process id
                            (Process.idFromString nonExistentUuid
                                |> Result.andThen
                                    (\missingPackagingId ->
                                        computePackagingEcsImpacts [ Component.packaging (Amount.fromFloat 1) missingPackagingId ]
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
                                        ( Component.extractMass lifeCycle.production
                                            |> Mass.inKilograms
                                        , Mass.inKilograms lifeCycle.productMass
                                        , lifeCycle.assembly |> Component.extractImpacts |> getEcsImpact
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
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg"
                                |> Result.andThen
                                    (\categoryProduct ->
                                        """{ "components": [{ "id": "9178fe2e-6944-41d5-ad1b-7abbe8905c48", "quantity": 1 }] }"""
                                            |> decodeJsonThen (Component.decodeQuery db.processes)
                                                (\query ->
                                                    query
                                                        |> Component.updateProduct (Just categoryProduct)
                                                        |> Component.compute requirements
                                                )
                                    )
                            )
                            (Expect.all
                                [ .assembly >> Component.extractItems >> List.length >> Expect.equal 1
                                , .assembly >> Component.extractImpacts >> getEcsImpact >> Expect.greaterThan 0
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
                                            |> Component.extractMass
                                            |> Mass.inKilograms

                                    operationMasses =
                                        lifeCycle.assembly
                                            |> Component.extractItems
                                            |> List.map (Component.extractMass >> Mass.inKilograms)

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
                                |> decodeJsonThen (Component.decodeQuery db.processes) Ok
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
                                        Component.extractItems lifeCycle.production
                                            |> List.head
                                            |> Maybe.andThen (Component.extractItems >> List.head)
                                in
                                case element of
                                    Just elementResults ->
                                        case elementResults |> Component.extractItems |> List.head of
                                            Just material ->
                                                expectAllSucceed
                                                    [ material
                                                        |> Component.extractAmount
                                                        |> Amount.toFloat
                                                        |> expectFloatMostlyEqual (1 / weavingRatio / confectionRatio)
                                                    , Component.extractMass elementResults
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
                                        Component.extractMass lifeCycle.production
                                            |> Mass.inKilograms

                                    baseDistributionVolume =
                                        Volume.inCubicMeters lifeCycle.distribution.volume

                                    baseEndOfLifeMass =
                                        Component.getEndOfLifeTotalMass requirements lifeCycle

                                    baseEndOfLifeImpact =
                                        getEcsImpact lifeCycle.endOfLife

                                    baseToAssemblyImpact =
                                        getEcsImpact lifeCycle.transports.toAssembly.impacts

                                    baseToDistributionImpact =
                                        getEcsImpact lifeCycle.transports.toDistribution.impacts
                                in
                                [ it "should keep the post-assembly product mass equal to the case without assembly waste"
                                    (withAssemblyWaste.productMass
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual (Mass.inKilograms lifeCycle.productMass)
                                    )
                                , it "should grow production mass by the inverse combined assembly ratio"
                                    (withAssemblyWaste.production
                                        |> Component.extractMass
                                        |> Mass.inKilograms
                                        |> expectFloatMostlyEqual (baseProductionMass * incomingMassRatio)
                                    )
                                , it "should keep EoL stage material masses equal to the case without assembly waste"
                                    (withAssemblyWaste
                                        |> Component.getEndOfLifeTotalMass requirements
                                        |> expectFloatMostlyEqual baseEndOfLifeMass
                                    )
                                , it "should keep EoL stage impacts equal to the case without assembly waste"
                                    (withAssemblyWaste.endOfLife
                                        |> getEcsImpact
                                        |> expectFloatMostlyEqual baseEndOfLifeImpact
                                    )
                                , it "should keep distribution stage volume equal to the case without assembly waste"
                                    (withAssemblyWaste.distribution.volume
                                        |> Volume.inCubicMeters
                                        |> expectFloatMostlyEqual baseDistributionVolume
                                    )
                                , it "should keep transport to distribution impacts equal to the case without assembly waste"
                                    (withAssemblyWaste.transports.toDistribution.impacts
                                        |> getEcsImpact
                                        |> expectFloatMostlyEqual baseToDistributionImpact
                                    )
                                , it "should grow transport to assembly impacts by the inverse combined assembly ratio"
                                    (expectAllSucceed
                                        [ baseToAssemblyImpact |> Expect.greaterThan 0
                                        , withAssemblyWaste.transports.toAssembly.impacts
                                            |> getEcsImpact
                                            |> expectFloatMostlyEqual (baseToAssemblyImpact * incomingMassRatio)
                                        ]
                                    )
                                , it "should keep EoL stage masses consistent with product mass"
                                    (withAssemblyWaste
                                        |> Component.getEndOfLifeTotalMass requirements
                                        |> expectFloatMostlyEqual (Mass.inKilograms withAssemblyWaste.productMass)
                                    )
                                ]
                            )
                        ]
                    , describe "computeTransports"
                        [ suiteFromResult2 "unknown locations"
                            -- setup
                            ("""[{ "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }]"""
                                |> decodeJsonThen (Decode.list Component.decodeItem) (computeItemsWithRequirements requirements)
                            )
                            ("""[ { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }
                                , { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
                                ]"""
                                |> decodeJsonThen (Decode.list Component.decodeItem) (computeItemsWithRequirements requirements)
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
                                                |> getEcsImpact
                                            , productAssembledInFrance
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> getEcsImpact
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
                                        |> getEcsImpact
                                        |> Expect.greaterThan 0
                                    )
                                , it "should add transport impacts to distribution when shipping a single item"
                                    (singleItemProduct
                                        |> .transports
                                        |> .toDistribution
                                        |> .impacts
                                        |> getEcsImpact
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
                                        |> getEcsImpact
                                        |> Expect.equal 0
                                    )
                                , it "should not add transport to distribution"
                                    (emptyProduct
                                        |> .transports
                                        |> .toDistribution
                                        |> .impacts
                                        |> getEcsImpact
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
                                                |> getEcsImpact
                                            , productAssembledInUnknownCountry
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> getEcsImpact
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
                                                |> getEcsImpact

                                        heavierProductAssembledInUnknownCountryImpacts =
                                            heavierProductAssembledInUnknownCountry
                                                |> .transports
                                                |> .toDistribution
                                                |> .impacts
                                                |> getEcsImpact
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
                                                |> getEcsImpact

                                        heavierProductAssembledInUnknownCountryImpacts =
                                            heavierProductAssembledInUnknownCountry
                                                |> .transports
                                                |> .toAssembly
                                                |> .impacts
                                                |> getEcsImpact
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
                            (findProcessByLabel requirements "Production de fibres de coton")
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
                                    |> Component.computeElementResults requirements defaultTransportOptions
                                    |> Result.map Component.extractItems
                                    |> Result.map (List.any (Component.extractStage >> (==) (Just Component.TransportStage)))
                                    |> Expect.equal (Ok True)
                            )
                        , let
                            getTransportStageEcs =
                                Component.stagesImpacts >> .transports >> Maybe.map getEcsImpact >> Maybe.withDefault 0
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
                                                |> updateRequirementsProcess woodProcess
                                                    -- tag the process as transported_cooled
                                                    (\process -> { process | categories = Category.TransportedCooled :: process.categories })
                                    in
                                    """{"components": [{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }]}"""
                                        |> decodeJsonThen (Component.decodeQuery db.processes) (Component.compute testSpecificReqs)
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
                                (Component.computeTransportDistance requirements Split.zero (Just portugal) (Just france)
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
                                (Component.computeTransportDistance requirements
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
                                (Component.computeTransportDistance requirements Split.zero Nothing Nothing
                                    |> Expect.equal (Ok Nothing)
                                )
                            , let
                                getRoad from to =
                                    Component.computeTransportDistance requirements Split.zero from to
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
                                    |> Component.computeTransportedMassImpacts requirements
                                        defaultTransportOptions
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.impacts >> getEcsImpact)
                                    |> Result.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should never include air transport with default transport options"
                                (Mass.kilogram
                                    |> Component.computeTransportedMassImpacts requirements
                                        defaultTransportOptions
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.air >> Length.inKilometers)
                                    |> Result.withDefault 1
                                    |> Expect.equal 0
                                )
                            , it "should include air transport when the option is set"
                                (Mass.kilogram
                                    |> Component.computeTransportedMassImpacts requirements
                                        { defaultTransportOptions | byAir = Split.full }
                                        (Just portugal)
                                        (Just france)
                                    |> Result.map (.air >> Length.inKilometers)
                                    |> Result.withDefault -99
                                    |> Expect.greaterThan 0
                                )
                            , it "should include cooled transport when the option is set"
                                (Mass.kilogram
                                    |> Component.computeTransportedMassImpacts requirements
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
                            (Component.computeVolumeFromMass (Mass.kilograms 1000)
                                |> Expect.equal (Volume.cubicMeters 1)
                            )
                        ]
                    , describe "decodeItem"
                        [ it "should decode an item"
                            ("""{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }"""
                                |> decodeJson Component.decodeItem
                                |> Expect.ok
                            )
                        , it "should decode a catalogue item without a custom payload"
                            ("""{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }"""
                                |> decodeJson Component.decodeItem
                                |> Result.map .custom
                                |> Expect.equal (Ok Nothing)
                            )
                        , itFromResult "should decode an item with a custom material country override"
                            ("""{
                                  "quantity": 1,
                                  "custom": {
                                    "elements": [
                                      {
                                        "amount": 1,
                                        "material": {
                                          "id": "17431e06-2973-516e-b043-be9ad405e4fb",
                                          "country": "CN"
                                        }
                                      }
                                    ]
                                  }
                                }"""
                                |> decodeJsonThen Component.decodeItem
                                    (.custom
                                        >> Maybe.andThen (.elements >> LE.getAt 0)
                                        >> Maybe.map (.material >> .country)
                                        >> Result.fromMaybe "Missing custom element material country"
                                    )
                            )
                            (Expect.equal (Just CountryCode.china))
                        , itFromResult "should decode an item with a custom transform country override"
                            ("""{
                                  "quantity": 1,
                                  "custom": {
                                    "elements": [
                                      {
                                        "amount": 1,
                                        "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                                        "transforms": [
                                          {
                                            "id": "931c9bb0-619a-5f75-b41b-ab8061e2ad92",
                                            "country": "CN"
                                          }
                                        ]
                                      }
                                    ]
                                  }
                                }"""
                                |> decodeJsonThen Component.decodeItem
                                    (.custom
                                        >> Maybe.andThen (.elements >> LE.getAt 0)
                                        >> Maybe.andThen (.transforms >> LE.getAt 0)
                                        >> Maybe.map .country
                                        >> Result.fromMaybe "Missing custom element transform country"
                                    )
                            )
                            (Expect.equal (Just CountryCode.china))
                        , itFromResult "should decode an item with name and elements at the root"
                            ("""{
                                  "quantity": 1,
                                  "name": "Tomate FR",
                                  "elements": [
                                    {
                                      "amount": 0.2,
                                      "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                    }
                                  ]
                                }"""
                                |> decodeJsonThen Component.decodeItem
                                    (.custom
                                        >> Maybe.andThen .name
                                        >> Result.fromMaybe "Missing custom name"
                                    )
                            )
                            (Expect.equal "Tomate FR")
                        , it "should reject an item with an invalid nested custom object"
                            ("""{"quantity":1,"custom":{"name":"X"}}"""
                                |> decodeJson Component.decodeItem
                                |> expectResultErrorContains "elements"
                            )
                        , it "should reject an item with invalid elements at the root"
                            ("""{"quantity":1,"name":"X","elements":[{"amount":1}]}"""
                                |> decodeJson Component.decodeItem
                                |> expectResultErrorContains "material"
                            )
                        , itFromResult "should prefer a nested custom object over root elements"
                            ("""{
                                  "quantity": 1,
                                  "name": "Flat name",
                                  "elements": [
                                    {
                                      "amount": 1,
                                      "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                    }
                                  ],
                                  "custom": {
                                    "name": "Nested name",
                                    "elements": [
                                      {
                                        "amount": 0.5,
                                        "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                      }
                                    ]
                                  }
                                }"""
                                |> decodeJsonThen Component.decodeItem
                                    (.custom
                                        >> Maybe.andThen .name
                                        >> Result.fromMaybe "Missing custom name"
                                    )
                            )
                            (Expect.equal "Nested name")
                        , itFromResult "should encode custom fields at the item root"
                            ("""{
                                  "quantity": 1,
                                  "custom": {
                                    "name": "Test",
                                    "elements": [
                                      {
                                        "amount": 1,
                                        "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                      }
                                    ]
                                  }
                                }"""
                                |> decodeJsonThen Component.decodeItem
                                    (Component.encodeItem >> Encode.encode 0 >> Ok)
                            )
                            (Expect.all
                                [ String.contains "\"custom\"" >> Expect.equal False
                                , String.contains "\"elements\"" >> Expect.equal True
                                , String.contains "\"name\":\"Test\"" >> Expect.equal True
                                ]
                            )
                        ]
                    , describe "getDocLink"
                        [ it "should retrieve a sectored documentation link"
                            ("assembly"
                                |> Component.getDocLink requirements.config (Sector.Generic Sector.Veli)
                                |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/vehicules/cycle-de-vie/assemblage")
                            )
                        , it "should fallback to a default documentation link when no sectored link exists"
                            ("assembly"
                                |> Component.getDocLink requirements.config (Sector.Generic Sector.Object)
                                |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/methodes-transverses/assemblage")
                            )
                        , it "should retrieve Nothing when no doc link exists"
                            ("invalid"
                                |> Component.getDocLink requirements.config (Sector.Generic Sector.Object)
                                |> Expect.equal Nothing
                            )
                        ]
                    , suiteFromResult "itemToComponent"
                        ("""{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                              "quantity": 1,
                              "custom": {
                                "name": "custom name",
                                "elements": [
                                  {
                                    "amount": 0.00044,
                                    "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                  }
                                ]
                              }
                            }"""
                            |> decodeJson Component.decodeItem
                            |> Result.andThen
                                (\item ->
                                    item
                                        |> Component.itemToComponent db
                                        |> Result.map (\component -> ( item.custom, component ))
                                )
                        )
                        (\( maybeCustom, component ) ->
                            [ it "should merge custom item elements into a final component"
                                (Expect.equal component.elements
                                    (maybeCustom
                                        |> Maybe.map .elements
                                        |> Maybe.withDefault []
                                    )
                                )
                            , it "should merge custom item name into a final component"
                                (Expect.equal component.name "custom name")
                            ]
                        )
                    , itFromResult "itemToString with an existing component"
                        (""" { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                               "quantity": 1,
                               "custom": {
                                 "elements": [
                                   {
                                     "amount": 0.00044,
                                     "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                   },
                                   {
                                     "amount": 0.00088,
                                     "material": "59b42284-3e45-5343-8a20-1d7d66137461"
                                   }
                                 ]
                               }
                            }"""
                            |> decodeJsonThen Component.decodeItem (Component.itemToString db)
                        )
                        (Expect.equal "1 Pied 70 cm (plein bois) [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]")
                    , itFromResult "itemToString with an existing component and a custom name"
                        -- setup
                        (""" { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                               "quantity": 1,
                               "custom": {
                                 "name": "Customized existing component",
                                 "elements": [
                                   {
                                     "amount": 0.00044,
                                     "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                   },
                                   {
                                     "amount": 0.00088,
                                     "material": "59b42284-3e45-5343-8a20-1d7d66137461"
                                   }
                                 ]
                               }
                            }"""
                            |> decodeJsonThen Component.decodeItem (Component.itemToString db)
                        )
                        (Expect.equal "1 Customized existing component [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]")
                    , itFromResult "itemToString with a new component"
                        (""" { "quantity": 1,
                               "custom": {
                                 "name": "Custom new component",
                                 "elements": [
                                   {
                                     "amount": 0.00044,
                                     "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                   },
                                   {
                                     "amount": 0.00088,
                                     "material": "59b42284-3e45-5343-8a20-1d7d66137461"
                                   }
                                 ]
                               }
                            }"""
                            |> decodeJsonThen Component.decodeItem (Component.itemToString db)
                        )
                        (Expect.equal "1 Custom new component [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]")
                    , it "queryToString with an empty query"
                        (Component.queryToString db emptyQuery
                            |> Expect.equal (Ok "")
                        )
                    , itFromResult "queryToString with a product category"
                        (List.head db.products
                            |> Result.fromMaybe "No product categories in db"
                            |> Result.andThen
                                (\product ->
                                    { emptyQuery | product = Just product.id }
                                        |> Component.queryToString db
                                        |> Result.map (\description -> ( product.label, description ))
                                )
                        )
                        (\( label, description ) -> Expect.equal label description)
                    , suiteFromResult "queryToString with items, assembly, packaging, distribution and consumption"
                        (""" { "components": [
                                 { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                                   "quantity": 1,
                                   "custom": {
                                     "elements": [
                                       {
                                         "amount": 0.00044,
                                         "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                       },
                                       {
                                         "amount": 0.00088,
                                         "material": "59b42284-3e45-5343-8a20-1d7d66137461"
                                       }
                                     ]
                                   }
                                 }
                               ],
                               "assembly": {
                                 "country": "FR",
                                 "operations": [ "b8d0dc25-170d-4c6a-93e5-ee31347316cc" ]
                               },
                               "packagings": [
                                 { "amount": 2, "processId": "4a80c078-9f86-4a7d-b402-73db3381e33b" }
                               ],
                               "distribution": "29118025-efa0-47bb-94e2-f5ccba31a903",
                               "consumptions": [
                                 { "amount": 1, "processId": "931c9bb0-619a-5f75-b41b-ab8061e2ad92" }
                               ]
                             }"""
                            |> decodeJsonThen (Component.decodeQuery db.processes) (Component.queryToString db)
                        )
                        (\description ->
                            [ it "should have the expected items description"
                                (description
                                    |> expectStringContains "1 Pied 70 cm (plein bois) [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]"
                                )
                            , it "should have the expected assembly description"
                                (description
                                    |> expectStringContains "Assemblage (France)\u{00A0}: Fake assembly process with 50% waste"
                                )
                            , it "should have the expected packaging description"
                                (description
                                    |> expectStringContains "Emballage\u{00A0}: 2Item(s) Sachet en plastique (PP) pour chips - 150g - Proxy"
                                )
                            , it "should have the expected distribution description"
                                (description
                                    |> expectStringContains "Distribution\u{00A0}: Vente au détail\u{202F}: produit sec"
                                )
                            , it "should have the expected consumption description"
                                (description
                                    |> expectStringContains "Consommation\u{00A0}: 1kWh Electricité basse tension, France"
                                )
                            ]
                        )
                    , suiteFromResult "getEndOfLifeDetailedImpacts"
                        -- setup
                        (chair
                            |> Result.andThen (computeItemsWithRequirements requirements)
                            |> Result.map
                                (\lifeCycle ->
                                    lifeCycle
                                        |> Component.getEndOfLifeDetailedImpacts requirements True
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
                    , let
                        query =
                            { emptyQuery
                                | assembly =
                                    { country = Just CountryCode.france
                                    , operations = Nothing
                                    }
                            }
                      in
                      describe "mapItems"
                        [ it "should reset the assembly country when mapItems empties the list"
                            (query
                                |> Component.mapItems (always [])
                                |> .assembly
                                |> .country
                                |> Expect.equal Nothing
                            )
                        , it "should preserve the assembly country when mapItems keeps the list"
                            (query
                                |> Component.mapItems (always [ Component.createItem Nothing ])
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                            )
                        ]
                    , suiteFromResult2 "removeElement"
                        -- setup
                        fixtures.sofaFabric
                        fixtures.steel
                        -- tests
                        (\testComponent material ->
                            [ itFromResult "should remove an item element"
                                ("""[ { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 } ]"""
                                    |> decodeJsonThen (Decode.list Component.decodeItem)
                                        (Component.addElement ( testComponent, 0 ) material
                                            >> Result.map (Component.removeElement ( ( testComponent, 0 ), 1 ))
                                        )
                                    |> Result.map
                                        (\items ->
                                            items
                                                -- get the first component item
                                                |> LE.getAt 0
                                                -- access its custom property
                                                |> Maybe.andThen .custom
                                                -- get custom elements length
                                                |> Maybe.map (.elements >> List.length)
                                        )
                                )
                                (Expect.equal (Just 2))
                            ]
                        )
                    , suiteFromResult2 "removeElementTransform"
                        fixtures.chairBack
                        fixtures.injectionMoulding
                        -- tests
                        (\testComponent testProcess ->
                            [ itFromResult "should remove an element transform"
                                (chair
                                    |> Result.andThen (Component.addElementTransform ( ( testComponent, 1 ), 0 ) Nothing testProcess)
                                    |> Result.map (Component.removeElementTransform ( ( testComponent, 1 ), 0 ) 0)
                                    |> Result.map (LE.getAt 1)
                                )
                                (Expect.equal
                                    (Just
                                        { custom = Nothing
                                        , id = testComponent.id
                                        , quantity = Component.quantityFromInt 1
                                        , unitMass = Nothing
                                        }
                                    )
                                )
                            ]
                        )
                    , suiteFromResult3 "setElementMaterial"
                        -- setup
                        fixtures.chairBack
                        fixtures.steel
                        fixtures.injectionMoulding
                        -- tests
                        (\testComponent validTestProcess invalidTestProcess ->
                            [ itFromResult "should set a valid element material"
                                (chair
                                    |> Result.andThen (Component.setElementMaterial requirements.db ( ( testComponent, 1 ), 0 ) validTestProcess)
                                    |> Result.map
                                        (\items ->
                                            items
                                                -- get second component item
                                                |> LE.getAt 1
                                                -- access its custom property
                                                |> Maybe.andThen .custom
                                                -- access the first element
                                                |> Maybe.andThen (.elements >> LE.getAt 0)
                                                -- and its material process id
                                                |> Maybe.map (.material >> .id)
                                        )
                                )
                                -- it should be equal to the one we swapped in
                                (Expect.equal (Just validTestProcess.id))
                            , it "should reject an invalid element material"
                                (chair
                                    |> Result.andThen (Component.setElementMaterial requirements.db ( ( testComponent, 1 ), 0 ) invalidTestProcess)
                                    |> expectResultErrorContains "Seuls les procédés de catégorie `material` sont mobilisables comme matière"
                                )
                            ]
                        )
                    , let
                        query =
                            { emptyQuery
                                | assembly =
                                    { country = Just CountryCode.france
                                    , operations = Nothing
                                    }
                            }
                      in
                      describe "setQueryItems"
                        [ it "should preserve the assembly country for a single item"
                            (query
                                |> Component.setQueryItems [ Component.createItem Nothing ]
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                            )
                        , it "should preserve the assembly country for multiple items"
                            (query
                                |> Component.setQueryItems [ Component.createItem Nothing, Component.createItem Nothing ]
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                            )
                        , it "should reset the assembly country when the list becomes empty"
                            (query
                                |> Component.setQueryItems []
                                |> .assembly
                                |> .country
                                |> Expect.equal Nothing
                            )
                        ]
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
                            |> Result.map (\results -> ( results, Component.stagesImpacts results ))
                        )
                        (\( lifeCycle, stagesImpacts ) ->
                            [ it "should compute material stage impacts"
                                (stagesImpacts.materials
                                    |> Maybe.map getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute transformation stage impacts"
                                (stagesImpacts.transform
                                    |> Maybe.map getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute packaging impacts"
                                (stagesImpacts.endOfLife
                                    |> Maybe.map getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute end of life stage impacts"
                                (stagesImpacts.endOfLife
                                    |> Maybe.map getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should compute use stage consumption impacts"
                                (stagesImpacts.usage
                                    |> Maybe.map getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            , it "should have total stages impacts equal total impacts"
                                ([ stagesImpacts.materials, stagesImpacts.transform, stagesImpacts.transports ]
                                    |> List.filterMap identity
                                    |> ImpactSet.sumImpacts
                                    |> getEcsImpact
                                    |> expectFloatMostlyEqual
                                        ([ Component.extractImpacts lifeCycle.production
                                         , lifeCycle.transports.toAssembly.impacts
                                         , lifeCycle.transports.toDistribution.impacts
                                         ]
                                            |> ImpactSet.sumImpacts
                                            |> getEcsImpact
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
                            |> Result.map Component.stagesImpacts
                        )
                        (\stagesImpacts ->
                            [ it "should also compute end of life stage impacts when not recyclable"
                                (stagesImpacts.endOfLife
                                    |> Maybe.map getEcsImpact
                                    |> Maybe.withDefault 0
                                    |> Expect.greaterThan 0
                                )
                            ]
                        )
                    , suiteFromResult "updateItemCustomName"
                        -- setup
                        fixtures.sofaFabric
                        -- tests
                        (\testComponent ->
                            [ itFromResult "should set a custom name to a component item"
                                (""" [ { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 } ]"""
                                    |> decodeJsonThen (Decode.list Component.decodeItem)
                                        (Component.updateItemCustomName ( testComponent, 0 ) "My custom component" >> Ok)
                                    |> Result.map
                                        (\items ->
                                            items
                                                |> LE.getAt 0
                                                |> Maybe.andThen .custom
                                                |> Maybe.andThen .name
                                        )
                                )
                                (Expect.equal (Just "My custom component"))
                            , itFromResult "should trim a custom item name when serializing it"
                                (""" [ { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 } ]"""
                                    |> decodeJsonThen (Decode.list Component.decodeItem)
                                        (Component.updateItemCustomName ( testComponent, 0 ) " My custom component " >> Ok)
                                    |> Result.map (Encode.list Component.encodeItem >> Encode.encode 0)
                                    |> Result.andThen (decodeJson (Decode.list Component.decodeItem))
                                    |> Result.map
                                        (\items ->
                                            items
                                                |> LE.getAt 0
                                                |> Maybe.andThen .custom
                                                |> Maybe.andThen .name
                                        )
                                )
                                (Expect.equal (Just "My custom component"))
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
                                (Component.useProcessAmount lifeCycle massDependentProcess (Amount.fromFloat 999)
                                    |> Amount.toFloat
                                    |> expectFloatMostlyEqual productMassInKg
                                )
                            , it "should return the given amount for a regular, non-mass-dependent process"
                                (Component.useProcessAmount lifeCycle lowVoltageElecProcess (Amount.fromFloat 3)
                                    |> Amount.toFloat
                                    |> expectFloatMostlyEqual 3
                                )
                            ]
                        )
                    , describe "validateItem"
                        [ it "should reject a non-positive quantity" <|
                            (Component.createItem Nothing
                                |> (\item -> { item | quantity = Component.quantityFromInt 0 })
                                |> Component.validateItem db.components
                                |> expectResultErrorContains "La quantité doit être un nombre entier positif"
                            )
                        , it "should reject an item referencing a missing component" <|
                            (Component.idFromString "64fa65b3-c2df-4fd0-958b-83965bd6aa09"
                                |> Result.map (\badId -> Component.createItem (Just badId))
                                |> Result.andThen (Component.validateItem db.components)
                                |> expectResultErrorContains "Aucun composant avec id="
                            )
                        ]
                    , suiteFromResult4 "validateQuery"
                        -- Non-existing process
                        (Process.idFromString nonExistentUuid)
                        -- Steel process
                        fixtures.steel
                        -- Sawing process
                        fixtures.sawing
                        -- Dry distribution process
                        fixtures.dryDistribution
                        -- Tests
                        (\nonExistingProcessId steelProcess sawingProcess dryDistributionProcess ->
                            [ describe "amount validation"
                                [ it "should reject a non-positive amount" <|
                                    ({ emptyQuery
                                        | consumptions =
                                            Just [ Component.consumption (Just (Amount.fromFloat -1)) steelProcess.id ]
                                     }
                                        |> Component.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains "Une quantité doit être supérieure ou égale à zéro"
                                    )
                                ]
                            , describe "distribution validation"
                                [ it "should accept a distribution process" <|
                                    (emptyQuery
                                        |> Component.updateDistribution (Just dryDistributionProcess.id)
                                        |> Component.validateQuery requirements
                                        |> Expect.ok
                                    )
                                , it "should reject a distribution referencing a missing process" <|
                                    (emptyQuery
                                        |> Component.updateDistribution (Just nonExistingProcessId)
                                        |> Component.validateQuery requirements
                                        |> expectResultErrorContains "Procédé introuvable par id"
                                    )
                                , it "should reject a distribution referencing a process that is not a distribution" <|
                                    (emptyQuery
                                        |> Component.updateDistribution (Just sawingProcess.id)
                                        |> Component.validateQuery requirements
                                        |> expectResultErrorContains "Le procédé n'est pas une distribution"
                                    )
                                , it "should reject a distribution referencing a process that does not accept a volume" <|
                                    (emptyQuery
                                        |> Component.updateDistribution (Just dryDistributionProcess.id)
                                        |> Component.validateQuery
                                            (requirements
                                                |> updateRequirementsProcess dryDistributionProcess
                                                    (\p -> { p | unit = Process.SquareMeter })
                                            )
                                        |> expectResultErrorContains "Le procédé de distribution doit accepter un volume"
                                    )
                                , it "should reject a distribution referencing a process with the wrong sector" <|
                                    (emptyQuery
                                        |> Component.updateDistribution (Just dryDistributionProcess.id)
                                        |> Component.validateQuery
                                            (requirements
                                                |> updateRequirementsProcess dryDistributionProcess
                                                    (\p -> { p | sectors = [] })
                                            )
                                        |> expectResultErrorContains
                                            ("Le procédé "
                                                ++ Process.idToString dryDistributionProcess.id
                                                ++ " n'est pas disponible pour le périmètre "
                                                ++ Sector.toLabel (Sector.Generic Sector.Object)
                                            )
                                    )
                                ]
                            , describe "durability validation"
                                (let
                                    validateDurability sector durability =
                                        emptyQuery
                                            |> Component.updateDurability (Unit.ratio durability)
                                            |> Component.validateQuery { requirements | sector = Sector.Generic sector }
                                 in
                                 [ it "should accept a durability param enabled by config"
                                    (validateDurability Sector.Object 1.42
                                        |> Expect.ok
                                    )
                                 , it "should reject a durability param disabled by config"
                                    (validateDurability Sector.Food2 1.42
                                        |> expectResultErrorContains
                                            ("La durabilité n'est pas activée pour le périmètre "
                                                ++ Sector.toLabel (Sector.Generic Sector.Food2)
                                            )
                                    )
                                 , it "should accept durability at the default bounds for object"
                                    (validateDurability Sector.Object 0.5
                                        |> Expect.ok
                                    )
                                 , it "should accept durability at the default upper bound for object"
                                    (validateDurability Sector.Object 1.5
                                        |> Expect.ok
                                    )
                                 , it "should reject durability below the default bounds for object"
                                    (validateDurability Sector.Object 0.49
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should reject durability above the default bounds for object"
                                    (validateDurability Sector.Object 1.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should accept durability at the default bounds for veli"
                                    (validateDurability Sector.Veli 0.5
                                        |> Expect.ok
                                    )
                                 , it "should accept durability at the default upper bound for veli"
                                    (validateDurability Sector.Veli 1.5
                                        |> Expect.ok
                                    )
                                 , it "should reject durability below the default bounds for veli"
                                    (validateDurability Sector.Veli 0.49
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should reject durability above the default bounds for veli"
                                    (validateDurability Sector.Veli 1.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should accept durability at the apparel bounds"
                                    (validateDurability Sector.Apparel 0.67
                                        |> Expect.ok
                                    )
                                 , it "should accept durability at the apparel upper bound"
                                    (validateDurability Sector.Apparel 1.45
                                        |> Expect.ok
                                    )
                                 , it "should reject durability below the apparel bounds"
                                    (validateDurability Sector.Apparel 0.66
                                        |> expectResultErrorContains "compris(e) entre 0.67 et 1.45"
                                    )
                                 , it "should reject durability above the apparel bounds"
                                    (validateDurability Sector.Apparel 1.46
                                        |> expectResultErrorContains "compris(e) entre 0.67 et 1.45"
                                    )
                                 , it "should accept durability at the furniture upper bound"
                                    (validateDurability Sector.Furniture 2.5
                                        |> Expect.ok
                                    )
                                 , it "should reject durability above the furniture bounds"
                                    (validateDurability Sector.Furniture 2.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 2.5"
                                    )
                                 ]
                                )
                            , describe "process validation"
                                [ it "should reject a consumption referencing a missing process" <|
                                    ({ emptyQuery
                                        | consumptions =
                                            Just [ Component.consumption (Just (Amount.fromFloat 1)) nonExistingProcessId ]
                                     }
                                        |> Component.validateQuery requirements
                                        |> expectResultErrorContains ("Aucun procédé scopé Objets avec cet id: " ++ Process.idToString nonExistingProcessId)
                                    )
                                , it "should reject a consumption referencing a process with the wrong sector" <|
                                    ({ emptyQuery
                                        | consumptions =
                                            -- Note: the sawing process isn't sectored for Food2
                                            Just [ Component.consumption (Just (Amount.fromFloat 1)) sawingProcess.id ]
                                     }
                                        |> Component.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains ("Aucun procédé scopé Alimentaire BÉTA avec cet id: " ++ Process.idToString sawingProcess.id)
                                    )
                                , itFromResult "should reject a productmassdependent consumption with an amount"
                                    (findProcessByLabel requirements "Cuisson au four")
                                    (\oven ->
                                        { emptyQuery
                                            | consumptions = Just [ Component.consumption (Just (Amount.fromFloat 1)) oven.id ]
                                        }
                                            |> Component.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                            |> expectResultErrorContains "le champ amount n'est pas accepté"
                                    )
                                , itFromResult "should reject a non-productmassdependent consumption without an amount"
                                    (Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                        |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                    )
                                    (\packaging ->
                                        { emptyQuery
                                            | consumptions = Just [ Component.consumption Nothing packaging.id ]
                                        }
                                            |> Component.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                            |> expectResultErrorContains "le champ amount est requis"
                                    )
                                , it "should reject a packaging referencing a missing process" <|
                                    ({ emptyQuery
                                        | packagings =
                                            [ Component.packaging (Amount.fromFloat 1) nonExistingProcessId
                                            ]
                                     }
                                        |> Component.validateQuery requirements
                                        |> expectResultErrorContains ("Aucun procédé scopé Objets avec cet id: " ++ Process.idToString nonExistingProcessId)
                                    )
                                , it "should reject a packaging referencing a process with the wrong sector" <|
                                    ({ emptyQuery
                                        | packagings =
                                            -- Note: the sawing process isn't sectored for Food2
                                            [ Component.packaging (Amount.fromFloat 1) sawingProcess.id
                                            ]
                                     }
                                        |> Component.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains ("Aucun procédé scopé Alimentaire BÉTA avec cet id: " ++ Process.idToString sawingProcess.id)
                                    )
                                ]
                            ]
                        )
                    , describe "optional product category"
                        [ describe "decoding"
                            [ it "should decode a query with no product field defined" <|
                                ("""{"components":[]}"""
                                    |> decodeJson (Component.decodeQuery db.processes)
                                    |> Result.map .product
                                    |> Expect.equal (Ok Nothing)
                                )
                            , it "should decode omitted consumptions, cooling, and assembly operations as unspecified" <|
                                ("""{"components":[]}"""
                                    |> decodeJson (Component.decodeQuery db.processes)
                                    |> Result.map
                                        (\query ->
                                            ( query.consumptions
                                            , query.transportOptions.cooling
                                            , query.assembly.operations
                                            )
                                        )
                                    |> Expect.equal (Ok ( Nothing, Nothing, Nothing ))
                                )
                            , it "should decode an explicit empty consumptions list" <|
                                ("""{"components":[],"consumptions":[]}"""
                                    |> decodeJson (Component.decodeQuery db.processes)
                                    |> Result.map .consumptions
                                    |> Expect.equal (Ok (Just []))
                                )
                            , itFromResult "should decode a productmassdependent consumption as a uuid"
                                (findProcessByLabel requirements "Cuisson au four")
                                (\oven ->
                                    ("""{"components":[],"consumptions":["{{id}}"]}"""
                                        |> String.replace "{{id}}" (Process.idToString oven.id)
                                    )
                                        |> decodeJson (Component.decodeQuery db.processes)
                                        |> Result.map .consumptions
                                        |> Expect.equal (Ok (Just [ Component.consumption Nothing oven.id ]))
                                )
                            , itFromResult "should decode a productmassdependent consumption as an object without amount"
                                (findProcessByLabel requirements "Cuisson au four")
                                (\oven ->
                                    ("""{"components":[],"consumptions":[{"processId":"{{id}}"}]}"""
                                        |> String.replace "{{id}}" (Process.idToString oven.id)
                                    )
                                        |> decodeJson (Component.decodeQuery db.processes)
                                        |> Result.map .consumptions
                                        |> Expect.equal (Ok (Just [ Component.consumption Nothing oven.id ]))
                                )
                            , itFromResult "should reject a productmassdependent consumption with an amount"
                                (findProcessByLabel requirements "Cuisson au four")
                                (\oven ->
                                    ("""{"components":[],"consumptions":[{"amount":1,"processId":"{{id}}"}]}"""
                                        |> String.replace "{{id}}" (Process.idToString oven.id)
                                    )
                                        |> decodeJson (Component.decodeQuery db.processes)
                                        |> expectResultErrorContains "le champ amount n'est pas accepté"
                                )
                            , itFromResult "should reject a non-productmassdependent consumption without an amount"
                                (Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                    |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                )
                                (\packaging ->
                                    ("""{"components":[],"consumptions":["{{id}}"]}"""
                                        |> String.replace "{{id}}" (Process.idToString packaging.id)
                                    )
                                        |> decodeJson (Component.decodeQuery db.processes)
                                        |> expectResultErrorContains "le champ amount est requis"
                                )
                            , itFromResult "should decode a non-productmassdependent consumption with an amount"
                                (Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                    |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                )
                                (\packaging ->
                                    ("""{"components":[],"consumptions":[{"amount":2,"processId":"{{id}}"}]}"""
                                        |> String.replace "{{id}}" (Process.idToString packaging.id)
                                    )
                                        |> decodeJson (Component.decodeQuery db.processes)
                                        |> Result.map .consumptions
                                        |> Expect.equal (Ok (Just [ Component.consumption (Just (Amount.fromFloat 2)) packaging.id ]))
                                )
                            , it "should decode an explicit empty assembly operations list" <|
                                ("""{"components":[],"assembly":{"operations":[]}}"""
                                    |> decodeJson (Component.decodeQuery db.processes)
                                    |> Result.map (.assembly >> .operations)
                                    |> Expect.equal (Ok (Just []))
                                )
                            , it "should decode explicitly disabled cooling" <|
                                ("""{"components":[],"transportOptions":{"cooling":false}}"""
                                    |> decodeJson (Component.decodeQuery db.processes)
                                    |> Result.map (.transportOptions >> .cooling)
                                    |> Expect.equal (Ok (Just False))
                                )
                            ]
                        , describe "encoding"
                            [ it "should omit unspecified consumptions, cooling, and assembly operations when encoding" <|
                                (emptyQuery
                                    |> Component.encodeQuery
                                    |> Encode.encode 0
                                    |> Expect.all
                                        [ String.contains "\"consumptions\"" >> Expect.equal False
                                        , String.contains "\"cooling\"" >> Expect.equal False
                                        , String.contains "\"operations\"" >> Expect.equal False
                                        ]
                                )
                            , it "should encode an explicit empty consumptions list" <|
                                ({ emptyQuery | consumptions = Just [] }
                                    |> Component.encodeQuery
                                    |> Encode.encode 0
                                    |> String.contains "\"consumptions\":[]"
                                    |> Expect.equal True
                                )
                            , it "should encode an explicit empty assembly operations list" <|
                                ({ emptyQuery | assembly = { emptyAssembly | operations = Just [] } }
                                    |> Component.encodeQuery
                                    |> Encode.encode 0
                                    |> String.contains "\"operations\":[]"
                                    |> Expect.equal True
                                )
                            , it "should encode explicit cooling false" <|
                                ({ emptyQuery | transportOptions = { defaultTransportOptions | cooling = Just False } }
                                    |> Component.encodeQuery
                                    |> Encode.encode 0
                                    |> String.contains "\"cooling\":false"
                                    |> Expect.equal True
                                )
                            ]
                        , it "should default product category assembly to an empty list when omitted" <|
                            ("""[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test",
                                  "scope": "food2"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .assembly)
                                |> Expect.equal (Ok (Just []))
                            )
                        , it "should default product category consumptions to an empty list when omitted" <|
                            ("""[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test",
                                  "scope": "food2"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .consumptions)
                                |> Expect.equal (Ok (Just []))
                            )
                        , itFromResult2 "should decode product category consumptions with optional amounts"
                            (findProcessByLabel requirements "Réfrigération")
                            (findProcessByLabel requirements "Cuisson à la poêle")
                            (\refrigeration panCooking ->
                                ("""[{
                                      "cooling": false,
                                      "consumptions": [
                                        { "processId": "{{refrigerationId}}" },
                                        { "amount": 5.5, "processId": "{{panCookingId}}" }
                                      ],
                                      "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                      "label": "Test",
                                      "scope": "food2"
                                    }]"""
                                    |> String.replace "{{refrigerationId}}" (Process.idToString refrigeration.id)
                                    |> String.replace "{{panCookingId}}" (Process.idToString panCooking.id)
                                )
                                    |> Product.decodeListFromJsonString
                                    |> Result.map (List.head >> Maybe.map .consumptions)
                                    |> Expect.equal
                                        (Ok
                                            (Just
                                                [ { amount = Nothing
                                                  , processId = refrigeration.id
                                                  }
                                                , { amount = Just (Amount.fromFloat 5.5)
                                                  , processId = panCooking.id
                                                  }
                                                ]
                                            )
                                        )
                            )
                        , itFromResult2 "should decode product category consumptions from process ids"
                            (findProcessByLabel requirements "Réfrigération")
                            (findProcessByLabel requirements "Cuisson au four")
                            (\refrigeration ovenCooking ->
                                ("""[{
                                      "cooling": false,
                                      "consumptions": ["{{refrigerationId}}", "{{ovenCookingId}}"],
                                      "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                      "label": "Test category",
                                      "scope": "food2"
                                    }]"""
                                    |> String.replace "{{refrigerationId}}" (Process.idToString refrigeration.id)
                                    |> String.replace "{{ovenCookingId}}" (Process.idToString ovenCooking.id)
                                )
                                    |> Product.decodeListFromJsonString
                                    |> Result.map (List.head >> Maybe.map .consumptions)
                                    |> Expect.equal
                                        (Ok
                                            (Just
                                                [ { amount = Nothing
                                                  , processId = refrigeration.id
                                                  }
                                                , { amount = Nothing
                                                  , processId = ovenCooking.id
                                                  }
                                                ]
                                            )
                                        )
                            )
                        , itFromResult "should decode product category assembly from process ids"
                            (findProcessByLabel requirements "Assemblage")
                            (\assemblage ->
                                ("""[{
                                      "assembly": ["{{assemblageId}}"],
                                      "cooling": false,
                                      "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                      "label": "Test category",
                                      "scope": "veli"
                                    }]"""
                                    |> String.replace "{{assemblageId}}" (Process.idToString assemblage.id)
                                )
                                    |> Product.decodeListFromJsonString
                                    |> Result.map (List.head >> Maybe.map .assembly)
                                    |> Expect.equal (Ok (Just [ assemblage.id ]))
                            )
                        , it "should default a missing deadstocks key to zero" <|
                            ("""[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test category",
                                  "scope": "object"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .deadstocks)
                                |> Expect.equal (Ok (Just Split.zero))
                            )
                        , it "should decode a deadstocks percent" <|
                            ("""[{
                                  "cooling": false,
                                  "deadstocks": 15,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test category",
                                  "scope": "object"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .deadstocks)
                                |> Expect.equal (Ok (Just Split.fifteen))
                            )
                        , itFromResult "should clear product, distribution, consumptions, assembly operations, and category cooling when unset"
                            (requirements.db.products |> List.head |> Result.fromMaybe "no product categories in test db")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> Component.updateProduct Nothing
                                    |> Expect.all
                                        [ .product >> Expect.equal Nothing
                                        , .assembly >> .operations >> Expect.equal Nothing
                                        , .distribution >> Expect.equal Nothing
                                        , .consumptions >> Expect.equal Nothing
                                        , .transportOptions >> .cooling >> Expect.equal Nothing
                                        ]
                            )
                        , itFromResult "should reset product category-dependent fields to Nothing when selecting a product"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> Expect.all
                                        [ .product >> Expect.equal (Just categoryProduct.id)
                                        , .assembly >> .operations >> Expect.equal Nothing
                                        , .consumptions >> Expect.equal Nothing
                                        , .distribution >> Expect.equal Nothing
                                        , .transportOptions >> .cooling >> Expect.equal Nothing
                                        ]
                            )
                        , itFromResult2 "should apply category default consumptions when selecting a product"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Réfrigération")
                            (\categoryProduct refrigeration ->
                                emptyQuery
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> Component.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal [ refrigeration.id ]
                            )
                        , itFromResult2 "should replace resolved consumptions when selecting another product category"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProductCategoryByLabel requirements "Produits congelés")
                            (\charcuterie frozen ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.updateProduct (Just frozen)
                                    |> Component.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal (List.map .processId frozen.consumptions)
                            )
                        , itFromResult "should not reset explicit consumptions when re-selecting the same product"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> (\query -> { query | consumptions = Just [] })
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> .consumptions
                                    |> Expect.equal (Just [])
                            )
                        , itFromResult2 "should let an explicit consumptions list take precedence over the category"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Cuisson au four")
                            (\charcuterie ovenCooking ->
                                { emptyQuery
                                    | consumptions = Just [ Component.consumption Nothing ovenCooking.id ]
                                    , product = Just charcuterie.id
                                }
                                    |> Component.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal [ ovenCooking.id ]
                            )
                        , itFromResult "should let an explicit empty consumptions list take precedence over the category"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                { emptyQuery
                                    | consumptions = Just []
                                    , product = Just charcuterie.id
                                }
                                    |> Component.getConsumptions requirements
                                    |> Expect.equal []
                            )
                        , it "should resolve no consumptions when product and query are unspecified" <|
                            (emptyQuery
                                |> Component.getConsumptions requirements
                                |> Expect.equal []
                            )
                        , itFromResult "should preserve explicit consumptions so deleting them all does not leverage category defaults"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.removeConsumption requirements 0
                                    |> Expect.all
                                        [ .consumptions >> Expect.equal (Just [])
                                        , Component.getConsumptions requirements >> Expect.equal []
                                        ]
                            )
                        , itFromResult2 "should preserve category consumptions when adding one"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Cuisson au four")
                            (\charcuterie ovenCooking ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.addConsumption requirements ovenCooking
                                    |> Component.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal (List.map .processId charcuterie.consumptions ++ [ ovenCooking.id ])
                            )
                        , itFromResult2 "should not update the amount of a productmassdependent consumption"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Réfrigération")
                            (\charcuterie refrigeration ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.updateConsumptionAmount requirements 0 (Amount.fromFloat 3)
                                    |> .consumptions
                                    |> Expect.equal (Just [ Component.consumption Nothing refrigeration.id ])
                            )
                        , itFromResult "should update a non-productmassdependent consumption amount"
                            (findProcessByLabel requirements "Sachet en plastique (PE) flow pack et étui carton pour pizza, réfrigérée - 380g")
                            (\packaging ->
                                { emptyQuery
                                    | consumptions = Just [ Component.consumption (Just (Amount.fromFloat 1)) packaging.id ]
                                }
                                    |> Component.updateConsumptionAmount requirements 0 (Amount.fromFloat 3)
                                    |> .consumptions
                                    |> Expect.equal (Just [ Component.consumption (Just (Amount.fromFloat 3)) packaging.id ])
                            )
                        , itFromResult2 "should apply category default assembly operations when selecting a product"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProcessByLabel requirements "Assemblage")
                            (\categoryProduct assemblage ->
                                emptyQuery
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> Component.getAssemblyOperations requirements
                                    |> Expect.equal [ assemblage.id ]
                            )
                        , itFromResult2 "should replace resolved assembly operations when selecting another product category"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\bikes charcuterie ->
                                emptyQuery
                                    |> Component.updateProduct (Just bikes)
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Expect.all
                                        [ .assembly >> .operations >> Expect.equal Nothing
                                        , Component.getAssemblyOperations requirements >> Expect.equal []
                                        ]
                            )
                        , itFromResult "should not reset explicit assembly operations when re-selecting the same product"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> (\({ assembly } as query) ->
                                            { query | assembly = { assembly | operations = Just [] } }
                                       )
                                    |> Component.updateProduct (Just categoryProduct)
                                    |> .assembly
                                    |> .operations
                                    |> Expect.equal (Just [])
                            )
                        , itFromResult2 "should let an explicit assembly operations list take precedence over the category"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProcessByLabel requirements "Assemblage - calcul réglementaire Score Environnemental VE")
                            (\bikes regulatoryAssemblage ->
                                { emptyQuery
                                    | assembly = { emptyAssembly | operations = Just [ regulatoryAssemblage.id ] }
                                    , product = Just bikes.id
                                }
                                    |> Component.getAssemblyOperations requirements
                                    |> Expect.equal [ regulatoryAssemblage.id ]
                            )
                        , itFromResult "should let an explicit empty assembly operations list take precedence over the category"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (\bikes ->
                                { emptyQuery
                                    | assembly = { emptyAssembly | operations = Just [] }
                                    , product = Just bikes.id
                                }
                                    |> Component.getAssemblyOperations requirements
                                    |> Expect.equal []
                            )
                        , it "should resolve no assembly operations when product and query are unspecified" <|
                            (emptyQuery
                                |> Component.getAssemblyOperations requirements
                                |> Expect.equal []
                            )
                        , itFromResult "should preserve explicit assembly operations so deleting them all does not leverage category defaults"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (\bikes ->
                                emptyQuery
                                    |> Component.updateProduct (Just bikes)
                                    |> Component.removeAssemblyOperation requirements 0
                                    |> Expect.all
                                        [ .assembly >> .operations >> Expect.equal (Just [])
                                        , Component.getAssemblyOperations requirements >> Expect.equal []
                                        ]
                            )
                        , itFromResult2 "should preserve category assembly operations when adding one"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProcessByLabel requirements "Assemblage - calcul réglementaire Score Environnemental VE")
                            (\bikes regulatoryAssemblage ->
                                emptyQuery
                                    |> Component.updateProduct (Just bikes)
                                    |> Component.addAssemblyOperation requirements regulatoryAssemblage
                                    |> Component.getAssemblyOperations requirements
                                    |> Expect.equal (bikes.assembly ++ [ regulatoryAssemblage.id ])
                            )
                        , itFromResult "should use product category cooling when the query doesn't set it"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.getTransportCooling requirements
                                    |> Expect.equal True
                            )
                        , itFromResult "should let an explicit cooling value have precedence over product category defaults"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.setTransportCooling False
                                    |> Component.getTransportCooling requirements
                                    |> Expect.equal False
                            )
                        , itFromResult "should disable product category cooling when the query doesn't set it"
                            (findProductCategoryByLabel requirements "Céréales brutes")
                            (\cereals ->
                                emptyQuery
                                    |> Component.updateProduct (Just cereals)
                                    |> Component.getTransportCooling requirements
                                    |> Expect.equal False
                            )
                        , itFromResult "should resolve product category distribution when the query doesn't set it"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                    |> Expect.equal charcuterie.distribution
                            )
                        , itFromResult2 "should let explicit distribution taking precedence over product category value"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProductCategoryByLabel requirements "Produits congelés")
                            (\charcuterie frozen ->
                                emptyQuery
                                    |> Component.updateProduct (Just charcuterie)
                                    |> Component.updateDistribution frozen.distribution
                                    |> Component.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                    |> Expect.equal frozen.distribution
                            )
                        , it "should reject a query carrying an unknown product id" <|
                            (Product.idFromString nonExistentUuid
                                |> Result.andThen
                                    (\id ->
                                        { emptyQuery | product = Just id }
                                            |> Component.validateQuery requirements
                                    )
                                |> expectResultErrorContains "Catégorie de produit introuvable"
                            )
                        , it "should reject a query with an invalid product uuid" <|
                            ("""{"components":[],"product":"not-a-uuid"}"""
                                |> decodeJson (Component.decodeQuery db.processes)
                                |> Expect.err
                            )
                        , it "should fall back to the sectored default distribution process when product is unset" <|
                            (emptyQuery
                                |> Component.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                |> Expect.equal
                                    (requirements.config.distribution.defaultProcess
                                        |> Sector.dictGetMaybe (Sector.Generic Sector.Food2)
                                        |> Maybe.map .id
                                    )
                            )
                        , it "should not fall back to a sectored default distribution process from another sector" <|
                            (emptyQuery
                                |> Component.getDistributionProcessId requirements
                                |> Expect.equal Nothing
                            )
                        ]
                    ]
                )
            ]


unitMassTestSuite : Requirements db -> { a | wood : Result String Process } -> List Test
unitMassTestSuite requirements fixtures =
    let
        -- Fixtures
        -- 1kg of wood, sawed with 50% waste
        sawedWood =
            """{ "quantity": 1,
                     "elements": [
                       { "amount": 1,
                         "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                         "transforms": ["c172d131-b5d1-5d9b-822b-5762afb91c66"]
                       }
                     ]
                   }"""
                |> decodeJson Component.decodeItem

        -- 1kg of steel with its unit mass overridden to 0.247kg
        steelWithCustomUnitMass =
            """{ "quantity": 1,
                     "unitMass": 0.247,
                     "elements": [
                       { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" }
                     ]
                   }"""
                |> decodeJson Component.decodeItem

        -- Helpers
        applyToItem update item =
            update [ item ]
                |> Result.andThen (LE.getAt 0 >> Result.fromMaybe "element not found")

        updateFirstElementAmount amount =
            Amount.fromFloat amount
                |> Component.updateElementAmount requirements.db ( ( Component.emptyComponent, 0 ), 0 )
                |> applyToItem

        finalElementAmountFromFloat float item =
            Amount.fromFloat float
                |> Component.finalElementAmount requirements.db Component.emptyComponent item
                |> Result.map Amount.toFloat

        incomingAmount results =
            results
                |> Component.extractItems
                |> List.head
                |> Maybe.andThen
                    (Component.extractItems
                        >> LE.find (Component.extractStage >> (==) (Just Component.MaterialStage))
                    )
                |> Maybe.map (Component.extractAmount >> Amount.toFloat)
                |> Result.fromMaybe "missing incoming material amount"

        storedAmount item =
            case item.custom |> Maybe.map (.elements >> List.map (.amount >> Amount.toFloat)) of
                Just [ amount ] ->
                    Ok amount

                _ ->
                    Err "one stored amount was expected"

        computeItem =
            Component.computeItemResults requirements defaultTransportOptions []

        toComputedResults =
            decodeJsonThen Component.decodeItem computeItem

        twoKilogramElements maybeUnitMass quantity =
            let
                kilogramElement materialId =
                    Encode.object
                        [ ( "amount", Encode.float 1 )
                        , ( "material", Encode.string materialId )
                        ]
            in
            EU.optionalPropertiesObject
                [ ( "elements"
                  , Encode.list kilogramElement
                        [ -- Steel
                          "6527710e-2434-5347-9bef-2205e0aa4f66"

                        -- Plastic
                        , "59b42284-3e45-5343-8a20-1d7d66137461"
                        ]
                        |> Just
                  )
                , ( "quantity", Encode.int quantity |> Just )
                , ( "unitMass", maybeUnitMass |> Maybe.map Encode.float )
                ]
                |> Encode.encode 0
    in
    [ itFromResult2 "should scale element masses to unitMass without rewriting stored amounts"
        (twoKilogramElements Nothing 1 |> toComputedResults)
        (twoKilogramElements (Just 0.5) 1 |> toComputedResults)
        (\unscaled scaled ->
            let
                elementMasses results =
                    Component.extractItems results
                        |> List.map (Component.extractMass >> Mass.inKilograms)

                shares results =
                    Component.extractItems results
                        |> List.map
                            (\elementResults ->
                                Component.extractUnitMass results
                                    |> Component.elementMassShare (Component.extractMass elementResults)
                            )
            in
            expectAllSucceed
                [ Component.extractUnitMass scaled
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual 0.5
                , case elementMasses scaled of
                    [ first, second ] ->
                        expectAllSucceed
                            [ first |> expectFloatMostlyEqual 0.25
                            , second |> expectFloatMostlyEqual 0.25
                            ]

                    _ ->
                        Expect.fail "two element masses were expected"
                , shares scaled
                    |> Expect.equal [ Split.half, Split.half ]
                , Component.extractMass scaled
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual (Component.extractUnitMass scaled |> Mass.inKilograms)
                , extractEcsImpact scaled
                    |> expectFloatMostlyEqual (extractEcsImpact unscaled * 0.25)
                , twoKilogramElements (Just 0.5) 1
                    |> decodeJson Component.decodeItem
                    |> Result.map
                        (\item ->
                            ( item.unitMass |> Maybe.map Mass.inKilograms
                            , item.custom
                                |> Maybe.map (.elements >> List.map (.amount >> Amount.toFloat))
                            )
                        )
                    |> Expect.equal (Ok ( Just 0.5, Just [ 1, 1 ] ))
                ]
        )
    , itFromResult "should multiply total mass by quantity while keeping unitMass"
        (twoKilogramElements (Just 0.5) 2 |> toComputedResults)
        (\results ->
            expectAllSucceed
                [ Component.extractUnitMass results
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual 0.5
                , Component.extractMass results
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual 1
                ]
        )
    , itFromResult "should keep unit mass equal to the requested value when a transform wastes half the amount"
        ("""{ "quantity": 1,
                  "elements": [
                     { "amount": 1,
                       "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                       "transforms": ["c172d131-b5d1-5d9b-822b-5762afb91c66"]
                     }
                  ]
                }"""
            |> decodeJsonThen Component.decodeItem
                (\item ->
                    item
                        |> Component.computeItemResults requirements defaultTransportOptions []
                        |> Result.andThen
                            (\unscaled ->
                                let
                                    half =
                                        Mass.inKilograms (Component.extractMass unscaled) / 2
                                in
                                { item | unitMass = Just (Mass.kilograms half) }
                                    |> Component.computeItemResults requirements defaultTransportOptions []
                                    |> Result.map
                                        (\halved ->
                                            ( Mass.inKilograms (Component.extractMass unscaled)
                                            , Mass.inKilograms (Component.extractUnitMass halved)
                                            , Component.extractItems halved
                                                |> List.head
                                                |> Maybe.map (Component.extractAmount >> Amount.toFloat)
                                            )
                                        )
                            )
                )
        )
        (\( unscaledKg, halvedKg, maybeAmount ) ->
            expectAllSucceed
                [ halvedKg |> expectFloatMostlyEqual (unscaledKg / 2)
                , case maybeAmount of
                    Just amount ->
                        amount |> expectFloatMostlyEqual (halvedKg / unscaledKg)

                    Nothing ->
                        Expect.fail "missing element final amount"
                ]
        )
    , it "should reject a zero unitMass"
        ("""{"quantity": 1, "unitMass": 0}"""
            |> decodeJson Component.decodeItem
            |> expectResultErrorContains "strictement positive"
        )
    , it "should reject a negative unitMass"
        ("""{"quantity": 1, "unitMass": -1}"""
            |> decodeJson Component.decodeItem
            |> expectResultErrorContains "strictement positive"
        )
    , it "should fail to apply unitMass when element mass is zero"
        ("""{ "quantity": 1,
                  "unitMass": 1,
                  "elements": [
                    { "amount": 1, "material": "17431e06-2973-516e-b043-be9ad405e4fb" }
                  ]
                }"""
            |> decodeJsonThen Component.decodeItem
                (\item ->
                    case fixtures.wood of
                        Ok woodProcess ->
                            item
                                |> Component.computeItemResults
                                    (requirements
                                        |> updateRequirementsProcess woodProcess
                                            (\process -> { process | massPerUnit = Nothing })
                                    )
                                    defaultTransportOptions
                                    []

                        Err error ->
                            Err error
                )
            |> expectResultErrorContains "Impossible de spécifier la masse unitaire"
        )
    , itFromResult "should expose the final element amount scaled to unitMass"
        (steelWithCustomUnitMass |> Result.andThen (finalElementAmountFromFloat 1))
        (expectFloatMostlyEqual 0.247)
    , itFromResult "should keep the stored amount when unitMass is absent"
        (twoKilogramElements Nothing 1
            |> decodeJsonThen Component.decodeItem
                (\item ->
                    Amount.fromFloat 1
                        |> Component.finalElementAmount requirements.db Component.emptyComponent item
                )
        )
        (Amount.toFloat >> expectFloatMostlyEqual 1)
    , itFromResult "should expose the final element amount rather than the incoming material amount"
        (sawedWood
            |> Result.andThen
                (\item ->
                    -- half the unitMass
                    computeItem item
                        |> Result.map
                            (\results ->
                                { item
                                    | unitMass =
                                        Just <| Quantity.multiplyBy 0.5 (Component.extractUnitMass results)
                                }
                            )
                )
            |> Result.andThen
                (\halved ->
                    Result.map2 Tuple.pair
                        (finalElementAmountFromFloat 1 halved)
                        (computeItem halved |> Result.andThen incomingAmount)
                )
        )
        (\( amount, incoming ) ->
            -- sawing wastes 50%, so the incoming amount is twice the final one
            expectAllSucceed
                [ amount |> expectFloatMostlyEqual 0.5
                , incoming |> expectFloatMostlyEqual 1
                ]
        )
    , itFromResult "should restore a 1kg element amount, unit mass and incoming material when the final amount is edited back to 1"
        (steelWithCustomUnitMass
            |> Result.andThen (updateFirstElementAmount 1)
            |> Result.andThen
                (\updated ->
                    computeItem updated
                        |> Result.map (\results -> ( updated, results ))
                )
        )
        (\( updated, results ) ->
            expectAllSucceed
                [ updated.unitMass |> Expect.equal Nothing
                , storedAmount updated |> expectOk (expectFloatMostlyEqual 1)
                , Component.extractUnitMass results
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual 1
                , incomingAmount results |> expectOk (expectFloatMostlyEqual 1)
                ]
        )
    , itFromResult "should update final amounts and clear unitMass when an element amount changes"
        (twoKilogramElements (Just 0.5) 1
            |> decodeJsonThen Component.decodeItem
                (\item ->
                    item
                        |> updateFirstElementAmount 0.4
                        |> Result.andThen
                            (\updated ->
                                computeItem updated
                                    |> Result.map (\results -> ( updated, results ))
                            )
                )
        )
        (\( updated, results ) ->
            -- Unscaled mass is 1 + 1 = 2 kg, so the 0.5 kg override applies a ratio of 0.5 / 2 = 0.25;
            -- Edited amount replaces the first element (0.4 kg);
            -- The other element is rebased: 1 × 0.25 = 0.25 kg;
            -- With the override cleared, unit mass is 0.4 + 0.25 = 0.65 kg.
            expectAllSucceed
                [ updated.unitMass |> Expect.equal Nothing
                , case updated.custom |> Maybe.map (.elements >> List.map (.amount >> Amount.toFloat)) of
                    Just [ first, second ] ->
                        expectAllSucceed
                            [ first |> expectFloatMostlyEqual 0.4
                            , second |> expectFloatMostlyEqual 0.25
                            ]

                    _ ->
                        Expect.fail "two updated amounts were expected"
                , Component.extractUnitMass results
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual 0.65
                ]
        )
    , itFromResult "should keep unitMass and the summed mass when an element is added"
        (Process.idFromString "59b42284-3e45-5343-8a20-1d7d66137461"
            |> Result.andThen (\id -> Process.findById id requirements.db.processes)
            |> Result.andThen
                (\addedMaterial ->
                    """{ "quantity": 1,
                             "unitMass": 1,
                             "elements": [
                               { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" }
                             ]
                           }"""
                        |> decodeJsonThen Component.decodeItem
                            (\item ->
                                item
                                    |> applyToItem (Component.addElement ( Component.emptyComponent, 0 ) addedMaterial)
                                    |> Result.andThen
                                        (\withExtra ->
                                            computeItem withExtra
                                                |> Result.map (\results -> ( withExtra, results ))
                                        )
                            )
                )
        )
        (\( withExtra, results ) ->
            expectAllSucceed
                [ withExtra.unitMass
                    |> Maybe.map Mass.inKilograms
                    |> Expect.equal (Just 1)
                , Component.extractUnitMass results
                    |> Mass.inKilograms
                    |> expectFloatMostlyEqual 1
                , Component.extractItems results
                    |> List.map (Component.extractMass >> Mass.inKilograms)
                    |> List.sum
                    |> expectFloatMostlyEqual 1
                ]
        )
    , itFromResult "should omit unitMass when absent"
        ("""{"quantity": 1}"""
            |> decodeJsonThen Component.decodeItem
                (\item ->
                    Ok
                        ( item.unitMass
                        , Component.encodeItem item |> Encode.encode 0
                        )
                )
        )
        (\( unitMass, encoded ) ->
            expectAllSucceed
                [ unitMass |> Expect.equal Nothing
                , encoded |> String.contains "unitMass" |> Expect.equal False
                ]
        )
    , itFromResult "should encode unitMass in kilograms when set"
        ("""{"quantity": 1, "unitMass": 0.5}"""
            |> decodeJsonThen Component.decodeItem
                (Component.encodeItem >> Encode.encode 0 >> Ok)
        )
        (String.contains "\"unitMass\":0.5" >> Expect.equal True)
    ]


doubledQuantitiesExpectations : LifeCycle -> LifeCycle -> List Test
doubledQuantitiesExpectations base doubled =
    let
        expectDoubledImpacts a b =
            getEcsImpact b
                |> expectFloatMostlyEqual (getEcsImpact a * 2)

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


{-| A test uuid we're pretty sure that doesn't exist in our datasets
-}
nonExistentUuid : String
nonExistentUuid =
    "5fad4e70-5736-552d-a686-97e4fb627c37"


computeAssemblyEcsImpact : Requirements db -> String -> Result String Float
computeAssemblyEcsImpact requirements =
    decodeJsonThen (Component.decodeQuery requirements.db.processes) (Component.compute requirements)
        >> Result.map (.assembly >> Component.extractImpacts >> getEcsImpact)


computeItemsWithRequirements : Requirements db -> List Item -> Result String LifeCycle
computeItemsWithRequirements requirements items =
    emptyQuery
        |> Component.setQueryItems items
        |> Component.compute requirements


createTestRequirements : Db -> Result String (Requirements Db)
createTestRequirements db =
    TestUtils.componentConfig db
        |> Result.map
            (\config ->
                { config = config
                , db = db
                , sector = Sector.Generic Sector.Object
                }
            )


extractEcsImpact : Component.Results -> Float
extractEcsImpact =
    Component.extractImpacts >> getEcsImpact


extractComplementEcsImpact : Component.Results -> Float
extractComplementEcsImpact =
    Component.extractComplementsImpacts >> Complement.mergeComplementsResultsImpacts >> getEcsImpact


findComponentById : Db -> String -> Result String Component
findComponentById db rawId =
    db.components
        |> List.filter
            (\component ->
                component.id
                    |> Maybe.map Component.idToString
                    |> (==) (Just rawId)
            )
        |> List.head
        |> Result.fromMaybe ("Composant introuvable id=" ++ rawId)


findComponentByName : Requirements db -> String -> Result String Component
findComponentByName { db } name =
    db.components
        |> List.filter (.name >> (==) name)
        |> List.head
        |> Result.fromMaybe ("Composant introuvable name=" ++ name)


findProcessById : Db -> String -> Result String Process
findProcessById db =
    Process.idFromString
        >> Result.andThen (\id -> Process.findById id db.processes)


findProcessByLabel : Requirements db -> String -> Result String Process
findProcessByLabel { db } label =
    db.processes
        |> List.filter (Process.getDisplayName >> (==) label)
        |> List.head
        |> Result.fromMaybe ("Procédé introuvable label=" ++ label)


findProductCategoryByLabel : Requirements db -> String -> Result String ProductCategory
findProductCategoryByLabel { db } label =
    db.products
        |> List.filter (.label >> (==) label)
        |> List.head
        |> Result.fromMaybe ("Catégorie de produit introuvable label=" ++ label)


getEcsImpact : Impacts -> Float
getEcsImpact =
    ImpactSet.getImpact Definition.Ecs >> Impact.toFloat


decodeAndComputeQueryThen : Requirements db -> String -> Result String LifeCycle
decodeAndComputeQueryThen ({ db } as requirements) =
    decodeJsonThen
        (Component.decodeQuery db.processes)
        (Component.compute requirements)


decodeJson : Decoder a -> String -> Result String a
decodeJson decoder =
    Decode.decodeString decoder
        >> Result.mapError Decode.errorToString


decodeJsonThen : Decoder a -> (a -> Result String b) -> String -> Result String b
decodeJsonThen decoder fn =
    decodeJson decoder
        >> Result.andThen fn


elementTransformCountryAt : Int -> Int -> Int -> List Item -> Maybe CountryCode.Code
elementTransformCountryAt itemIndex elementIndex transformIndex items =
    items
        |> LE.getAt itemIndex
        |> Maybe.andThen .custom
        |> Maybe.andThen (.elements >> LE.getAt elementIndex)
        |> Maybe.andThen (.transforms >> LE.getAt transformIndex)
        |> Maybe.andThen .country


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


updateRequirementsProcess : Process -> (Process -> Process) -> Requirements db -> Requirements db
updateRequirementsProcess { id } fn ({ db } as requirements) =
    { requirements
        | db = { db | processes = db.processes |> LE.updateIf (.id >> (==) id) fn }
    }


chair : Result String (List Item)
chair =
    decodeJson (Decode.list Component.decodeItem) <|
        """ [ { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 4 }
            , { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }
            , { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
            ]
        """
