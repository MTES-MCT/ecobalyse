module Views.ComparatorTest exposing (suite)

import Data.Bookmark as Bookmark exposing (Bookmark)
import Data.Complement as Complement
import Data.Db exposing (Db)
import Data.Generic.Query as Query
import Data.Impact as Impact
import Data.Process as Process
import Data.Sector as Sector
import Expect exposing (Expectation)
import Json.Decode as Decode
import Test exposing (..)
import TestUtils
    exposing
        ( componentConfig
        , db
        , expectFloatDifferent
        , expectFloatMostlyEqual
        , expectResultMostlyEqual
        , suiteFromResult
        )
import Time
import Views.Comparator as Comparator


suite : Test
suite =
    describe "Views.Comparator" <|
        [ suiteFromResult "complements"
            (cookedHamBookmark db)
            (\bookmark ->
                let
                    config =
                        componentConfig db

                    reqs =
                        { componentConfig = config, db = db }

                    charts =
                        Result.map4
                            (\individual subscores stages total ->
                                { individual = individual
                                , stages = stages
                                , subscores = subscores
                                , total = total
                                }
                            )
                            (bookmark |> Comparator.chartSeries reqs Comparator.IndividualImpacts)
                            (bookmark |> Comparator.chartSeries reqs Comparator.Subscores)
                            (bookmark |> Comparator.chartSeries reqs Comparator.Stages)
                            (bookmark |> Comparator.chartSeries reqs Comparator.Total)
                in
                [ test "should show food2 complements on the comparator charts" <|
                    \() ->
                        charts
                            |> Result.map2 Tuple.pair (cookedHamComplements db)
                            |> Result.map
                                (\( expected, series ) ->
                                    Expect.all
                                        [ \_ ->
                                            expected
                                                |> expectFloatDifferent 0
                                        , \_ ->
                                            series.individual
                                                |> chartEntryValue "Services écosystémiques"
                                                |> expectResultMostlyEqual expected
                                        , \_ ->
                                            series.subscores
                                                |> chartEntryValue "Compléments"
                                                |> expectResultMostlyEqual expected
                                        , \_ ->
                                            series
                                                |> expectComplementsCountedOnce
                                        ]
                                        ()
                                )
                            |> TestUtils.resultToExpectation
                ]
            )
        ]


chartEntryValue : String -> List Comparator.ChartEntry -> Result String Float
chartEntryValue name entries =
    case List.filter (\entry -> entry.name == name) entries of
        [ entry ] ->
            Ok entry.value

        _ ->
            Err <| "Missing chart entry: " ++ name


cookedHamBookmark : Db -> Result String Bookmark
cookedHamBookmark db =
    -- 1 kg, so chart complements stay equal to the per kg metadata
    """
    {
      "components": [
        {
          "elements": [
            {
              "amount": 1,
              "material": { "country": "FR", "id": "{cookedHamProcessId}" }
            }
          ],
          "quantity": 1
        }
      ]
    }
    """
        |> String.replace "{cookedHamProcessId}" cookedHamProcessId
        |> Decode.decodeString (Query.decode db.processes)
        |> Result.mapError Decode.errorToString
        |> Result.map
            (\query ->
                { created = Time.millisToPosix 0
                , genericSector = Just Sector.Food2
                , name = "Test bookmark"
                , query = Bookmark.Generic Sector.Food2 query
                }
            )


cookedHamProcessId : String
cookedHamProcessId =
    "755225f1-f0c5-497f-b8a9-263828a84a22"


cookedHamComplements : Db -> Result String Float
cookedHamComplements db =
    Process.idFromString cookedHamProcessId
        |> Result.andThen (\id -> Process.findById id db.processes)
        |> Result.andThen
            (.metadata
                >> Maybe.andThen .complements
                >> Result.fromMaybe "Missing expected complements"
                >> Result.map (Complement.getTotalComplementsImpacts >> Impact.toFloat)
            )


expectComplementsCountedOnce :
    { a
        | stages : List Comparator.ChartEntry
        , subscores : List Comparator.ChartEntry
        , total : List Comparator.ChartEntry
    }
    -> Expectation
expectComplementsCountedOnce { stages, subscores, total } =
    case
        ( chartEntryValue "Compléments" subscores
        , chartEntryValue "Impact total" total
        )
    of
        ( Ok complements, Ok totalValue ) ->
            totalValue
                |> expectFloatMostlyEqual (List.sum (List.map .value stages) + complements)

        ( Err error, _ ) ->
            Expect.fail error

        ( Ok _, Err error ) ->
            Expect.fail error
