module Data.Textile.QueryTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Split as Split
import Data.Textile.Inputs as Inputs
import Data.Textile.MakingComplexity as MakingComplexity
import Data.Textile.Material as Material
import Data.Textile.Query as Query exposing (Query)
import Data.Textile.Stage.Label as Label
import Expect
import Test exposing (..)
import TestUtils exposing (jupeCotonAsie, suiteFromResult, suiteFromResult2, suiteFromResult3, suiteWithDb)


sampleQuery : Result String Query
sampleQuery =
    Result.map2
        (\polyesterId jupe ->
            { jupe
                | materials =
                    [ { id = polyesterId
                      , share = Split.full
                      , spinning = Nothing
                      , country = Just CountryCode.china
                      }
                    ]
            }
        )
        (Material.idFromString "9dba0e95-0c35-4f8b-9267-62ddf47d4984")
        jupeCotonAsie


suite : Test
suite =
    suiteWithDb "Data.Query"
        (\db ->
            [ describe "Base64"
                [ suiteFromResult "Encoding and decoding queries"
                    sampleQuery
                    (\query ->
                        [ test "encode and decode a query" <|
                            \() ->
                                query
                                    |> Inputs.fromQuery db
                                    |> Result.map Inputs.toQuery
                                    |> Expect.equal (Ok query)
                        ]
                    )
                , suiteFromResult "Base64 encoding and decoding queries"
                    sampleQuery
                    (\query ->
                        [ test "base64 encode and decode a query" <|
                            \() ->
                                query
                                    |> Query.b64encode
                                    |> Query.b64decode
                                    |> Expect.equal (Ok query)
                        ]
                    )
                ]
            , describe "handleUpcycling"
                [ suiteFromResult "should not touch disabled stages when not upcycled"
                    jupeCotonAsie
                    (\query ->
                        [ test "not touch disabled stages when not upcycled" <|
                            \() ->
                                { query | upcycled = False }
                                    |> Query.handleUpcycling
                                    |> .disabledStages
                                    |> Expect.equal []
                        ]
                    )
                , suiteFromResult "should not touch making complexity when not upcycled"
                    jupeCotonAsie
                    (\query ->
                        [ test "not touch making complexity when not upcycled" <|
                            \() ->
                                { query | upcycled = False }
                                    |> Query.handleUpcycling
                                    |> .makingComplexity
                                    |> Expect.equal query.makingComplexity
                        ]
                    )
                , suiteFromResult
                    "should disable specific stages when upcycled"
                    jupeCotonAsie
                    (\query ->
                        [ test "disable specific stages when upcycled" <|
                            \() ->
                                { query | upcycled = True }
                                    |> Query.handleUpcycling
                                    |> .disabledStages
                                    |> Expect.equal Label.upcyclables
                        ]
                    )
                , suiteFromResult
                    "should update making complexity to High when upcycled"
                    jupeCotonAsie
                    (\query ->
                        [ test "update making complexity to High when upcycled" <|
                            \() ->
                                { query | upcycled = True }
                                    |> Query.handleUpcycling
                                    |> .makingComplexity
                                    |> Expect.equal (Just MakingComplexity.High)
                        ]
                    )
                ]
            , describe "validateMaterials"
                [ test "validate the sum of an empty list of materials" <|
                    \() ->
                        []
                            |> Query.validateMaterials
                            |> Expect.ok
                , suiteFromResult "should validate the sum of an incomplete list of materials"
                    (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
                    (\id ->
                        [ test "validates sum of an incomplete list of materials" <|
                            \() ->
                                [ { id = id
                                  , share = Split.tenth
                                  , spinning = Nothing
                                  , country = Nothing
                                  }
                                ]
                                    |> Query.validateMaterials
                                    |> Expect.err
                        ]
                    )
                , suiteFromResult2 "should validate a complete sum of materials"
                    (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
                    (Material.idFromString "73ef624d-250e-4a9a-af5d-43505b21b527")
                    (\cottonId syntheticId ->
                        [ test "validates complete sum of materials" <|
                            \() ->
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
                                    |> Query.validateMaterials
                                    |> Expect.ok
                        ]
                    )
                , -- Testing for float number rounding precision errors https://en.wikipedia.org/wiki/Round-off_error
                  suiteFromResult3 "should validate a complete sum of materials with rounding error"
                    (Material.idFromString "9dba0e95-0c35-4f8b-9267-62ddf47d4984")
                    (Material.idFromString "73ef624d-250e-4a9a-af5d-43505b21b527")
                    (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
                    (\polyesterId polypropyleneId cottonId ->
                        [ test "validates complete sum of materials with rounding error" <|
                            \() ->
                                [ { id = polyesterId
                                  , share = Split.sixty
                                  , spinning = Nothing
                                  , country = Nothing
                                  }
                                , { id = polypropyleneId
                                  , share = Split.thirty
                                  , spinning = Nothing
                                  , country = Nothing
                                  }
                                , { id = cottonId
                                  , share = Split.tenth
                                  , spinning = Nothing
                                  , country = Nothing
                                  }
                                ]
                                    |> Query.validateMaterials
                                    |> Expect.ok
                        ]
                    )
                ]
            ]
        )
