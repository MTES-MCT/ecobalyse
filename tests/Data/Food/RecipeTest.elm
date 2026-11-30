module Data.Food.RecipeTest exposing (..)

import Data.Complement as Complement
import Data.Country.Code as CountryCode
import Data.Example
import Data.Food.Ingredient as Ingredient
import Data.Food.Preparation as Preparation
import Data.Food.Recipe as Recipe
import Data.Food.Retail as Retail
import Data.Food.Transport as FoodTransport
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Expect
import Length
import Mass
import Test exposing (..)
import TestUtils exposing (itFromResult, suiteWithDb)


expectImpactEqual : Impact -> Maybe Impact -> Expect.Expectation
expectImpactEqual expectedImpactUnit =
    Maybe.withDefault Impact.none
        >> Impact.toFloat
        >> Expect.within (Expect.Relative 0.000000001) (Impact.toFloat expectedImpactUnit)


suite : Test
suite =
    suiteWithDb "Data.Food.Recipe"
        (\db ->
            case
                ( db.food.examples
                    |> Data.Example.findByName "Pizza royale (350g) - 6"
                    |> Result.map .query
                , Ingredient.idFromString "16caaefa-40f5-4d29-a3e6-26349846f2c9"
                , ( Ingredient.idFromString "cf30d3bc-e99c-418a-b7e3-89a894d410a5"
                  , Ingredient.idFromString "db0e5f44-34b4-4160-b003-77c828d75e60"
                  , Ingredient.idFromString "38788025-a65e-4edf-a92f-aab0b89b0d61"
                  )
                )
            of
                ( Ok royalPizza, Ok tomatoId, ( Ok eggId, Ok mangoId, Ok wheatId ) ) ->
                    [ let
                        testComputedComplements complements =
                            Recipe.computeIngredientComplementsImpacts complements (Mass.kilograms 2)
                      in
                      describe "computeIngredientComplementsImpacts"
                        [ describe "with zero complements applied"
                            (let
                                complementsImpacts =
                                    testComputedComplements
                                        { hedges = Impact.none
                                        , plotSize = Impact.none
                                        , cropDiversity = Impact.none
                                        , permanentPasture = Impact.none
                                        }
                             in
                             [ test "should compute a zero hedges ingredient complement" <|
                                \() ->
                                    complementsImpacts.hedges
                                        |> expectImpactEqual Impact.none
                             , test "should compute a zero total complement" <|
                                \() ->
                                    Just (Complement.getTotalComplementsImpacts complementsImpacts)
                                        |> expectImpactEqual Impact.none
                             ]
                            )
                        , describe "with non-zero complements applied"
                            (let
                                complementsImpacts =
                                    testComputedComplements
                                        { hedges = Impact.fromFloat 1
                                        , plotSize = Impact.fromFloat 1
                                        , cropDiversity = Impact.fromFloat 1
                                        , permanentPasture = Impact.fromFloat 1
                                        }
                             in
                             [ test "should compute a non-zero hedges ingredient complement" <|
                                \() ->
                                    complementsImpacts.hedges
                                        |> expectImpactEqual (Impact.fromFloat 2)
                             , test "should compute a non-zero total complement" <|
                                \() ->
                                    Just (Complement.getTotalComplementsImpacts complementsImpacts)
                                        |> expectImpactEqual (Impact.fromFloat 8)
                             ]
                            )
                        ]
                    , let
                        recipe =
                            royalPizza
                                |> Recipe.fromQuery db
                      in
                      describe "fromQuery"
                        [ test "should return an Ok for a valid query" <|
                            \() ->
                                recipe
                                    |> Expect.ok
                        , test "should return an Err for an invalid 'planeTransport' value for an ingredient without a default origin by plane" <|
                            \() ->
                                { royalPizza
                                    | ingredients =
                                        royalPizza.ingredients
                                            |> List.map (\ingredient -> { ingredient | planeTransport = Ingredient.ByPlane })
                                }
                                    |> Recipe.fromQuery db
                                    |> Expect.err
                        ]
                    , describe "compute"
                        [ describe "standard royal pizza"
                            (let
                                royalPizzaResults =
                                    royalPizza
                                        |> Recipe.compute db
                             in
                             [ test "should return computed impacts where none equals zero" <|
                                \() ->
                                    royalPizzaResults
                                        |> Result.map (Tuple.second >> .total)
                                        |> Result.withDefault ImpactSet.empty
                                        |> TestUtils.expectImpactsEqual
                                            { acd = Expect.greaterThan 0
                                            , cch = Expect.greaterThan 0
                                            , ecs = Expect.greaterThan 0
                                            , etf = Expect.greaterThan 0
                                            , etfc = Expect.greaterThan 0
                                            , fru = Expect.greaterThan 0
                                            , fwe = Expect.greaterThan 0
                                            , htc = Expect.greaterThan 0
                                            , htcc = Expect.greaterThan 0
                                            , htn = Expect.greaterThan 0
                                            , htnc = Expect.greaterThan 0
                                            , ior = Expect.greaterThan 0
                                            , ldu = Expect.greaterThan 0
                                            , mru = Expect.greaterThan 0
                                            , ozd = Expect.greaterThan 0
                                            , pco = Expect.greaterThan 0
                                            , pma = Expect.greaterThan 0
                                            , swe = Expect.greaterThan 0
                                            , tre = Expect.greaterThan 0
                                            , wtu = Expect.greaterThan 0
                                            }
                             , test "should compute ingredients total edible mass" <|
                                \() ->
                                    royalPizzaResults
                                        |> Result.map (Tuple.second >> .recipe >> .edibleMass >> Mass.inKilograms)
                                        |> Result.withDefault -99
                                        |> Expect.within (Expect.Absolute 0.01) 0.3425
                             , test "should have the total ecs impact with the complement taken into account" <|
                                \() ->
                                    case royalPizzaResults |> Result.map (Tuple.second >> .recipe >> .total >> ImpactSet.getImpact Definition.Ecs) of
                                        Err err ->
                                            Expect.fail err

                                        Ok result ->
                                            Impact.toFloat result
                                                |> Expect.within (Expect.Absolute 0.1) 136.48
                             , test "should have the ingredients' total ecs impact with the complement taken into account" <|
                                \() ->
                                    case royalPizzaResults |> Result.map (Tuple.second >> .recipe >> .ingredientsTotal >> ImpactSet.getImpact Definition.Ecs) of
                                        Err err ->
                                            Expect.fail err

                                        Ok result ->
                                            Impact.toFloat result
                                                |> Expect.within (Expect.Absolute 0.1) 113.1
                             , describe "Scoring"
                                (case royalPizzaResults |> Result.map (Tuple.second >> .scoring) of
                                    Err err ->
                                        [ test "should not fail" <| \() -> Expect.fail err
                                        ]

                                    Ok scoring ->
                                        [ test "should properly score total impact" <|
                                            \() ->
                                                Impact.toFloat scoring.all
                                                    |> Expect.within (Expect.Absolute 0.01) 455.48
                                        , test "should properly score total impact without complements" <|
                                            \() ->
                                                Impact.toFloat scoring.allWithoutComplements
                                                    |> Expect.within (Expect.Absolute 0.01) 456.62
                                        , test "should properly score complement impact" <|
                                            \() ->
                                                Impact.toFloat scoring.complements
                                                    |> Expect.within (Expect.Absolute 0.01) -1.136
                                        , test "should expose coherent scoring" <|
                                            \() ->
                                                (Impact.toFloat scoring.allWithoutComplements + Impact.toFloat scoring.complements)
                                                    |> Expect.within (Expect.Absolute 0.0001) (Impact.toFloat scoring.all)

                                        -- Protection-area scores are recomputed from individual trigrams.
                                        -- EcoInvent processes in the test fixtures store 0.42 for each of
                                        -- those trigrams, and normalization turns that into very large
                                        -- scores, especially for health.
                                        -- Totals above stay small because they use `ecs`, which keeps its
                                        -- production value.
                                        , test "should properly score impact on biodiversity protected area" <|
                                            \() ->
                                                Impact.toFloat scoring.biodiversity
                                                    |> Expect.within (Expect.Absolute 0.01) 60114.2248
                                        , test "should properly score impact on climate protected area" <|
                                            \() ->
                                                Impact.toFloat scoring.climate
                                                    |> Expect.within (Expect.Absolute 0.01) 188.3162
                                        , test "should properly score impact on health protected area" <|
                                            \() ->
                                                Impact.toFloat scoring.health
                                                    |> Expect.within (Expect.Absolute 0.01) 448132406.0268
                                        , test "should properly score impact on resources protected area" <|
                                            \() ->
                                                Impact.toFloat scoring.resources
                                                    |> Expect.within (Expect.Absolute 0.01) 3504703.8195
                                        ]
                                )
                             , itFromResult "should compute a total scoring value consistent with the per-kg ecs impact"
                                (royalPizzaResults |> Result.map Tuple.second)
                                (\{ perKg, scoring } ->
                                    perKg
                                        |> ImpactSet.getImpact Definition.Ecs
                                        |> Impact.toFloat
                                        |> Expect.within (Expect.Absolute 0.01) (Impact.toFloat scoring.all)
                                )
                             ]
                            )
                        , describe "raw-to-cooked checks"
                            [ -- Royal pizza is cooked at plant, let's apply oven cooking at consumer: the
                              -- raw-to-cooked ratio should have been applied to resulting mass just once.
                              let
                                withPreps preps =
                                    { royalPizza | preparation = preps }
                                        |> Recipe.compute db
                                        |> Result.map (Tuple.second >> .preparedMass >> Mass.inKilograms)
                                        |> Result.withDefault 0
                              in
                              test "should apply raw-to-cooked ratio once" <|
                                \() ->
                                    withPreps [ Preparation.Id "oven" ]
                                        |> Expect.within (Expect.Absolute 0.0001) (withPreps [])
                            ]
                        ]
                    , describe "getMassAtPackaging"
                        [ test "should compute recipe ingredients mass with no cooking involved" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Nothing
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    , { id = wheatId
                                      , mass = Mass.grams 140
                                      , country = Nothing
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (Tuple.first >> Recipe.getMassAtPackaging db.food.wellKnown)
                                    |> Expect.equal (Ok (Mass.kilograms 0.23600000000000002))
                        , test "should compute recipe ingredients mass applying raw to cooked ratio" <|
                            \() ->
                                royalPizza
                                    |> Recipe.compute db
                                    |> Result.map (Tuple.first >> Recipe.getMassAtPackaging db.food.wellKnown)
                                    |> Expect.equal (Ok (Mass.kilograms 0.3503724000000001))
                        ]
                    , let
                        royalPizzaWithPackaging =
                            royalPizza
                                |> Recipe.compute db
                                |> Result.map (Tuple.first >> Recipe.getTransformedIngredientsMass db.food.wellKnown)

                        royalPizzaWithNoPackaging =
                            { royalPizza | packaging = [] }
                                |> Recipe.compute db
                                |> Result.map (Tuple.first >> Recipe.getTransformedIngredientsMass db.food.wellKnown)
                      in
                      describe "getTransformedIngredientsMass"
                        [ test "should compute recipe treansformed ingredients mass excluding packaging one" <|
                            \() ->
                                royalPizzaWithPackaging
                                    |> Expect.equal (Ok (Mass.kilograms 0.3398824000000001))
                        , test "should give the same mass including packaging or not" <|
                            \() ->
                                royalPizzaWithPackaging
                                    |> Expect.equal royalPizzaWithNoPackaging
                        ]
                    , let
                        mango =
                            { id = mangoId
                            , mass = Mass.grams 120
                            , country = Nothing
                            , planeTransport = Ingredient.ByPlane
                            }

                        firstIngredientDistance accessor ( recipe, _ ) =
                            recipe
                                |> .ingredients
                                |> List.head
                                |> Maybe.map (Recipe.computeIngredientTransport db)
                                |> Maybe.map accessor
                                |> Maybe.map Length.inKilometers
                      in
                      describe "computeIngredientTransport"
                        [ test "should have no air transport for standard ingredients" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Nothing
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .air)
                                    |> Expect.equal (Ok (Just 0))
                        , test "should have 160 + 500 road transport to transformation for standard ingredients" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Nothing
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .road)
                                    |> Expect.equal (Ok (Just 660))
                        , test "should have 160 of non cooled road transport to transformation for standard ingredients from FR" <|
                            \() ->
                                { ingredients =
                                    [ { id = tomatoId
                                      , mass = Mass.grams 120
                                      , country = Nothing
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .road)
                                    |> Expect.equal (Ok (Just 160))
                        , test "should have 500 of cooled road transport to transformation for standard ingredients having `once_transformed` cooling from FR" <|
                            \() ->
                                { ingredients =
                                    [ { id = tomatoId
                                      , mass = Mass.grams 120
                                      , country = Nothing
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .roadCooled)
                                    |> Expect.equal (Ok (Just 500))
                        , test "should have 160 road transport + 500 not from FR + 2000 km for ingredients coming from far away ('RAF', 'RAS', 'RLA', 'RME', 'RNA', 'ROC')" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Just (CountryCode.fromString "RAS")
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .road)
                                    |> Expect.equal (Ok (Just <| FoodTransport.defaultKilometersRoadDistance + 660))
                        , test "should have 160 road transport for overseas France ('ROF')" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Just (CountryCode.fromString "ROF")
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .road)
                                    |> Expect.equal (Ok (Just <| 160))
                        , test "should have 6970 boat transport for overseas France ('ROF')" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Just (CountryCode.fromString "ROF")
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .sea)
                                    |> Expect.equal (Ok (Just <| 6970))
                        , test "should have 160 road transport + 500 not from FR + 2000 km for ingredients coming from unknown country" <|
                            \() ->
                                { ingredients =
                                    [ { id = eggId
                                      , mass = Mass.grams 120
                                      , country = Just CountryCode.unknown
                                      , planeTransport = Ingredient.PlaneNotApplicable
                                      }
                                    ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .road)
                                    |> Expect.equal (Ok (Just <| FoodTransport.defaultKilometersRoadDistance + 660))
                        , test "should have 160 road transport + 500 not from FR + 2000 km for ingredients coming from far away ('RAF', 'RAS', 'RLA', 'RME', 'RNA', 'ROC'), cooled version" <|
                            \() ->
                                { ingredients = [ { mango | country = Just (CountryCode.fromString "RAS"), planeTransport = Ingredient.ByPlane } ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Just Retail.ambient
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .roadCooled)
                                    |> Expect.equal (Ok (Just <| FoodTransport.defaultKilometersRoadDistance + 660))
                        , test "should have air transport for mango from its default origin" <|
                            \() ->
                                { ingredients = [ mango ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Nothing
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .air)
                                    |> Expect.equal (Ok (Just 18000))
                        , test "should always have air transport for mango even from other countries if 'planeTransport' is 'byPlane'" <|
                            \() ->
                                { ingredients = [ { mango | country = Just CountryCode.china, planeTransport = Ingredient.ByPlane } ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Just Retail.ambient
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .air)
                                    |> Expect.equal (Ok (Just 8598))
                        , test "should not have air transport for mango from other countries if 'planeTransport' is 'noPlane'" <|
                            \() ->
                                { ingredients = [ { mango | country = Just CountryCode.china, planeTransport = Ingredient.NoPlane } ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Just Retail.ambient
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .air)
                                    |> Expect.equal (Ok (Just 0))
                        , test "should have the computed road transport for Europe and Maghreb ('REM')" <|
                            \() ->
                                { ingredients = [ { mango | country = Just (CountryCode.fromString "REM"), planeTransport = Ingredient.NoPlane } ]
                                , transform = Nothing
                                , packaging = []
                                , distribution = Just Retail.ambient
                                , preparation = []
                                }
                                    |> Recipe.compute db
                                    |> Result.map (firstIngredientDistance .roadCooled)
                                    |> Expect.equal (Ok (Just 1980))
                        ]
                    ]

                _ ->
                    [ test "should retrieve Royal Pizza example and ingredients UUIDs" <| \() -> Expect.fail "error getting examples"
                    ]
        )
