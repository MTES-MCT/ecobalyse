module Data.Textile.SimulatorTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Split as Split
import Data.Textile.Economics as Economics
import Data.Textile.LifeCycle as LifeCycle
import Data.Textile.Query as Query exposing (Query)
import Data.Textile.Simulator as Simulator exposing (Simulator)
import Data.Textile.Stage.Label as Label
import Data.Unit as Unit
import Expect exposing (Expectation)
import Json.Decode as Decode
import Test exposing (..)
import TestUtils exposing (componentConfig, suiteFromResult, suiteWithDb, tShirtCotonFrance)


getImpact : Db -> Definition.Trigram -> Query -> Result String Float
getImpact db trigram query =
    componentConfig db
        |> Result.andThen
            (\config ->
                query
                    |> Simulator.compute db config
                    |> Result.map
                        (.impacts
                            >> ImpactSet.getImpact trigram
                            >> Impact.toFloat
                        )
            )


expectImpact : Db -> Definition.Trigram -> Float -> Query -> Expectation
expectImpact db trigram value query =
    case getImpact db trigram query of
        Ok result ->
            result
                |> Expect.within (Expect.Absolute 0.01) value

        Err error ->
            Expect.fail error


ecs : Definition.Trigram
ecs =
    Definition.Ecs


computeWithDefaultComponentConfig : Db -> Query -> Result String Simulator
computeWithDefaultComponentConfig db query =
    componentConfig db
        |> Result.andThen (\config -> query |> Simulator.compute db config)


