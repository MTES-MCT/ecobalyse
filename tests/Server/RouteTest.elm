module Server.RouteTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Example as Example
import Data.Food.Preparation as Preparation
import Data.Food.Query as FoodQuery exposing (PackagingAmount(..))
import Data.Generic.Component as Component
import Data.Generic.Item as Item
import Data.Generic.Query as Query
import Data.Process.Category as ProcessCategory
import Data.Sector as Sector
import Data.Split as Split
import Data.Textile.Material as Material
import Data.Textile.Product as Product
import Data.Textile.Query as TextileQuery
import Data.Unit as Unit
import Dict
import Expect
import Json.Encode as Encode
import Mass
import Server.Route as Route
import Test exposing (..)
import TestUtils
    exposing
        ( componentConfig
        , createServerRequest
        , suiteFromResult
        , suiteWithDb
        , tShirtCotonFrance
        )


suite : Test
suite =
    suiteWithDb "Route"
        (\db ->
            [ foodEndpoints db
                |> describe "Food"
            , genericEndpoints db
                |> describe "Generic"
            , textileEndpoints db
                |> describe "Textile"
            ]
        )


foodEndpoints : Db -> List Test
foodEndpoints db =
    case
        db.food.examples
            |> Example.findByName "Pizza royale (350g) - 6"
            |> Result.map .query
    of
        Err err ->
            [ test "retrieve Royal Pizza example" <| \() -> Expect.fail err
            ]

        Ok royalPizza ->
            [ describe "POST endpoints"
                [ test "map the POST /food endpoint" <|
                    \() ->
                        FoodQuery.encode royalPizza
                            |> testFoodEndpoint db
                            |> Expect.equal (Just (Route.FoodPostRecipe (Ok royalPizza)))
                , test "fail on invalid query passed" <|
                    \() ->
                        Encode.null
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "decoding" "Expecting an OBJECT with a field named `ingredients`"
                , test "map the POST /food endpoint with the body parsed as a valid query" <|
                    \() ->
                        FoodQuery.encode royalPizza
                            |> testFoodEndpoint db
                            |> Expect.equal (Just (Route.FoodPostRecipe (Ok royalPizza)))
                ]
            , describe "validation"
                [ test "validate an ingredient invalid mass" <|
                    \() ->
                        FoodQuery.encode
                            { royalPizza
                                | ingredients =
                                    royalPizza.ingredients |> List.map (\i -> { i | mass = Mass.grams -1 })
                            }
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "ingredients" "La masse doit être supérieure à zéro"
                , test "validate an ingredient invalid country code" <|
                    \() ->
                        FoodQuery.encode
                            { royalPizza
                                | ingredients =
                                    royalPizza.ingredients |> List.map (\i -> { i | country = Just <| CountryCode.fromString "XX" })
                            }
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "ingredients" "Code pays invalide: XX."
                , test "validate an ingredient incompatible country code" <|
                    \() ->
                        FoodQuery.encode
                            { royalPizza
                                | ingredients =
                                    royalPizza.ingredients |> List.map (\i -> { i | country = Just <| CountryCode.fromString "BD" })
                            }
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "ingredients" "Le code pays BD n’est pas utilisable dans un contexte Alimentaire."
                , test "validate a transform mass" <|
                    \() ->
                        FoodQuery.encode
                            { royalPizza
                                | transform = royalPizza.transform |> Maybe.map (\t -> { t | mass = Mass.grams -1 })
                            }
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "transform" "La masse doit être supérieure à zéro"
                , test "validate a packaging mass" <|
                    \() ->
                        FoodQuery.encode
                            { royalPizza
                                | packaging = royalPizza.packaging |> List.map (\p -> { p | amount = PackagingAmount -1 })
                            }
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "packaging" "La quantité doit être supérieure à zéro"
                , test "validate a preparation list length" <|
                    \() ->
                        FoodQuery.encode
                            { royalPizza
                                | preparation = Preparation.all |> List.map .id
                            }
                            |> testFoodEndpoint db
                            |> expectFoodValidationError "preparation" "La liste 'preparation' doit contenir 2 élément(s) maximum."
                ]
            ]


