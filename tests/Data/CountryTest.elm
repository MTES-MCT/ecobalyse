module Data.CountryTest exposing (..)

import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Sector as Sector
import Expect
import Test exposing (..)
import TestUtils exposing (expectResultErrorContains, suiteWithDb)


suite : Test
suite =
    suiteWithDb "Data.Country"
        (\db ->
            [ describe "resolveMaybe"
                [ test "should resolve a known country code" <|
                    \() ->
                        db.countries
                            |> Country.resolveMaybe (Just CountryCode.france)
                            |> Result.map (Maybe.map .code)
                            |> Expect.equal (Ok (Just CountryCode.france))
                , test "should return nothing when no country code is provided" <|
                    \() ->
                        db.countries
                            |> Country.resolveMaybe Nothing
                            |> Expect.equal (Ok Nothing)
                , test "should fail when the country code is unknown" <|
                    \() ->
                        db.countries
                            |> Country.resolveMaybe (Just (CountryCode.fromString "ZZ"))
                            |> expectResultErrorContains "Code pays invalide"
                ]
            , describe "validateForSector"
                [ test "should accept a country available in the sector" <|
                    \() ->
                        Country.validateForSector Sector.Textile db.countries CountryCode.france
                            |> Expect.equal (Ok CountryCode.france)
                , test "should reject a country unavailable in the sector" <|
                    \() ->
                        Country.validateForSector Sector.Textile db.countries (CountryCode.fromString "RMA")
                            |> expectResultErrorContains "n’est pas utilisable dans un contexte Textile"
                , test "should fail when the country code is unknown" <|
                    \() ->
                        Country.validateForSector Sector.Textile db.countries (CountryCode.fromString "ZZ")
                            |> expectResultErrorContains "Code pays invalide"
                ]
            ]
        )
