module Data.Textile.LifeCycleTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Textile.Inputs as Inputs
import Data.Textile.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Textile.Query exposing (Query)
import Data.Textile.Stage.Label as Label exposing (Label)
import Expect
import Json.Decode as Decode
import Length
import Test exposing (..)
import TestUtils
    exposing
        ( suiteFromResult
        , suiteWithDb
        , tShirtCotonFrance
        )


encodedStageLabels : Db -> Query -> Result String (List String)
encodedStageLabels db =
    Inputs.fromQuery db
        >> Result.andThen
            (\inputs ->
                inputs
                    |> LifeCycle.init db
                    |> LifeCycle.encode inputs
                    |> Decode.decodeValue (Decode.list (Decode.field "label" Decode.string))
                    |> Result.mapError Decode.errorToString
            )


lifeCycleToTransports : Db -> Query -> LifeCycle -> Result String LifeCycle
lifeCycleToTransports db query lifeCycle =
    query
        |> Inputs.fromQuery db
        |> Result.map
            (\materials ->
                LifeCycle.computeStagesTransport db materials lifeCycle
            )


suite : Test
suite =
    suiteWithDb "Data.LifeCycle"
        (\db ->
            [ describe "computeTransportSummary"
                [ test "should compute default distances" <|
                    \() ->
                        tShirtCotonFrance
                            |> Result.andThen
                                (\query ->
                                    query
                                        |> LifeCycle.fromQuery db
                                        |> Result.andThen (lifeCycleToTransports db query)
                                        |> Result.map LifeCycle.computeTotalTransportImpacts
                                        |> Result.map (\{ road, sea } -> ( Length.inKilometers road, Length.inKilometers sea ))
                                )
                            |> Expect.equal (Ok ( 2500, 19930 ))
                , let
                    tShirtCotonEnnoblementIndia =
                        tShirtCotonFrance
                            |> Result.map
                                (\query ->
                                    { query
                                        | countryFabric = Just CountryCode.france
                                        , countryDyeing = Just (CountryCode.fromString "IN") -- Ennoblement in India
                                        , countryMaking = Just CountryCode.france
                                    }
                                )
                  in
                  test "should compute custom distances" <|
                    \() ->
                        tShirtCotonEnnoblementIndia
                            |> Result.andThen
                                (\query ->
                                    query
                                        |> LifeCycle.fromQuery db
                                        |> Result.andThen (lifeCycleToTransports db query)
                                        |> Result.map LifeCycle.computeTotalTransportImpacts
                                        |> Result.map (\{ road, sea } -> ( Length.inKilometers road, Length.inKilometers sea ))
                                )
                            |> Expect.equal (Ok ( 1500, 42138 ))
                ]
            , describe "encode"
                [ suiteFromResult "should include all stages by default"
                    tShirtCotonFrance
                    (\query ->
                        [ test "include all stages by default" <|
                            \() ->
                                encodedStageLabels db query
                                    |> Expect.equal (Ok (List.map Label.toString stageLabelsInOrder))
                        ]
                    )
                , suiteFromResult "should hide disabled stages"
                    tShirtCotonFrance
                    (\query ->
                        [ test "hide disabled stages" <|
                            \() ->
                                encodedStageLabels db { query | disabledStages = [ Label.Ennobling ] }
                                    |> Expect.equal
                                        (Ok
                                            (stageLabelsInOrder
                                                |> List.filter ((/=) Label.Ennobling)
                                                |> List.map Label.toString
                                            )
                                        )
                        ]
                    )
                , suiteFromResult "should hide upcyclable stages when upcycled"
                    tShirtCotonFrance
                    (\query ->
                        [ test "hide upcyclable stages when upcycled" <|
                            \() ->
                                encodedStageLabels db { query | upcycled = True }
                                    |> Expect.equal
                                        (Ok
                                            (stageLabelsInOrder
                                                |> List.filter (\label -> not (List.member label Label.upcyclables))
                                                |> List.map Label.toString
                                            )
                                        )
                        ]
                    )
                , suiteFromResult "should hide extra disabled stages when upcycled"
                    tShirtCotonFrance
                    (\query ->
                        [ test "hide extra disabled stages when upcycled" <|
                            \() ->
                                encodedStageLabels db { query | disabledStages = [ Label.Use ], upcycled = True }
                                    |> Expect.equal
                                        (Ok
                                            (stageLabelsInOrder
                                                |> List.filter (\label -> not (List.member label (Label.Use :: Label.upcyclables)))
                                                |> List.map Label.toString
                                            )
                                        )
                        ]
                    )
                ]
            ]
        )


{-| Pipeline order used by `LifeCycle.init`.
-}
stageLabelsInOrder : List Label
stageLabelsInOrder =
    [ Label.Material
    , Label.Spinning
    , Label.Fabric
    , Label.Ennobling
    , Label.Making
    , Label.Distribution
    , Label.Use
    , Label.EndOfLife
    ]