genericEndpoints : Db -> List Test
genericEndpoints db =
    [ suiteFromResult "Generic endpoints"
        (db.generic.examples
            |> Example.findByName "Boîte en plastique (1,2 kg)"
            |> Result.map .query
        )
        (\query ->
            [ describe "GET endpoints"
                [ test "map GET /object/countries" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/object/countries"
                            |> Expect.equal (Just (Route.GenericGetCountryList Sector.Object))
                , test "map GET /food2/categories" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/food2/categories"
                            |> Expect.equal (Just (Route.GenericGetCategoryList Sector.Food2))
                , test "map GET /veli/catalog" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/veli/catalog"
                            |> Expect.equal (Just (Route.GenericGetCatalogList Sector.Veli))
                , test "map GET /object/processes/assembly" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/object/processes/assembly"
                            |> Expect.equal (Just (Route.GenericGetAssemblyList Sector.Object))
                , test "map GET /object/processes/transform/{materialType}" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/object/processes/transform/pp"
                            |> Expect.equal (Just (Route.GenericGetTransformList Sector.Object (Ok ProcessCategory.PP)))
                , test "map GET /{sector}/processes/transform with an invalid materialType" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/food2/processes/transform/not-a-type"
                            |> Expect.equal
                                (Just
                                    (Route.GenericGetTransformList Sector.Food2
                                        (Err "Type de matière non supporté: not-a-type")
                                    )
                                )
                , test "reject GET /object/processes/transform without materialType" <|
                    \() ->
                        Encode.null
                            |> testEndpoint db "GET" "/object/processes/transform"
                            |> Expect.equal Nothing
                ]
            , describe "POST endpoints"
                [ test "map POST /object/simulator" <|
                    \() ->
                        Query.encode query
                            |> testGenericEndpoint db "/object/simulator"
                            |> Expect.equal (Just (Route.GenericPostSimulator Sector.Object (Ok query)))
                , test "accept an empty JSON object" <|
                    \() ->
                        Encode.object []
                            |> testGenericEndpoint db "/object/simulator"
                            |> Expect.equal (Just (Route.GenericPostSimulator Sector.Object (Ok Query.empty)))
                , test "accept an empty components list" <|
                    \() ->
                        Encode.object [ ( "components", Encode.list Encode.string [] ) ]
                            |> testGenericEndpoint db "/object/simulator"
                            |> Expect.equal (Just (Route.GenericPostSimulator Sector.Object (Ok Query.empty)))
                , test "fail on invalid query passed" <|
                    \() ->
                        Encode.null
                            |> testGenericEndpoint db "/object/simulator"
                            |> expectGenericValidationError "decoding" "Expecting an OBJECT with a field named `components`"
                ]
            ]
        )
    ]


