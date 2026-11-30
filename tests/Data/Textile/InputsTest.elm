module Data.Textile.InputsTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Impact as Impact
import Data.Split as Split
import Data.Textile.Inputs as Inputs
import Data.Textile.Material as Material
import Data.Textile.Query exposing (default)
import Expect
import List.Extra as LE
import Test exposing (..)
import TestUtils exposing (suiteFromResult, suiteWithDb, tShirtCotonFrance)


suite : Test
suite =
    suiteWithDb "Data.Inputs"
        (\db ->
            [ describe "Query countries validation"
                [ suiteFromResult "should replace the first country with the material's default country"
                    tShirtCotonFrance
                    (\query ->
                        [ test "replace the first country with the material's default country" <|
                            \() ->
                                { query
                                    | countryFabric = Just CountryCode.china
                                    , countryDyeing = Just CountryCode.china
                                    , countryMaking = Just CountryCode.china
                                }
                                    |> Inputs.fromQuery db
                                    |> Result.map Inputs.countryList
                                    |> Result.andThen (LE.getAt 0 >> Maybe.map .code >> Result.fromMaybe "")
                                    |> Expect.equal (Ok CountryCode.china)
                        ]
                    )
                , test "validate country codes" <|
                    \() ->
                        { default
                            | countryFabric = Just (CountryCode.fromString "XX")
                            , countryDyeing = Just CountryCode.china
                            , countryMaking = Just CountryCode.china
                        }
                            |> Inputs.fromQuery db
                            |> Expect.equal (Err "Code pays invalide: XX.")
                ]
            , let
                testComplementEqual x =
                    Inputs.fromQuery db
                        >> Result.map (Inputs.getOutOfEuropeEOLComplement >> Maybe.withDefault Impact.none >> Impact.toFloat)
                        >> Result.withDefault 0
                        >> Expect.within (Expect.Absolute 0.001) x
              in
              describe "getOutOfEuropeEOLComplement"
                [ TestUtils.suiteFromResult
                    "should compute OutOfEuropeEOL complement impact for a fully natural garment"
                    tShirtCotonFrance
                    (\tshirtCotonFrance_ ->
                        [ test "compute OutOfEuropeEOL complement impact for a fully natural garment" <| \() -> testComplementEqual 41.65 tshirtCotonFrance_
                        ]
                    )
                , TestUtils.suiteFromResult3
                    "should compute OutOfEuropeEOL complement impact for a half-natural, half-synthetic garment"
                    (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
                    (Material.idFromString "73ef624d-250e-4a9a-af5d-43505b21b527")
                    tShirtCotonFrance
                    (\cottonId syntheticId tshirtCotonFrance_ ->
                        [ test "compute OutOfEuropeEOL complement impact for a half-natural, half-synthetic garment" <|
                            \() ->
                                { tshirtCotonFrance_
                                    | materials =
                                        [ { id = cottonId
                                          , share = Split.half
                                          , spinning = Nothing
                                          , country = Nothing
                                          }
                                        , { id = syntheticId
                                          , share = Split.half
                                          , spinning = Nothing
                                          , country = Nothing
                                          }
                                        ]
                                }
                                    |> testComplementEqual 102.85
                        ]
                    )
                ]
            , let
                testComplementEqual x =
                    Inputs.fromQuery db
                        >> Result.map (Inputs.getTotalMicrofibersComplement >> Maybe.withDefault Impact.none >> Impact.toFloat)
                        >> Result.withDefault 0
                        >> Expect.within (Expect.Absolute 0.001) x
              in
              describe "getMicrofibersComplement"
                [ TestUtils.suiteFromResult
                    "should compute Microfibers complement impact for a fully natural garment"
                    tShirtCotonFrance
                    (\tShirtCotonFrance_ ->
                        [ test "compute Microfibers complement impact for a fully natural garment" <| \() -> testComplementEqual 42.5 tShirtCotonFrance_
                        ]
                    )
                , TestUtils.suiteFromResult3
                    "should compute Microfibers complement impact for a half-natural, half-synthetic garment"
                    (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
                    (Material.idFromString "73ef624d-250e-4a9a-af5d-43505b21b527")
                    tShirtCotonFrance
                    (\cottonId syntheticId tShirtCotonFrance_ ->
                        [ test "compute Microfibers complement impact for a half-natural, half-synthetic garment" <|
                            \() ->
                                { tShirtCotonFrance_
                                    | materials =
                                        [ { id = cottonId
                                          , share = Split.half
                                          , spinning = Nothing
                                          , country = Nothing
                                          }
                                        , { id = syntheticId
                                          , share = Split.half
                                          , spinning = Nothing
                                          , country = Nothing
                                          }
                                        ]
                                }
                                    |> testComplementEqual 90.95
                        ]
                    )
                ]
            ]
        )
