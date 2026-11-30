module Data.GenericTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.Config as Config
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Query as Query
import Data.Generic.Requirements exposing (Requirements)
import Data.Process as Process
import Data.Sector as Sector
import Data.Split as Split
import Expect
import GenericTestUtils as GTU
import List.Extra as LE
import Mass
import Quantity
import Result.Extra as RE
import Test exposing (..)
import TestUtils
    exposing
        ( decodeJson
        , itFromResult
        , itFromResult2
        , suiteFromResult
        , suiteWithDb
        )


suite : Test
suite =
    suiteWithDb "Data.Generic" <|
        \db ->
            [ suiteFromResult "setupRequirements"
                (GTU.createTestRequirements db)
                (\requirements ->
                    [ describe "applyDefaultOrigins"
                        [ suiteFromResult "process default origin handling"
                            (findComponentByName requirements "Purée de tomate FR")
                            (\mashedTomato ->
                                let
                                    withoutMaterialCountry =
                                        { mashedTomato
                                            | elements =
                                                mashedTomato.elements
                                                    |> List.map
                                                        (\element ->
                                                            { element
                                                                | material =
                                                                    { country = Nothing
                                                                    , id = element.material.id
                                                                    }
                                                            }
                                                        )
                                        }
                                in
                                [ test "should pick the material process default origin" <|
                                    \() ->
                                        mashedTomato.elements
                                            |> List.head
                                            |> Maybe.map (.material >> .country)
                                            |> Expect.equal (Just (Just CountryCode.france))
                                , test "should leave a transform without a default origin unset" <|
                                    \() ->
                                        mashedTomato.elements
                                            |> List.head
                                            |> Maybe.andThen (.transforms >> List.head)
                                            |> Maybe.map .country
                                            |> Expect.equal (Just Nothing)
                                , itFromResult "should expose that origin once the component is expanded"
                                    (Component.expandElements requirements.db mashedTomato.elements)
                                    (List.head
                                        >> Maybe.andThen (.material >> .country)
                                        >> Maybe.map (\country -> ( country.code, country.name ))
                                        >> Expect.equal (Just ( CountryCode.france, "France" ))
                                    )
                                , itFromResult2 "should include that origin in the component score"
                                    (mashedTomato
                                        |> LifeCycle.computeImpacts requirements Query.defaultTransportOptions
                                        |> Result.map GTU.extractEcsImpact
                                    )
                                    (withoutMaterialCountry
                                        |> LifeCycle.computeImpacts requirements Query.defaultTransportOptions
                                        |> Result.map GTU.extractEcsImpact
                                    )
                                    (\withDefaultOrigin withoutOrigin ->
                                        withoutOrigin
                                            |> Expect.greaterThan withDefaultOrigin
                                    )
                                ]
                            )
                        , suiteFromResult "explicit countries and missing defaults"
                            (Ok
                                (\tomato cooking ->
                                    """
                                    {
                                      "elements": [
                                        { "amount": 1, "material": "{{tomatoId}}", "transforms": ["{{cookingId}}"] },
                                        {
                                          "amount": 1,
                                          "material": { "country": "CN", "id": "{{tomatoId}}" },
                                          "transforms": [{ "country": "DE", "id": "{{cookingId}}" }]
                                        },
                                        { "amount": 1, "material": "{{cookingId}}", "transforms": ["{{unknownId}}"] }
                                      ],
                                      "name": "fixture",
                                      "scopes": ["food2"]
                                    }
                                    """
                                        |> String.replace "{{tomatoId}}" (Process.idToString tomato.id)
                                        |> String.replace "{{cookingId}}" (Process.idToString cooking.id)
                                        |> String.replace "{{unknownId}}" GTU.nonExistentUuid
                                )
                                |> RE.andMap (GTU.findProcessByLabel requirements "Tomate FR")
                                |> RE.andMap (GTU.findProcessByLabel requirements "Cuisson des fruits et légumes frais")
                                |> Result.andThen (decodeJson Component.decode)
                            )
                            (\fixture ->
                                let
                                    countryAt elementIndex selector =
                                        fixture
                                            |> Component.applyDefaultOrigins requirements.db.processes
                                            |> .elements
                                            |> LE.getAt elementIndex
                                            |> Maybe.andThen selector
                                in
                                [ test "should copy a default origin onto an unset material" <|
                                    \() ->
                                        countryAt 0 (.material >> .country)
                                            |> Expect.equal (Just CountryCode.france)
                                , test "should keep an explicit material country" <|
                                    \() ->
                                        countryAt 1 (.material >> .country)
                                            |> Expect.equal (Just (CountryCode.fromString "CN"))
                                , test "should keep an explicit transform country" <|
                                    \() ->
                                        countryAt 1 (.transforms >> List.head >> Maybe.andThen .country)
                                            |> Expect.equal (Just (CountryCode.fromString "DE"))
                                , test "should leave a process with no default origin unset" <|
                                    \() ->
                                        countryAt 0 (.transforms >> List.head >> Maybe.map .country)
                                            |> Expect.equal (Just Nothing)
                                , test "should leave an unknown process id unset" <|
                                    \() ->
                                        countryAt 2 (.transforms >> List.head >> Maybe.map .country)
                                            |> Expect.equal (Just Nothing)
                                ]
                            )
                        ]
                    , describe "elementMassShare"
                        [ test "should be 50% when element mass is half of unit mass" <|
                            \() ->
                                Component.elementMassShare (Mass.kilograms 1) (Mass.kilograms 2)
                                    |> Expect.equal Split.half
                        , test "should be 0 when unit mass is 0" <|
                            \() ->
                                Component.elementMassShare (Mass.kilograms 1) Quantity.zero
                                    |> Expect.equal Split.zero
                        , test "should be 0 when element mass is 0" <|
                            \() ->
                                Component.elementMassShare Quantity.zero (Mass.kilograms 2)
                                    |> Expect.equal Split.zero
                        , test "should be 100% when element mass equals unit mass" <|
                            \() ->
                                Component.elementMassShare (Mass.kilograms 2) (Mass.kilograms 2)
                                    |> Expect.equal Split.full
                        ]
                    , describe "getDocLink"
                        [ test "should retrieve a sectored documentation link" <|
                            \() ->
                                "assembly"
                                    |> Config.getDocLink requirements.config (Sector.Generic Sector.Veli)
                                    |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/vehicules/cycle-de-vie/assemblage")
                        , test "should fallback to a default documentation link when no sectored link exists" <|
                            \() ->
                                "assembly"
                                    |> Config.getDocLink requirements.config (Sector.Generic Sector.Object)
                                    |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/methodes-transverses/assemblage")
                        , test "should retrieve Nothing when no doc link exists" <|
                            \() ->
                                "invalid"
                                    |> Config.getDocLink requirements.config (Sector.Generic Sector.Object)
                                    |> Expect.equal Nothing
                        ]
                    ]
                )
            ]


findComponentByName : Requirements db -> String -> Result String Component
findComponentByName { db } name =
    db.components
        |> List.filter (.name >> (==) name)
        |> List.head
        |> Result.fromMaybe ("Composant introuvable name=" ++ name)
