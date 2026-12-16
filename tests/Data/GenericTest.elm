module Data.GenericTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Generic as Generic
import Data.Generic.Amount as Amount
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.Config as Config
import Data.Generic.Item as Item
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Query as Query
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Sector as Sector
import Data.Split as Split
import Dict.Any as AnyDict
import Expect
import GenericTestUtils as GTU
import List.Extra as LE
import Mass
import Quantity
import Test exposing (..)
import TestUtils
    exposing
        ( db
        , expectAllSucceed
        )


suite : Test
suite =
    let
        requirements =
            GTU.createTestRequirements db

        mashedTomato =
            findComponentByName requirements "Purée de tomate FR"
                |> TestUtils.orCrash "mashedTomato"
    in
    describe "Data.Generic"
        [ describe "applyDefaultOrigins"
            [ describe "process default origin handling"
                [ test "should pick the material process default origin" <|
                    \() ->
                        mashedTomato.elements
                            |> List.head
                            |> Maybe.map (.material >> .country)
                            |> Expect.equal (Just (Just CountryCode.france))
                , test "should leave a transform without a default origin unset" <|
                    \() ->
                        mashedTomato.elements
                            |> List.head
                            |> Maybe.andThen (.transforms >> List.head)
                            |> Maybe.map .country
                            |> Expect.equal (Just Nothing)
                , test "should expose that origin once the component is expanded" <|
                    \() ->
                        Component.expandElements requirements.db mashedTomato.elements
                            |> TestUtils.expectOk
                                (List.head
                                    >> Maybe.andThen (.material >> .country)
                                    >> Maybe.map (\country -> ( country.code, country.name ))
                                    >> Expect.equal (Just ( CountryCode.france, "France" ))
                                )
                , test "should include that origin in the component score" <|
                    \() ->
                        Result.map2 Tuple.pair
                            (mashedTomato
                                |> LifeCycle.computeImpacts requirements Query.defaultTransportOptions
                                |> Result.map GTU.extractEcsImpact
                            )
                            ({ mashedTomato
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
                                |> LifeCycle.computeImpacts requirements Query.defaultTransportOptions
                                |> Result.map GTU.extractEcsImpact
                            )
                            |> TestUtils.expectOk
                                (\( withDefaultOrigin, withoutOrigin ) ->
                                    withoutOrigin
                                        |> Expect.greaterThan withDefaultOrigin
                                )
                ]
            , let
                fixture () =
                    TestUtils.orCrash "fixture" <|
                        Result.map2
                            (\tomato cooking ->
                                { comment = Nothing
                                , elements =
                                    [ { amount = Amount.fromFloat 1
                                      , material = Component.nonLocalizedProcess tomato.id
                                      , transforms = [ Component.nonLocalizedProcess cooking.id ]
                                      }
                                    , { amount = Amount.fromFloat 1
                                      , material =
                                            { country = Just (CountryCode.fromString "CN")
                                            , id = tomato.id
                                            }
                                      , transforms =
                                            [ { country = Just (CountryCode.fromString "DE")
                                              , id = cooking.id
                                              }
                                            ]
                                      }
                                    , { amount = Amount.fromFloat 1
                                      , material = Component.nonLocalizedProcess cooking.id
                                      , transforms =
                                            [ Component.nonLocalizedProcess (GTU.nonExistentProcessId ()) ]
                                      }
                                    ]
                                , id = Nothing
                                , name = "fixture"
                                , published = True
                                , sectors = [ Sector.Generic Sector.Food2 ]
                                }
                            )
                            (GTU.findProcessByLabel requirements "Tomate FR")
                            (GTU.findProcessByLabel requirements "Cuisson des fruits et légumes frais")

                countryAt elementIndex selector =
                    fixture ()
                        |> Component.applyDefaultOrigins requirements.db.processes
                        |> .elements
                        |> LE.getAt elementIndex
                        |> Maybe.andThen selector
              in
              describe "explicit countries and missing defaults"
                [ test "should copy a default origin onto an unset material" <|
                    \() ->
                        countryAt 0 (.material >> .country)
                            |> Expect.equal (Just CountryCode.france)
                , test "should keep an explicit material country" <|
                    \() ->
                        countryAt 1 (.material >> .country)
                            |> Expect.equal (Just (CountryCode.fromString "CN"))
                , test "should keep an explicit transform country" <|
                    \() ->
                        countryAt 1 (.transforms >> List.head >> Maybe.andThen .country)
                            |> Expect.equal (Just (CountryCode.fromString "DE"))
                , test "should leave a process with no default origin unset" <|
                    \() ->
                        countryAt 0 (.transforms >> List.head >> Maybe.map .country)
                            |> Expect.equal (Just Nothing)
                , test "should leave an unknown process id unset" <|
                    \() ->
                        countryAt 2 (.transforms >> List.head >> Maybe.map .country)
                            |> Expect.equal (Just Nothing)
                ]
            ]
        , describe "elementMassShare"
            [ test "should be 50% when element mass is half of unit mass" <|
                \() ->
                    Component.elementMassShare (Mass.kilograms 1) (Mass.kilograms 2)
                        |> Expect.equal Split.half
            , test "should be 0 when unit mass is 0" <|
                \() ->
                    Component.elementMassShare (Mass.kilograms 1) Quantity.zero
                        |> Expect.equal Split.zero
            , test "should be 0 when element mass is 0" <|
                \() ->
                    Component.elementMassShare Quantity.zero (Mass.kilograms 2)
                        |> Expect.equal Split.zero
            , test "should be 100% when element mass equals unit mass" <|
                \() ->
                    Component.elementMassShare (Mass.kilograms 2) (Mass.kilograms 2)
                        |> Expect.equal Split.full
            ]
        , describe "getDocLink"
            [ test "should retrieve a sectored documentation link" <|
                \() ->
                    "assembly"
                        |> Config.getDocLink requirements.config (Sector.Generic Sector.Veli)
                        |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/vehicules/cycle-de-vie/assemblage")
            , test "should fallback to a default documentation link when no sectored link exists" <|
                \() ->
                    "assembly"
                        |> Config.getDocLink requirements.config (Sector.Generic Sector.Object)
                        |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/methodes-transverses/assemblage")
            , test "should retrieve Nothing when no doc link exists" <|
                \() ->
                    "invalid"
                        |> Config.getDocLink requirements.config (Sector.Generic Sector.Object)
                        |> Expect.equal Nothing
            ]
        , describe "toStagesImpacts" <|
            toStagesImpactsTests requirements
        ]


toStagesImpactsTests : Requirements Db -> List Test
toStagesImpactsTests requirements =
    let
        cottonId =
            "62a4d6fb-3276-4ba5-93a3-889ecd3bff84"

        cotton =
            GTU.findProcessByUuidString requirements cottonId
                |> TestUtils.orCrash "cotton"

        cottonEcs =
            cotton.impacts
                |> ImpactSet.getImpact Definition.Ecs

        createCottonQuery quantity sector =
            Query.empty
                |> Query.setItems
                    [ { custom =
                            Just
                                { elements =
                                    [ { amount = Amount.fromFloat 1
                                      , material = Component.nonLocalizedProcess cotton.id
                                      , transforms = []
                                      }
                                    ]
                                , name = Nothing
                                }
                      , id = Nothing
                      , quantity = Item.quantityFromInt quantity
                      , unitMass = Nothing
                      }
                    ]
                |> Generic.compute { requirements | sector = Sector.Generic sector }

        ecsMaterials lifeCycle =
            (Generic.toStagesImpacts Definition.Ecs lifeCycle).materials

        stageEcs maybeImpacts =
            Maybe.map (ImpactSet.getImpact Definition.Ecs) maybeImpacts

        withMicrofibers =
            Quantity.plus (Impact.fromFloat 42)
    in
    [ test "should include microfibers in the material score" <|
        \() ->
            createCottonQuery 1 Sector.Apparel
                |> TestUtils.expectOk
                    (\lifeCycle ->
                        let
                            stages =
                                LifeCycle.stagesImpacts lifeCycle
                        in
                        expectAllSucceed
                            [ ecsMaterials lifeCycle
                                |> Expect.equal (Just (withMicrofibers cottonEcs))
                            , stageEcs stages.materials
                                |> Expect.equal (Just cottonEcs)
                            ]
                    )
    , test "should scale the material score and its microfibers with item quantity" <|
        \() ->
            createCottonQuery 2 Sector.Apparel
                |> TestUtils.expectOk
                    (\lifeCycle ->
                        let
                            stages =
                                LifeCycle.stagesImpacts lifeCycle
                        in
                        expectAllSucceed
                            [ ecsMaterials lifeCycle
                                |> Expect.equal (Just (withMicrofibers cottonEcs |> Quantity.multiplyBy 2))
                            , stageEcs stages.materials
                                |> Expect.equal (Just (cottonEcs |> Quantity.multiplyBy 2))
                            ]
                    )
    , let
        knitting =
            GTU.findProcessByLabel requirements "Tricotage circulaire"
                |> TestUtils.orCrash "knitting"

        cottonKnitItem quantity =
            { custom =
                Just
                    { elements =
                        [ { amount = Amount.fromFloat 1
                          , material = Component.nonLocalizedProcess cotton.id
                          , transforms = [ Component.nonLocalizedProcess knitting.id ]
                          }
                        ]
                    , name = Nothing
                    }
            , id = Nothing
            , quantity = Item.quantityFromInt quantity
            , unitMass = Nothing
            }

        computeItems quantities =
            Query.empty
                |> Query.setItems (List.map cottonKnitItem quantities)
                |> Generic.compute { requirements | sector = Sector.Generic Sector.Apparel }

        scaledStageEcs pick lifeCycle =
            lifeCycle
                |> LifeCycle.stagesImpacts
                |> pick
                |> Maybe.map (ImpactSet.getImpact Definition.Ecs)

        materialKilograms lifeCycle =
            lifeCycle.production
                |> Results.getMaterialDistribution
                |> AnyDict.values
                |> Quantity.sum
                |> Mass.inKilograms

        ecsAboveZero pick lifeCycle =
            scaledStageEcs pick lifeCycle
                |> Maybe.map Impact.toFloat
                |> Maybe.withDefault 0
                |> Expect.greaterThan 0

        expectOne check =
            computeItems [ 1 ]
                |> TestUtils.expectOk check

        expectOneAndMixed check =
            Result.map2 Tuple.pair
                (computeItems [ 1 ])
                (computeItems [ 1, 2 ])
                |> TestUtils.expectOk check
      in
      describe "distinct item quantities"
        [ test "should give a single item a material score" <|
            \() ->
                expectOne (ecsAboveZero .materials)
        , test "should give a single item a transform score" <|
            \() ->
                expectOne (ecsAboveZero .transform)
        , test "should scale the material score by each item quantity" <|
            \() ->
                expectOneAndMixed
                    (\( one, mixed ) ->
                        scaledStageEcs .materials mixed
                            |> Expect.equal (scaledStageEcs .materials one |> Maybe.map (Quantity.multiplyBy 3))
                    )
        , test "should scale the transform score by each item quantity" <|
            \() ->
                expectOneAndMixed
                    (\( one, mixed ) ->
                        scaledStageEcs .transform mixed
                            |> Expect.equal (scaledStageEcs .transform one |> Maybe.map (Quantity.multiplyBy 3))
                    )
        , test "should give a single item a material mass" <|
            \() ->
                expectOne
                    (\one ->
                        materialKilograms one
                            |> Expect.greaterThan 0
                    )
        , test "should scale the material mass by each item quantity" <|
            \() ->
                expectOneAndMixed
                    (\( one, mixed ) ->
                        materialKilograms mixed
                            |> TestUtils.expectFloatMostlyEqual (materialKilograms one * 3)
                    )
        ]
    , test "should leave physical impacts free of microfibers" <|
        \() ->
            Result.map2 Tuple.pair
                (createCottonQuery 1 Sector.Apparel)
                (createCottonQuery 2 Sector.Apparel)
                |> TestUtils.expectOk
                    (\( one, two ) ->
                        let
                            cchMaterials lifeCycle =
                                (Generic.toStagesImpacts Definition.Cch lifeCycle).materials

                            stageCch lifeCycle =
                                (LifeCycle.stagesImpacts lifeCycle).materials
                                    |> Maybe.map (ImpactSet.getImpact Definition.Cch)
                        in
                        expectAllSucceed
                            [ cchMaterials one |> Expect.equal (stageCch one)
                            , cchMaterials two |> Expect.equal (stageCch two)
                            , cchMaterials two
                                |> Expect.equal (cchMaterials one |> Maybe.map (Quantity.multiplyBy 2))
                            ]
                    )
    , test "should leave the material score unchanged when microfibers are disabled" <|
        \() ->
            Result.map2 Tuple.pair
                (createCottonQuery 1 Sector.Object)
                (createCottonQuery 2 Sector.Object)
                |> TestUtils.expectOk
                    (\( one, two ) ->
                        expectAllSucceed
                            [ ecsMaterials one |> Expect.equal (Just cottonEcs)
                            , ecsMaterials two |> Expect.equal (Just (cottonEcs |> Quantity.multiplyBy 2))
                            ]
                    )
    ]



-- Helpers


findComponentByName : Requirements db -> String -> Result String Component
findComponentByName { db } name =
    db.components
        |> List.filter (.name >> (==) name)
        |> List.head
        |> Result.fromMaybe ("Composant introuvable name=" ++ name)
