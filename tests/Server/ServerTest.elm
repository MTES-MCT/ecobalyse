module Server.ServerTest exposing (..)

import Data.Example as Example
import Data.Food.Ingredient as Ingredient
import Data.Food.Query as FoodQuery
import Data.Generic.Query as Query
import Expect
import Json.Encode as Encode
import Mass
import Server.Worker as Worker
import Static.TestJson as TestJson
import Test exposing (..)
import TestUtils
    exposing
        ( createServerRequest
        , db
        )


suite : Test
suite =
    describe "Server"
        (let
            handleRequest =
                Worker.handleRequest TestJson.componentConfigJson db
         in
         [ describe "ports"
            -- Note: these prevent false elm-review reports
            [ test "should apply input subscription" <|
                \() ->
                    Worker.input (always Sub.none)
                        |> Expect.notEqual Sub.none
            , test "should apply output command" <|
                \() ->
                    Worker.output Encode.null
                        |> Expect.notEqual Cmd.none
            ]
         , describe "handleRequest"
            [ test "should catch invalid endpoints" <|
                \() ->
                    Encode.null
                        |> createServerRequest db "GET" "/invalid"
                        |> handleRequest
                        |> Tuple.first
                        |> Expect.equal 404
            , test "should reject an invalid materialType" <|
                \() ->
                    Encode.null
                        |> createServerRequest db "GET" "/object/processes/transform/invalid-material-type"
                        |> handleRequest
                        |> Tuple.first
                        |> Expect.equal 400
            , test "should accept a valid materialType" <|
                \() ->
                    Encode.null
                        |> createServerRequest db "GET" "/object/processes/transform/pp"
                        |> handleRequest
                        |> Tuple.first
                        |> Expect.equal 200

            -- POST queries
            , test "should reject an invalid POST query" <|
                \() ->
                    Encode.null
                        |> createServerRequest db "POST" "/food"
                        |> handleRequest
                        |> Tuple.first
                        |> Expect.equal 400
            , test "should accept a valid POST query" <|
                \() ->
                    List.head db.food.ingredients
                        |> Maybe.map .id
                        |> Result.fromMaybe "No ingredients"
                        |> Result.map
                            (\id ->
                                FoodQuery.encode
                                    { distribution = Nothing
                                    , ingredients =
                                        [ { country = Nothing
                                          , id = id
                                          , mass = Mass.kilogram
                                          , planeTransport = Ingredient.NoPlane
                                          }
                                        ]
                                    , packaging = []
                                    , preparation = []
                                    , transform = Nothing
                                    }
                                    |> createServerRequest db "POST" "/food"
                                    |> handleRequest
                                    |> Tuple.first
                                    |> Expect.equal 200
                            )
                        |> TestUtils.resultToExpectation
            , test "should accept a valid generic POST query" <|
                \() ->
                    db.generic.examples
                        |> Example.findByName "Boîte en plastique (1,2 kg)"
                        |> Result.map
                            (\{ query } ->
                                Query.encode query
                                    |> createServerRequest db "POST" "/object/simulator"
                                    |> handleRequest
                                    |> Tuple.first
                                    |> Expect.equal 200
                            )
                        |> TestUtils.resultToExpectation
            ]
         ]
        )
