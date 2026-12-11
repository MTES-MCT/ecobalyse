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
import TestUtils exposing (db, jupeCotonAsie, suiteFromResult2, suiteFromResult3)


sampleQuery : () -> Query
sampleQuery () =
    Result.map
        (\polyesterId ->
            { jupeCotonAsie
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
        |> TestUtils.orCrash "sampleQuery"


suite : Test
suite =
    describe "Data.Query"
        [ describe "Base64"
            [ describe "Encoding and decoding queries"
                [ test "encode and decode a query" <|
                    \() ->
                        let
                            query =
                                sampleQuery ()
                        in
                        query
                            |> Inputs.fromQuery db
                            |> Result.map Inputs.toQuery
                            |> Expect.equal (Ok query)
                ]
            , describe "Base64 encoding and decoding queries"
                [ test "base64 encode and decode a query" <|
                    \() ->
                        let
                            query =
                                sampleQuery ()
                        in
                        query
                            |> Query.b64encode
                            |> Query.b64decode
                            |> Expect.equal (Ok query)
                ]
            ]
        , describe "handleUpcycling"
            [ describe "should not touch disabled stages when not upcycled"
                [ test "not touch disabled stages when not upcycled" <|
                    \() ->
                        { jupeCotonAsie | upcycled = False }
                            |> Query.handleUpcycling
                            |> .disabledStages
                            |> Expect.equal []
                ]
            , describe "should not touch making complexity when not upcycled"
                [ test "not touch making complexity when not upcycled" <|
                    \() ->
                        let
                            query =
                                jupeCotonAsie
                        in
                        { query | upcycled = False }
                            |> Query.handleUpcycling
                            |> .makingComplexity
                            |> Expect.equal query.makingComplexity
                ]
            , describe "should disable specific stages when upcycled"
                [ test "disable specific stages when upcycled" <|
                    \() ->
                        { jupeCotonAsie | upcycled = True }
                            |> Query.handleUpcycling
                            |> .disabledStages
                            |> Expect.equal Label.upcyclables
                ]
            , describe "should update making complexity to High when upcycled"
                [ test "update making complexity to High when upcycled" <|
                    \() ->
                        { jupeCotonAsie | upcycled = True }
                            |> Query.handleUpcycling
                            |> .makingComplexity
                            |> Expect.equal (Just MakingComplexity.High)
                ]
            ]
        , describe "validateMaterials"
            [ test "validate the sum of an empty list of materials" <|
                \() ->
                    []
                        |> Query.validateMaterials
                        |> Expect.ok
            , describe "should validate the sum of an incomplete list of materials"
                [ test "validates sum of an incomplete list of materials" <|
                    \() ->
                        let
                            id =
                                Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84"
                                    |> TestUtils.orCrash "id"
                        in
                        [ { id = id
                          , share = Split.tenth
                          , spinning = Nothing
                          , country = Nothing
                          }
                        ]
                            |> Query.validateMaterials
                            |> Expect.err
                ]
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
