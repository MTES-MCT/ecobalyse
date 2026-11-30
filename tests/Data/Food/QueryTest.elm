module Data.Food.QueryTest exposing (..)

import Data.Food.Query as Query
import Expect
import Json.Decode as Decode
import Test exposing (..)


suite : Test
suite =
    describe "Data.Food.Query"
        [ test "should fail on invalid JSON" <|
            \() ->
                "<invalid json>"
                    |> Decode.decodeString Query.decode
                    |> Expect.err
        , test "should decode a null transform" <|
            \() ->
                """{"ingredients": [{"id":"db0e5f44-34b4-4160-b003-77c828d75e60","mass":500,"country":"RLA"}],"transform":null,"packaging":[],"distribution":"ambient","preparation":[]}"""
                    |> Decode.decodeString Query.decode
                    |> Expect.ok
        , test "should decode a missing transform" <|
            \() ->
                """{"ingredients": [{"id":"db0e5f44-34b4-4160-b003-77c828d75e60","mass":500,"country":"RLA"}],"packaging":[],"distribution":"ambient","preparation":[]}"""
                    |> Decode.decodeString Query.decode
                    |> Expect.ok
        , test "should fail an invalid distribution" <|
            \() ->
                """{"ingredients": [{"id":"db0e5f44-34b4-4160-b003-77c828d75e60","mass":500,"country":"RLA"}],"packaging":[],"distribution":"invalid","preparation":[]}"""
                    |> Decode.decodeString Query.decode
                    |> Expect.err
        ]
