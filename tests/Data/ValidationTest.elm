module Data.ValidationTest exposing (..)

import Data.Validation as Validation
import Dict
import Expect
import Test exposing (..)


type alias TestSimple =
    { x : Int, y : Int }


type alias TestMaybe =
    { x : Int, y : Maybe Int }


type alias TestList =
    { list : List Int }


suite : Test
suite =
    describe "Validation"
        [ describe "accept"
            [ test "should accept direct values" <|
                \() ->
                    Ok TestSimple
                        |> Validation.ok "x" 1
                        |> Validation.ok "y" 2
                        |> Expect.equal (Ok { x = 1, y = 2 })
            ]
        , describe "boundedList"
            [ test "should reject a list with a required minimum number of elements" <|
                \() ->
                    Ok TestList
                        |> Validation.boundedList { min = 2, max = Nothing } "list" [ 1 ] Ok
                        |> Expect.equal (Err (Dict.fromList [ ( "list", "La liste 'list' doit contenir 2 élément(s) minimum." ) ]))
            , test "should reject a list with a required maximum number of elements" <|
                \() ->
                    Ok TestList
                        |> Validation.boundedList { min = 0, max = Just 2 } "list" [ 1, 2, 3 ] Ok
                        |> Expect.equal (Err (Dict.fromList [ ( "list", "La liste 'list' doit contenir 2 élément(s) maximum." ) ]))
            , test "should reject a list with a required minimum and maximum number of elements" <|
                \() ->
                    Ok TestList
                        |> Validation.boundedList { min = 1, max = Just 2 } "list" [ 1, 2, 3 ] Ok
                        |> Expect.equal (Err (Dict.fromList [ ( "list", "La liste 'list' doit contenir entre 1 et 2 élément(s) maximum." ) ]))
            , test "should accept a list matching size requirements" <|
                \() ->
                    Ok TestList
                        |> Validation.boundedList { min = 1, max = Just 2 } "list" [ 1, 2 ] Ok
                        |> Expect.equal (Ok { list = [ 1, 2 ] })
            ]
        , describe "list"
            [ test "should accept a valid list" <|
                \() ->
                    Ok TestList
                        |> Validation.list "list" [ 1 ] Ok
                        |> Expect.equal (Ok { list = [ 1 ] })
            , test "should reject an invalid list" <|
                \() ->
                    Ok TestList
                        |> Validation.list "list"
                            [ 1, 2 ]
                            (\int ->
                                if int > 1 then
                                    Err <| String.fromInt int ++ " is too high"

                                else
                                    Ok int
                            )
                        |> Expect.equal (Err (Dict.fromList [ ( "list", "2 is too high" ) ]))
            ]
        , describe "maybe"
            [ test "should accept an optional value" <|
                \() ->
                    Ok TestMaybe
                        |> Validation.check "x" (Ok 1)
                        |> Validation.maybe "y" (Just 2) Ok
                        |> Expect.equal (Ok { x = 1, y = Just 2 })
            , test "should reject an invalid optional value" <|
                \() ->
                    Ok TestMaybe
                        |> Validation.check "x" (Ok 1)
                        |> Validation.maybe "y" Nothing (always <| Err "y is bad")
                        |> Expect.equal (Ok { x = 1, y = Nothing })
            ]
        , describe "nonEmptyList"
            [ test "should accept a non-empty list" <|
                \() ->
                    Ok TestList
                        |> Validation.nonEmptyList "x" [ 1 ] Ok
                        |> Expect.equal (Ok { list = [ 1 ] })
            , test "should reject an empty list" <|
                \() ->
                    Ok TestList
                        |> Validation.nonEmptyList "x" [] Ok
                        |> Expect.equal (Err (Dict.fromList [ ( "x", "La liste 'x' doit contenir 1 élément(s) minimum." ) ]))
            ]
        , describe "validate"
            [ test "should accept an Ok result" <|
                \() ->
                    Ok TestSimple
                        |> Validation.check "x" (Ok 1)
                        |> Validation.check "y" (Ok 2)
                        |> Expect.equal (Ok { x = 1, y = 2 })
            , test "should reject with a single error" <|
                \() ->
                    Ok TestSimple
                        |> Validation.check "x" (Ok 1)
                        |> Validation.check "y" (Err "y is bad")
                        |> Expect.equal (Err (Dict.fromList [ ( "y", "y is bad" ) ]))
            , test "should reject with a single error, whatever the failure order is" <|
                \() ->
                    Ok TestSimple
                        |> Validation.check "x" (Err "x is bad")
                        |> Validation.check "y" (Ok 2)
                        |> Expect.equal (Err (Dict.fromList [ ( "x", "x is bad" ) ]))
            , test "should reject with multiple errors" <|
                \() ->
                    Ok TestSimple
                        |> Validation.check "x" (Err "x is bad")
                        |> Validation.check "y" (Err "y is bad")
                        |> Expect.equal (Err (Dict.fromList [ ( "x", "x is bad" ), ( "y", "y is bad" ) ]))
            ]
        ]