suite : Test
suite =
    suiteWithDb "Data.Textile.Simulator"
        (\db ->
            [ describe "Simulator.compute"
                [ suiteFromResult "should compute a simulation ecs impact"
                    tShirtCotonFrance
                    (\query ->
                        [ test "compute a simulation ecs impact" <|
                            \() ->
                                { query
                                    | countrySpinning = Nothing
                                }
                                    |> expectImpact db ecs 1290.38
                        ]
                    )
                , describe "disabled stages"
                    [ suiteFromResult "should be handled from passed query"
                        tShirtCotonFrance
                        (\query ->
                            [ test "be handled from passed query" <|
                                \() ->
                                    { query | disabledStages = [ Label.Ennobling ] }
                                        |> computeWithDefaultComponentConfig db
                                        |> Result.map (.lifeCycle >> LifeCycle.getStageProp Label.Ennobling .enabled True)
                                        |> Expect.equal (Ok False)
                            ]
                        )
                    , suiteFromResult "should handle disabled stages"
                        tShirtCotonFrance
                        (\query ->
                            [ test "handle disabled stages" <|
                                \() ->
                                    case
                                        ( getImpact db ecs query
                                        , getImpact db ecs { query | disabledStages = [ Label.Ennobling ] }
                                        )
                                    of
                                        ( Ok full, Ok partial ) ->
                                            full |> Expect.greaterThan partial

                                        _ ->
                                            Expect.fail "bogus simulator results"
                            ]
                        )
                    , suiteFromResult "should allow disabling stages"
                        tShirtCotonFrance
                        (\query ->
                            [ test "allow disabling stages" <|
                                \() ->
                                    case
                                        ( getImpact db ecs query
                                        , getImpact db ecs { query | disabledStages = [ Label.Ennobling ] }
                                        )
                                    of
                                        ( Ok full, Ok partial ) ->
                                            full |> Expect.greaterThan partial

                                        _ ->
                                            Expect.fail "bogus simulator results"
                            ]
                        )
                    ]
                ]
            , describe "compute holistic durability"
                [ suiteFromResult "should have default durability"
                    tShirtCotonFrance
                    (\query ->
                        [ test "have default durability" <|
                            \() ->
                                query
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map .durability
                                    |> Expect.equal (Ok { physical = Unit.physicalDurability 1.45, nonPhysical = Unit.nonPhysicalDurability 0.67 })
                        ]
                    )
                , test "take the min of the two durabilities" <|
                    \() ->
                        { physical = Unit.physicalDurability 1.45, nonPhysical = Unit.nonPhysicalDurability 0.67 }
                            |> Unit.floatDurabilityFromHolistic
                            |> Expect.within (Expect.Absolute 0.001) 0.67
                , suiteFromResult "should take into account when non physical durability changes"
                    tShirtCotonFrance
                    (\query ->
                        let
                            tShirtCotonWithSmallerPhysicalDurability =
                                { query
                                    | numberOfReferences = Just 10
                                    , price = Just <| Economics.priceFromFloat 100
                                    , physicalDurability = Just <| Unit.physicalDurability 1
                                }
                        in
                        [ test "take into account when non physical durability changes" <|
                            \() ->
                                tShirtCotonWithSmallerPhysicalDurability
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map .durability
                                    |> Expect.equal (Ok { physical = Unit.physicalDurability 1, nonPhysical = Unit.nonPhysicalDurability 1.32 })
                        , test "return non physical durability if it is the smallest" <|
                            \() ->
                                tShirtCotonWithSmallerPhysicalDurability
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map (.durability >> Unit.floatDurabilityFromHolistic)
                                    |> Expect.equal (Ok 1)
                        ]
                    )
                ]
            , describe "compute airTransportRatio"
                [ suiteFromResult "should be zero for products from Europe or Turkey"
                    tShirtCotonFrance
                    (\query ->
                        [ test "be zero for products from Europe or Turkey" <|
                            \() ->
                                query
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map (.lifeCycle >> LifeCycle.getStageProp Label.Making .airTransportRatio Split.half)
                                    |> Expect.equal (Ok Split.zero)
                        ]
                    )
                , suiteFromResult "should be full for products not coming from Europe or Turkey"
                    tShirtCotonFrance
                    (\query ->
                        [ test "be full for products not coming from Europe or Turkey" <|
                            \() ->
                                { query | countryMaking = Just CountryCode.china }
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map (.lifeCycle >> LifeCycle.getStageProp Label.Making .airTransportRatio Split.half)
                                    |> Expect.equal (Ok Split.full)
                        ]
                    )
                , suiteFromResult "should be 0.33 for products not coming from Europe or Turkey but with a durability >= 1"
                    tShirtCotonFrance
                    (\query ->
                        let
                            tShirtCotonWithSmallerPhysicalDurabilityCn =
                                { query
                                    | numberOfReferences = Just 10
                                    , price = Just <| Economics.priceFromFloat 100
                                    , physicalDurability = Just <| Unit.physicalDurability 1.1
                                    , countryMaking = Just CountryCode.china
                                }
                        in
                        [ test "be 0.33 for products not coming from Europe or Turkey but with a durability >= 1" <|
                            \() ->
                                tShirtCotonWithSmallerPhysicalDurabilityCn
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map (.lifeCycle >> LifeCycle.getStageProp Label.Making .airTransportRatio Split.half)
                                    |> Expect.equal (Ok Split.third)
                        ]
                    )
                , suiteFromResult "should keep the user provided value"
                    tShirtCotonFrance
                    (\query ->
                        [ test "keep the user provided value" <|
                            \() ->
                                { query
                                    | countryMaking = Just CountryCode.china
                                    , airTransportRatio = Just Split.two
                                }
                                    |> computeWithDefaultComponentConfig db
                                    |> Result.map (.lifeCycle >> LifeCycle.getStageProp Label.Making .airTransportRatio Split.half)
                                    |> Expect.equal (Ok Split.two)
                        ]
                    )
                ]
            , describe "getTotalImpactsWithoutComplements"
                [ suiteFromResult "should compute total impacts without complements"
                    tShirtCotonFrance
                    (\query ->
                        [ test "compute total impacts without complements" <|
                            \() ->
                                componentConfig db
                                    |> Result.andThen
                                        (\config ->
                                            query |> Simulator.compute db config
                                        )
                                    |> Result.map
                                        (Simulator.getTotalImpactsWithoutComplements
                                            >> ImpactSet.getImpact Definition.Ecs
                                            >> Impact.toFloat
                                        )
                                    |> Result.withDefault 0
                                    |> Expect.greaterThan 0
                        ]
                    )
                ]
            , describe "Simulator.getTotalImpactsWithoutDurability" <|
                let
                    testCalc expectation jsonQuery =
                        case
                            jsonQuery
                                |> Decode.decodeString Query.decode
                                |> Result.mapError Decode.errorToString
                                |> Result.andThen (computeWithDefaultComponentConfig db)
                                |> Result.map
                                    (\simulator ->
                                        ( simulator.impacts |> ImpactSet.getImpact Definition.Ecs |> Impact.toFloat
                                        , Simulator.getTotalImpactsWithoutDurability simulator |> ImpactSet.getImpact Definition.Ecs |> Impact.toFloat
                                        )
                                    )
                        of
                            Err err ->
                                Expect.fail err

                            Ok ( withDurability, withoutDurability ) ->
                                expectation (Expect.Absolute 0.001) withDurability withoutDurability
                in
                [ -- This example gives a durability index different from 1, ecoscores should differ
                  test "compute impacts without durability when durability isn't 1" <|
                    \() ->
                        """ {
                          "business": "small-business",
                          "countrySpinning": "MA",
                          "mass": 0.3,
                          "materials": [
                              {
                                  "id": "1fc3e17d-5661-429d-a150-7986eae16d9d",
                                  "share": 1
                              }
                          ],
                          "numberOfReferences": 10000000,
                          "physicalDurability": 1,
                          "price": 2,
                          "product": "pull",
                          "trims": [],
                          "upcycled": false
                      }
                    """
                            |> testCalc Expect.notWithin
                , -- This example gives a durability index of 1, so ecoscores with and without
                  -- durability should be strictly equivalent
                  test "compute impacts without durability when durability is 1" <|
                    \() ->
                        """ {
                          "business": "small-business",
                          "countrySpinning": "MA",
                          "mass": 0.3,
                          "materials": [
                              {
                                  "id": "1fc3e17d-5661-429d-a150-7986eae16d9d",
                                  "share": 1
                              }
                          ],
                          "numberOfReferences": 10054,
                          "physicalDurability": 1,
                          "price": 37,
                          "product": "pull",
                          "trims": [
                              {
                                  "id": "0c903fc7-279b-4375-8cfa-ca8133b8e973",
                                  "quantity": 10
                              }
                          ],
                          "upcycled": false
                      }
                    """
                            |> testCalc Expect.within
                ]
            ]
        )
