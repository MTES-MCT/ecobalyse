module Data.ImpactSetTest exposing (..)

import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Split as Split
import Expect
import Mass
import Quantity
import Test exposing (..)
import TestUtils exposing (suiteWithDb)


suite : Test
suite =
    suiteWithDb "Data.ImpactSet"
        (\db ->
            let
                defaultImpacts =
                    ImpactSet.empty

                expectScoreEquals expectedValue testValue =
                    testValue
                        |> Impact.toFloat
                        |> Expect.within (Expect.Absolute 0.01) expectedValue
            in
            [ describe "update"
                [ test "should map impacts" <|
                    \() ->
                        defaultImpacts
                            |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 1)
                            |> ImpactSet.mapImpacts (\_ -> Quantity.multiplyBy 2)
                            |> ImpactSet.getImpact Definition.Cch
                            |> Expect.equal (Impact.fromFloat 2)
                ]
            , describe "per100grams"
                [ test "should compute impacts per 100g of product" <|
                    \() ->
                        defaultImpacts
                            |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 1)
                            |> ImpactSet.per100grams (Mass.kilograms 2)
                            |> ImpactSet.getImpact Definition.Cch
                            |> Expect.equal (Impact.fromFloat 0.05)
                ]
            , describe "perKg"
                [ test "should compute impacts per kg of product" <|
                    \() ->
                        defaultImpacts
                            |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 1)
                            |> ImpactSet.perKg (Mass.kilograms 2)
                            |> ImpactSet.getImpact Definition.Cch
                            |> Expect.equal (Impact.fromFloat 0.5)
                ]
            , describe "sumImpacts"
                [ test "should sum an empty impacts list" <|
                    \() ->
                        []
                            |> ImpactSet.sumImpacts
                            |> Expect.equal defaultImpacts
                , test "should sum a non-empty impacts list" <|
                    \() ->
                        [ defaultImpacts |> ImpactSet.mapImpacts (\_ _ -> Impact.fromFloat 1)
                        , defaultImpacts |> ImpactSet.mapImpacts (\_ _ -> Impact.fromFloat 2)
                        ]
                            |> ImpactSet.sumImpacts
                            |> Expect.equal (defaultImpacts |> ImpactSet.mapImpacts (\_ _ -> Impact.fromFloat 3))
                ]
            , describe "updateImpact"
                [ test "should update a given impact" <|
                    \() ->
                        defaultImpacts
                            |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 9)
                            |> ImpactSet.getImpact Definition.Cch
                            |> Expect.equal (Impact.fromFloat 9)
                ]
            , let
                impacts =
                    defaultImpacts
                        |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 1)
                        |> ImpactSet.update db.definitions Definition.Fwe (Impact.fromFloat 1)
              in
              describe "updateAggregatedScores"
                [ test "should update EcoScore" <|
                    \() ->
                        impacts
                            |> ImpactSet.getImpact Definition.Ecs
                            |> expectScoreEquals 13843.73355346908
                ]
            , describe "total weighting for impacts' ecoscoreData"
                [ test "should be 1" <|
                    \() ->
                        Definition.trigrams
                            |> List.map (\trigram -> Definition.get trigram db.definitions)
                            |> List.filterMap .ecoscoreData
                            |> List.map .weighting
                            |> List.map Split.toFloat
                            |> List.sum
                            |> Expect.within (Expect.Absolute 0.01) 1
                ]
            ]
        )
