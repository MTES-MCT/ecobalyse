module Data.GenericTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Generic as Generic exposing (Component, Requirements)
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Query as Query
import Data.Process as Process
import Data.Sector as Sector
import Data.Split as Split
import Expect
import GenericTestUtils
    exposing
        ( createTestRequirements
        , extractEcsImpact
        , findProcessByLabel
        , nonExistentUuid
        )
import List.Extra as LE
import Mass
import Quantity
import Result.Extra as RE
import Test exposing (..)
import TestUtils
    exposing
        ( decodeJson
        , it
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
                (createTestRequirements db)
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
                                [ it "should pick the material process default origin"
                                    (mashedTomato.elements
                                        |> List.head
                                        |> Maybe.map (.material >> .country)
                                        |> Expect.equal (Just (Just CountryCode.france))
                                    )
                                , it "should leave a transform without a default origin unset"
                                    (mashedTomato.elements
                                        |> List.head
                                        |> Maybe.andThen (.transforms >> List.head)
                                        |> Maybe.map .country
                                        |> Expect.equal (Just Nothing)
                                    )
                                , itFromResult "should expose that origin once the component is expanded"
                                    (Generic.expandElements requirements.db mashedTomato.elements)
                                    (List.head
                                        >> Maybe.andThen (.material >> .country)
                                        >> Maybe.map (\country -> ( country.code, country.name ))
                                        >> Expect.equal (Just ( CountryCode.france, "France" ))
                                    )
                                , itFromResult2 "should include that origin in the component score"
                                    (mashedTomato
                                        |> LifeCycle.computeImpacts requirements Query.defaultTransportOptions
                                        |> Result.map extractEcsImpact
                                    )
                                    (withoutMaterialCountry
                                        |> LifeCycle.computeImpacts requirements Query.defaultTransportOptions
                                        |> Result.map extractEcsImpact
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
                                        |> String.replace "{{unknownId}}" nonExistentUuid
                                )
                                |> RE.andMap (findProcessByLabel requirements "Tomate FR")
                                |> RE.andMap (findProcessByLabel requirements "Cuisson des fruits et légumes frais")
                                |> Result.andThen (decodeJson Generic.decode)
                            )
                            (\fixture ->
                                let
                                    countryAt elementIndex selector =
                                        fixture
                                            |> Generic.applyDefaultOrigins requirements.db.processes
                                            |> .elements
                                            |> LE.getAt elementIndex
                                            |> Maybe.andThen selector
                                in
                                [ it "should copy a default origin onto an unset material"
                                    (countryAt 0 (.material >> .country)
                                        |> Expect.equal (Just CountryCode.france)
                                    )
                                , it "should keep an explicit material country"
                                    (countryAt 1 (.material >> .country)
                                        |> Expect.equal (Just (CountryCode.fromString "CN"))
                                    )
                                , it "should keep an explicit transform country"
                                    (countryAt 1 (.transforms >> List.head >> Maybe.andThen .country)
                                        |> Expect.equal (Just (CountryCode.fromString "DE"))
                                    )
                                , it "should leave a process with no default origin unset"
                                    (countryAt 0 (.transforms >> List.head >> Maybe.map .country)
                                        |> Expect.equal (Just Nothing)
                                    )
                                , it "should leave an unknown process id unset"
                                    (countryAt 2 (.transforms >> List.head >> Maybe.map .country)
                                        |> Expect.equal (Just Nothing)
                                    )
                                ]
                            )
                        ]
                    , describe "elementMassShare"
                        [ it "should be 50% when element mass is half of unit mass"
                            (Generic.elementMassShare (Mass.kilograms 1) (Mass.kilograms 2)
                                |> Expect.equal Split.half
                            )
                        , it "should be 0 when unit mass is 0"
                            (Generic.elementMassShare (Mass.kilograms 1) Quantity.zero
                                |> Expect.equal Split.zero
                            )
                        , it "should be 0 when element mass is 0"
                            (Generic.elementMassShare Quantity.zero (Mass.kilograms 2)
                                |> Expect.equal Split.zero
                            )
                        , it "should be 100% when element mass equals unit mass"
                            (Generic.elementMassShare (Mass.kilograms 2) (Mass.kilograms 2)
                                |> Expect.equal Split.full
                            )
                        ]
                    , describe "getDocLink"
                        [ it "should retrieve a sectored documentation link"
                            ("assembly"
                                |> Generic.getDocLink requirements.config (Sector.Generic Sector.Veli)
                                |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/vehicules/cycle-de-vie/assemblage")
                            )
                        , it "should fallback to a default documentation link when no sectored link exists"
                            ("assembly"
                                |> Generic.getDocLink requirements.config (Sector.Generic Sector.Object)
                                |> Expect.equal (Just "https://fabrique-numerique.gitbook.io/ecobalyse/methodes-transverses/assemblage")
                            )
                        , it "should retrieve Nothing when no doc link exists"
                            ("invalid"
                                |> Generic.getDocLink requirements.config (Sector.Generic Sector.Object)
                                |> Expect.equal Nothing
                            )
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
