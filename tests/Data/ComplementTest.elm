module Data.ComplementTest exposing (suite)

import Data.Complement as Complement exposing (noComplementsImpacts)
import Data.Impact as Impact
import Expect
import Json.Decode as Decode
import Test exposing (Test, describe)
import TestUtils exposing (decodeJson, expectOk, it)


suite : Test
suite =
    describe "Data.Complement"
        [ describe "decodeAbstractComplements"
            [ it "should override only the complements present when defaults are provided"
                ("""{ "microfibers": true }"""
                    |> decodeJson (Complement.decodeAbstractComplements Decode.bool (Just defaults))
                    |> expectOk (Expect.equal { defaults | microfibers = True })
                )
            , it "should require every complement when no defaults are provided"
                ("""{ "microfibers": true }"""
                    |> decodeJson (Complement.decodeAbstractComplements Decode.bool Nothing)
                    |> Expect.err
                )
            ]
        , describe "decodeComplementsImpacts"
            [ it "should decode present impacts and treat null or missing fields as absent"
                ("""{ "hedges": -2, "permanentPasture": null }"""
                    |> decodeJson Complement.decodeComplementsImpacts
                    |> expectOk (Expect.equal { noComplementsImpacts | hedges = Just (Impact.fromFloat -2) })
                )
            , it "should reject an invalid impact"
                ("""{ "hedges": "nope" }"""
                    |> decodeJson Complement.decodeComplementsImpacts
                    |> Expect.err
                )
            ]
        ]


defaults : Complement.ComplementsEnabled
defaults =
    { cropDiversity = True
    , forest = True
    , hedges = True
    , microfibers = False
    , outOfEuropeEOL = True
    , permanentPasture = True
    , plotSize = True
    }
