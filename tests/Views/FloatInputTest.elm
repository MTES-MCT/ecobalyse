module Views.FloatInputTest exposing (suite)

import Expect exposing (Expectation)
import Test exposing (..)
import Views.FloatInput as FloatInput


sample =
    { id = "unit-mass-0"
    , label = "Masse unitaire"
    , noOp = ()
    , onInput = \_ -> ()
    , state = Nothing
    , value = Just 1
    , writeAccess = FloatInput.Writeable
    }


suite : Test
suite =
    describe "Views.FloatInput"
        [ describe "format"
            [ test "displays a comma as the decimal separator" <|
                \() ->
                    1.25
                        |> FloatInput.format
                        |> Expect.equal "1,25"
            , test "keeps an integer without a decimal part" <|
                \() ->
                    1
                        |> FloatInput.format
                        |> Expect.equal "1"
            ]
        , describe "applyState"
            [ test "stores the state while typing" <|
                \() ->
                    Nothing
                        |> FloatInput.applyState { draft = Just "1,", id = "unit-mass-0", value = Nothing }
                        |> Expect.equal (Just { draft = Just "1,", id = "unit-mass-0", value = Nothing })
            , test "clears the state of the blurred field" <|
                \() ->
                    Just { draft = Just "1,0", id = "unit-mass-0", value = Nothing }
                        |> FloatInput.applyState { draft = Nothing, id = "unit-mass-0", value = Nothing }
                        |> Expect.equal Nothing
            , test "keeps the state of another field" <|
                \() ->
                    Just { draft = Just "1,0", id = "unit-mass-0", value = Nothing }
                        |> FloatInput.applyState { draft = Nothing, id = "unit-mass-1", value = Nothing }
                        |> Expect.equal (Just { draft = Just "1,0", id = "unit-mass-0", value = Nothing })
            ]
        , describe "fromInput"
            [ test "keeps an empty field without resolving a value" <|
                \() ->
                    FloatInput.fromInput sample ""
                        |> expectState "" Nothing
            , test "keeps a trailing separator" <|
                \() ->
                    FloatInput.fromInput sample "1,"
                        |> expectState "1," Nothing
            , test "keeps a trailing zero when the float is unchanged" <|
                \() ->
                    FloatInput.fromInput sample "1,0"
                        |> expectState "1,0" Nothing
            , test "resolves a complete decimal" <|
                \() ->
                    FloatInput.fromInput sample "1,01"
                        |> expectState "1,01" (Just 1.01)
            , test "resolves a complete decimal with a dot separator" <|
                \() ->
                    FloatInput.fromInput sample "1.01"
                        |> expectState "1.01" (Just 1.01)
            , test "does not resolve a decimal without an integer part" <|
                \() ->
                    FloatInput.fromInput sample ",2"
                        |> expectState ",2" Nothing
            , test "does not resolve a dot decimal without an integer part" <|
                \() ->
                    FloatInput.fromInput sample ".2"
                        |> expectState ".2" Nothing
            , test "rejects a letter" <|
                \() ->
                    FloatInput.fromInput sample "1a"
                        |> Expect.equal Nothing
            , test "rejects a negative number" <|
                \() ->
                    FloatInput.fromInput sample "-1"
                        |> Expect.equal Nothing
            , test "does not resolve zero" <|
                \() ->
                    FloatInput.fromInput sample "0"
                        |> expectState "0" Nothing
            ]
        , let
            setSampleText text =
                { sample | state = Just { draft = Just text, id = sample.id, value = Nothing } }
          in
          describe "isValidDraft"
            [ test "is true when an empty optional field has no value" <|
                \() ->
                    FloatInput.isValidDraft
                        { sample
                            | state = Just { draft = Just "", id = sample.id, value = Nothing }
                            , value = Nothing
                        }
                        |> Expect.equal True
            , test "is true when the field is not being edited" <|
                \() ->
                    FloatInput.isValidDraft sample
                        |> Expect.equal True
            , test "is true when another field is being edited" <|
                \() ->
                    FloatInput.isValidDraft
                        { sample | state = Just { draft = Just "1,", id = "other", value = Nothing } }
                        |> Expect.equal True
            , test "is false when the draft is not a complete number" <|
                \() ->
                    FloatInput.isValidDraft (setSampleText "1,")
                        |> Expect.equal False
            , test "is false when the draft has no integer part" <|
                \() ->
                    FloatInput.isValidDraft (setSampleText ",2")
                        |> Expect.equal False
            , test "is true when the draft resolves to the current value" <|
                \() ->
                    FloatInput.isValidDraft (setSampleText "1,0")
                        |> Expect.equal True
            , test "is true when the draft resolves to a new value" <|
                \() ->
                    FloatInput.isValidDraft (setSampleText "1,5")
                        |> Expect.equal True
            , test "is false when the draft is zero" <|
                \() ->
                    FloatInput.isValidDraft (setSampleText "0")
                        |> Expect.equal False
            ]
        ]


expectState : String -> Maybe Float -> Maybe FloatInput.State -> Expectation
expectState text expectedValue maybeState =
    case maybeState of
        Nothing ->
            Expect.fail "no available state"

        Just state ->
            state
                |> Expect.all
                    [ .draft >> Expect.equal (Just text)
                    , .id >> Expect.equal sample.id
                    , .value
                        >> (\actual ->
                                case ( expectedValue, actual ) of
                                    ( Nothing, Nothing ) ->
                                        Expect.pass

                                    ( Just expected, Just actualFloat ) ->
                                        Expect.within (Expect.Absolute 1.0e-9) expected actualFloat

                                    _ ->
                                        Expect.fail "resolved value did not match"
                           )
                    ]