textileEndpoints : Db -> List Test
textileEndpoints db =
    [ describe "POST endpoints"
        [ suiteFromResult "should map the POST /textile/simulator endpoint with the body parsed as a valid query"
            tShirtCotonFrance
            (\query ->
                [ test "map the POST /textile/simulator endpoint with the body parsed as a valid query" <|
                    \() ->
                        TextileQuery.encode query
                            |> testTextileEndpoint db
                            |> Expect.equal (Just (Route.TextilePostSimulator (Ok query)))
                ]
            )
        , test "map the POST /textile/simulator endpoint with an error when json body is invalid" <|
            \() ->
                Encode.null
                    |> testTextileEndpoint db
                    |> expectTextileValidationError "decoding" "Expecting an OBJECT with a field named `product`"
        , suiteFromResult "should reject invalid product"
            tShirtCotonFrance
            (\query ->
                [ test "reject invalid product" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | product = Product.idFromString "invalid"
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "product" "Produit non trouvé id=invalid."
                ]
            )
        , suiteFromResult "should reject invalid surfaceMass"
            tShirtCotonFrance
            (\query ->
                [ test "reject invalid surfaceMass" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | surfaceMass =
                                    Just <| Unit.gramsPerSquareMeter 999
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "surfaceMass" "La masse surfacique doit être compris(e) entre 80 et 500."
                ]
            )
        , suiteFromResult "should reject invalid physicalDurability"
            tShirtCotonFrance
            (\query ->
                [ test "reject invalid physicalDurability" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | physicalDurability =
                                    Just <| Unit.physicalDurability 9900000
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "physicalDurability" "Le coefficient de durabilité physique doit être compris(e) entre 0.67 et 1.45."
                ]
            )
        , suiteFromResult "should reject invalid spinning country"
            tShirtCotonFrance
            (\query ->
                [ test "reject invalid spinning country" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | countrySpinning = Just (CountryCode.fromString "invalid")
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "countrySpinning" "Code pays invalide: invalid."
                ]
            )
        , TestUtils.suiteFromResult2
            "should reject invalid materials country"
            tShirtCotonFrance
            (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
            (\query decodedId ->
                [ test "reject invalid materials country" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | materials =
                                    [ { id = decodedId
                                      , share = Split.full
                                      , spinning = Nothing
                                      , country = Just (CountryCode.fromString "invalid")
                                      }
                                    ]
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "materials" "Code pays invalide: invalid."
                ]
            )
        ]
    , describe "materials param checks"
        [ suiteFromResult "should validate empty material list"
            tShirtCotonFrance
            (\query ->
                [ test "validate empty material list" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | materials = []
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "materials" "La liste 'materials' doit contenir 1 élément(s) minimum."
                ]
            )
        , TestUtils.suiteFromResult2
            "should validate invalid material format"
            tShirtCotonFrance
            (Material.idFromString "1c686e00-6db8-469e-8d7f-3864bd3238bd")
            (\query decodedId ->
                [ test "validate invalid material format" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | materials =
                                    [ { id = decodedId
                                      , share = Split.full
                                      , spinning = Nothing
                                      , country = Nothing
                                      }
                                    ]
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "materials" "Matière non trouvée id=1c686e00-6db8-469e-8d7f-3864bd3238bd."
                ]
            )
        , TestUtils.suiteFromResult2
            "should validate a material country code"
            tShirtCotonFrance
            (Material.idFromString "62a4d6fb-3276-4ba5-93a3-889ecd3bff84")
            (\query decodedId ->
                [ test "validate a material country code" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | materials =
                                    [ { id = decodedId
                                      , share = Split.full
                                      , spinning = Nothing
                                      , country = Just (CountryCode.fromString "NotACountryCode")
                                      }
                                    ]
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "materials" "Code pays invalide: NotACountryCode."
                ]
            )
        , suiteFromResult "should validate that an ingredient country sector is valid"
            tShirtCotonFrance
            (\query ->
                [ test "validate that an ingredient country sector is valid" <|
                    \() ->
                        TextileQuery.encode
                            { query
                                | countryDyeing = Just <| CountryCode.fromString "US"
                            }
                            |> testTextileEndpoint db
                            |> expectTextileValidationError "countryDyeing" "Le code pays US n’est pas utilisable dans un contexte Textile."
                ]
            )
        , suiteFromResult "should validate that a trim item id is valid"
            tShirtCotonFrance
            (\query ->
                [ test "validate that a trim item id is valid" <|
                    \() ->
                        -- Note: this component UUID doesn't exist
                        case Component.idFromString "ed3db03c-f56e-48a8-879c-df522c74d410" of
                            Ok nonExistentId ->
                                TextileQuery.encode
                                    { query
                                        | trims =
                                            Just
                                                [ { custom = Nothing
                                                  , id = Just nonExistentId
                                                  , quantity = Item.quantityFromInt 1
                                                  , unitMass = Nothing
                                                  }
                                                ]
                                    }
                                    |> testTextileEndpoint db
                                    |> expectTextileValidationError "trims" "Aucun composant avec id=ed3db03c-f56e-48a8-879c-df522c74d410"

                            Err err ->
                                Expect.fail err
                ]
            )
        , suiteFromResult "should validate that a trim item quantity is a positive integer"
            tShirtCotonFrance
            (\query ->
                [ test "validate that a trim item quantity is a positive integer" <|
                    \() ->
                        case Component.idFromString "0e8ea799-9b06-490c-a925-37564746c454" of
                            Ok id ->
                                TextileQuery.encode
                                    { query
                                        | trims =
                                            Just
                                                [ { custom = Nothing
                                                  , id = Just id
                                                  , quantity = Item.quantityFromInt -1
                                                  , unitMass = Nothing
                                                  }
                                                ]
                                    }
                                    |> testTextileEndpoint db
                                    |> expectTextileValidationError "decoding" "La quantité doit être un nombre entier positif"

                            Err err ->
                                Expect.fail err
                ]
            )
        ]
    ]


testEndpoint :
    Db
    -> String
    -> String
    -> Encode.Value
    -> Maybe Route.Route
testEndpoint dbs method url body =
    case componentConfig dbs of
        Ok config ->
            createServerRequest dbs method url body
                |> Route.endpoint dbs config

        Err _ ->
            Nothing


testFoodEndpoint : Db -> Encode.Value -> Maybe Route.Route
testFoodEndpoint dbs =
    testEndpoint dbs "POST" "/food"


testTextileEndpoint : Db -> Encode.Value -> Maybe Route.Route
testTextileEndpoint dbs =
    testEndpoint dbs "POST" "/textile/simulator"


testGenericEndpoint : Db -> String -> Encode.Value -> Maybe Route.Route
testGenericEndpoint dbs url =
    testEndpoint dbs "POST" url


expectFoodValidationError : String -> String -> Maybe Route.Route -> Expect.Expectation
expectFoodValidationError key message route =
    case route of
        Just (Route.FoodPostRecipe (Err errors)) ->
            errors |> expectValidationError key message

        _ ->
            Expect.fail <| "No matching error found: " ++ Debug.toString route


expectTextileValidationError : String -> String -> Maybe Route.Route -> Expect.Expectation
expectTextileValidationError key message route =
    case route of
        Just (Route.TextilePostSimulator (Err errors)) ->
            errors |> expectValidationError key message

        _ ->
            Expect.fail <| "No matching error found: " ++ Debug.toString route


expectGenericValidationError : String -> String -> Maybe Route.Route -> Expect.Expectation
expectGenericValidationError key message route =
    case route of
        Just (Route.GenericPostSimulator _ (Err errors)) ->
            errors |> expectValidationError key message

        _ ->
            Expect.fail <| "No matching error found: " ++ Debug.toString route


expectValidationError : String -> String -> Dict.Dict String String -> Expect.Expectation
expectValidationError key message errors =
    case Dict.get key errors of
        Just error ->
            if String.contains message error then
                Expect.pass

            else
                Expect.fail <| "String `" ++ message ++ "` not found in `" ++ error ++ "`"

        Nothing ->
            Expect.fail <| "Key `key` " ++ key ++ " is missing from errors dict: " ++ Debug.toString errors
