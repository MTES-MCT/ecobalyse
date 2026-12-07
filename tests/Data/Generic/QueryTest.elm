module Data.Generic.QueryTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Generic.Amount as Amount
import Data.Generic.Consumption as Consumption
import Data.Generic.Item as Item
import Data.Generic.ProductCategory as Product
import Data.Generic.Query as Query exposing (defaultTransportOptions, empty, emptyAssembly)
import Data.Process as Process
import Data.Sector as Sector
import Data.Split as Split
import Data.Unit as Unit
import Expect
import GenericFixtures
import GenericTestUtils as GTU
import Json.Encode as Encode
import Test exposing (..)
import TestUtils
    exposing
        ( db
        , decodeJson
        , decodeJsonThen
        , expectResultErrorContains
        , expectStringContains
        , suiteFromResult
        , suiteFromResult4
        )


suite : Test
suite =
    let
        fixtures =
            GenericFixtures.fixtures db
    in
    describe "Data.Generic.Query"
        [ suiteFromResult "setupRequirements"
            (GTU.createTestRequirements db)
            (\requirements ->
                [ test "toString with an empty query" <|
                    \() ->
                        Query.toString db empty
                            |> Expect.equal (Ok "")
                , test "toString with a product category" <|
                    \() ->
                        List.head db.products
                            |> Result.fromMaybe "No product categories in db"
                            |> Result.andThen
                                (\product ->
                                    { empty | product = Just product.id }
                                        |> Query.toString db
                                        |> Result.map (\description -> ( product.label, description ))
                                )
                            |> Result.map
                                (\( label, description ) -> Expect.equal label description)
                            |> TestUtils.resultToExpectation
                , suiteFromResult "toString with items, assembly, packaging, distribution and consumption"
                    (""" { "components": [
                                 { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                                   "quantity": 1,
                                   "custom": {
                                     "elements": [
                                       {
                                         "amount": 0.00044,
                                         "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                       },
                                       {
                                         "amount": 0.00088,
                                         "material": "59b42284-3e45-5343-8a20-1d7d66137461"
                                       }
                                     ]
                                   }
                                 }
                               ],
                               "assembly": {
                                 "country": "FR",
                                 "operations": [ "b8d0dc25-170d-4c6a-93e5-ee31347316cc" ]
                               },
                               "packagings": [
                                 { "amount": 2, "processId": "4a80c078-9f86-4a7d-b402-73db3381e33b" }
                               ],
                               "distribution": "29118025-efa0-47bb-94e2-f5ccba31a903",
                               "consumptions": [
                                 { "amount": 1, "processId": "931c9bb0-619a-5f75-b41b-ab8061e2ad92" }
                               ]
                             }"""
                        |> decodeJsonThen (Query.decode db.processes) (Query.toString db)
                    )
                    (\description ->
                        [ test "should have the expected items description" <|
                            \() ->
                                description
                                    |> expectStringContains "1 Pied 70 cm (plein bois) [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]"
                        , test "should have the expected assembly description" <|
                            \() ->
                                description
                                    |> expectStringContains "Assemblage (France)\u{00A0}: Fake assembly process"
                        , test "should have the expected packaging description" <|
                            \() ->
                                description
                                    |> expectStringContains "Emballage\u{00A0}: 2Item(s) Sachet en plastique (PP) pour chips - 150g - Proxy"
                        , test "should have the expected distribution description" <|
                            \() ->
                                description
                                    |> expectStringContains "Distribution\u{00A0}: Vente au détail\u{202F}: produit sec"
                        , test "should have the expected consumption description" <|
                            \() ->
                                description
                                    |> expectStringContains "Consommation\u{00A0}: 1kWh Electricité basse tension, France"
                        ]
                    )
                , let
                    query =
                        { empty
                            | assembly =
                                { country = Just CountryCode.france
                                , operations = Nothing
                                }
                        }
                  in
                  describe "mapItems"
                    [ test "should reset the assembly country when mapItems empties the list" <|
                        \() ->
                            query
                                |> Query.mapItems (always [])
                                |> .assembly
                                |> .country
                                |> Expect.equal Nothing
                    , test "should preserve the assembly country when mapItems keeps the list" <|
                        \() ->
                            query
                                |> Query.mapItems (always [ Item.createItem Nothing ])
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                    ]
                , let
                    query =
                        { empty
                            | assembly =
                                { country = Just CountryCode.france
                                , operations = Nothing
                                }
                        }
                  in
                  describe "setItems"
                    [ test "should preserve the assembly country for a single item" <|
                        \() ->
                            query
                                |> Query.setItems [ Item.createItem Nothing ]
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                    , test "should preserve the assembly country for multiple items" <|
                        \() ->
                            query
                                |> Query.setItems [ Item.createItem Nothing, Item.createItem Nothing ]
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                    , test "should reset the assembly country when the list becomes empty" <|
                        \() ->
                            query
                                |> Query.setItems []
                                |> .assembly
                                |> .country
                                |> Expect.equal Nothing
                    ]
                , suiteFromResult4 "validate"
                    -- Non-existing process
                    (Process.idFromString GTU.nonExistentUuid)
                    -- Steel process
                    fixtures.steel
                    -- Sawing process
                    fixtures.sawing
                    -- Dry distribution process
                    fixtures.dryDistribution
                    -- Tests
                    (\nonExistingProcessId steelProcess sawingProcess dryDistributionProcess ->
                        [ describe "amount validation"
                            [ test "should reject a non-positive amount" <|
                                \() ->
                                    { empty
                                        | consumptions =
                                            Just [ Consumption.consumption (Just (Amount.fromFloat -1)) steelProcess.id ]
                                    }
                                        |> Query.validate { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains "Une quantité doit être supérieure ou égale à zéro"
                            ]
                        , describe "distribution validation"
                            [ test "should accept a distribution process" <|
                                \() ->
                                    empty
                                        |> Query.updateDistribution (Just dryDistributionProcess.id)
                                        |> Query.validate requirements
                                        |> Expect.ok
                            , test "should reject a distribution referencing a missing process" <|
                                \() ->
                                    empty
                                        |> Query.updateDistribution (Just nonExistingProcessId)
                                        |> Query.validate requirements
                                        |> expectResultErrorContains "Procédé introuvable par id"
                            , test "should reject a distribution referencing a process that is not a distribution" <|
                                \() ->
                                    empty
                                        |> Query.updateDistribution (Just sawingProcess.id)
                                        |> Query.validate requirements
                                        |> expectResultErrorContains "Le procédé n'est pas une distribution"
                            , test "should reject a distribution referencing a process that does not accept a volume" <|
                                \() ->
                                    empty
                                        |> Query.updateDistribution (Just dryDistributionProcess.id)
                                        |> Query.validate
                                            (requirements
                                                |> GTU.updateRequirementsProcess dryDistributionProcess
                                                    (\p -> { p | unit = Process.SquareMeter })
                                            )
                                        |> expectResultErrorContains "Le procédé de distribution doit accepter un volume"
                            , test "should reject a distribution referencing a process with the wrong sector" <|
                                \() ->
                                    empty
                                        |> Query.updateDistribution (Just dryDistributionProcess.id)
                                        |> Query.validate
                                            (requirements
                                                |> GTU.updateRequirementsProcess dryDistributionProcess
                                                    (\p -> { p | sectors = [] })
                                            )
                                        |> expectResultErrorContains
                                            ("Le procédé "
                                                ++ Process.idToString dryDistributionProcess.id
                                                ++ " n'est pas disponible pour le périmètre "
                                                ++ Sector.toLabel (Sector.Generic Sector.Object)
                                            )
                            ]
                        , describe "durability validation"
                            (let
                                validateDurability sector durability =
                                    empty
                                        |> Query.updateDurability (Unit.ratio durability)
                                        |> Query.validate { requirements | sector = Sector.Generic sector }
                             in
                             [ test "should accept a durability param enabled by config" <|
                                \() ->
                                    validateDurability Sector.Object 1.42
                                        |> Expect.ok
                             , test "should reject a durability param disabled by config" <|
                                \() ->
                                    validateDurability Sector.Food2 1.42
                                        |> expectResultErrorContains
                                            ("La durabilité n'est pas activée pour le périmètre "
                                                ++ Sector.toLabel (Sector.Generic Sector.Food2)
                                            )
                             , test "should accept durability at the default bounds for object" <|
                                \() ->
                                    validateDurability Sector.Object 0.5
                                        |> Expect.ok
                             , test "should accept durability at the default upper bound for object" <|
                                \() ->
                                    validateDurability Sector.Object 1.5
                                        |> Expect.ok
                             , test "should reject durability below the default bounds for object" <|
                                \() ->
                                    validateDurability Sector.Object 0.49
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                             , test "should reject durability above the default bounds for object" <|
                                \() ->
                                    validateDurability Sector.Object 1.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                             , test "should accept durability at the default bounds for veli" <|
                                \() ->
                                    validateDurability Sector.Veli 0.5
                                        |> Expect.ok
                             , test "should accept durability at the default upper bound for veli" <|
                                \() ->
                                    validateDurability Sector.Veli 1.5
                                        |> Expect.ok
                             , test "should reject durability below the default bounds for veli" <|
                                \() ->
                                    validateDurability Sector.Veli 0.49
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                             , test "should reject durability above the default bounds for veli" <|
                                \() ->
                                    validateDurability Sector.Veli 1.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                             , test "should accept durability at the apparel bounds" <|
                                \() ->
                                    validateDurability Sector.Apparel 0.67
                                        |> Expect.ok
                             , test "should accept durability at the apparel upper bound" <|
                                \() ->
                                    validateDurability Sector.Apparel 1.45
                                        |> Expect.ok
                             , test "should reject durability below the apparel bounds" <|
                                \() ->
                                    validateDurability Sector.Apparel 0.66
                                        |> expectResultErrorContains "compris(e) entre 0.67 et 1.45"
                             , test "should reject durability above the apparel bounds" <|
                                \() ->
                                    validateDurability Sector.Apparel 1.46
                                        |> expectResultErrorContains "compris(e) entre 0.67 et 1.45"
                             , test "should accept durability at the furniture upper bound" <|
                                \() ->
                                    validateDurability Sector.Furniture 2.5
                                        |> Expect.ok
                             , test "should reject durability above the furniture bounds" <|
                                \() ->
                                    validateDurability Sector.Furniture 2.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 2.5"
                             ]
                            )
                        , describe "process validation"
                            [ test "should reject a consumption referencing a missing process" <|
                                \() ->
                                    { empty
                                        | consumptions =
                                            Just [ Consumption.consumption (Just (Amount.fromFloat 1)) nonExistingProcessId ]
                                    }
                                        |> Query.validate requirements
                                        |> expectResultErrorContains ("Aucun procédé scopé Objets avec cet id: " ++ Process.idToString nonExistingProcessId)
                            , test "should reject a consumption referencing a process with the wrong sector" <|
                                \() ->
                                    { empty
                                        | consumptions =
                                            -- Note: the sawing process isn't sectored for Food2
                                            Just [ Consumption.consumption (Just (Amount.fromFloat 1)) sawingProcess.id ]
                                    }
                                        |> Query.validate { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains ("Aucun procédé scopé Alimentaire BÉTA avec cet id: " ++ Process.idToString sawingProcess.id)
                            , test "should reject a productmassdependent consumption with an amount" <|
                                \() ->
                                    GTU.findProcessByLabel requirements "Cuisson au four"
                                        |> Result.map
                                            (\oven ->
                                                { empty
                                                    | consumptions = Just [ Consumption.consumption (Just (Amount.fromFloat 1)) oven.id ]
                                                }
                                                    |> Query.validate { requirements | sector = Sector.Generic Sector.Food2 }
                                                    |> expectResultErrorContains "le champ amount n'est pas accepté"
                                            )
                                        |> TestUtils.resultToExpectation
                            , test "should reject a non-productmassdependent consumption without an amount" <|
                                \() ->
                                    Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                        |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                        |> Result.map
                                            (\packaging ->
                                                { empty
                                                    | consumptions = Just [ Consumption.consumption Nothing packaging.id ]
                                                }
                                                    |> Query.validate { requirements | sector = Sector.Generic Sector.Food2 }
                                                    |> expectResultErrorContains "le champ amount est requis"
                                            )
                                        |> TestUtils.resultToExpectation
                            , test "should reject a packaging referencing a missing process" <|
                                \() ->
                                    { empty
                                        | packagings =
                                            [ Query.packaging (Amount.fromFloat 1) nonExistingProcessId
                                            ]
                                    }
                                        |> Query.validate requirements
                                        |> expectResultErrorContains ("Aucun procédé scopé Objets avec cet id: " ++ Process.idToString nonExistingProcessId)
                            , test "should reject a packaging referencing a process with the wrong sector" <|
                                \() ->
                                    { empty
                                        | packagings =
                                            -- Note: the sawing process isn't sectored for Food2
                                            [ Query.packaging (Amount.fromFloat 1) sawingProcess.id
                                            ]
                                    }
                                        |> Query.validate { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains ("Aucun procédé scopé Alimentaire BÉTA avec cet id: " ++ Process.idToString sawingProcess.id)
                            ]
                        ]
                    )
                , describe "optional product category"
                    [ describe "decoding"
                        [ test "should decode a query with no product field defined" <|
                            \() ->
                                """{"components":[]}"""
                                    |> decodeJson (Query.decode db.processes)
                                    |> Result.map .product
                                    |> Expect.equal (Ok Nothing)
                        , test "should decode omitted consumptions, cooling, and assembly operations as unspecified" <|
                            \() ->
                                """{"components":[]}"""
                                    |> decodeJson (Query.decode db.processes)
                                    |> Result.map
                                        (\query ->
                                            ( query.consumptions
                                            , query.transportOptions.cooling
                                            , query.assembly.operations
                                            )
                                        )
                                    |> Expect.equal (Ok ( Nothing, Nothing, Nothing ))
                        , test "should decode an explicit empty consumptions list" <|
                            \() ->
                                """{"components":[],"consumptions":[]}"""
                                    |> decodeJson (Query.decode db.processes)
                                    |> Result.map .consumptions
                                    |> Expect.equal (Ok (Just []))
                        , test "should decode a productmassdependent consumption as a uuid" <|
                            \() ->
                                GTU.findProcessByLabel requirements "Cuisson au four"
                                    |> Result.map
                                        (\oven ->
                                            ("""{"components":[],"consumptions":["{{id}}"]}"""
                                                |> String.replace "{{id}}" (Process.idToString oven.id)
                                            )
                                                |> decodeJson (Query.decode db.processes)
                                                |> Result.map .consumptions
                                                |> Expect.equal (Ok (Just [ Consumption.consumption Nothing oven.id ]))
                                        )
                                    |> TestUtils.resultToExpectation
                        , test "should decode a productmassdependent consumption as an object without amount" <|
                            \() ->
                                GTU.findProcessByLabel requirements "Cuisson au four"
                                    |> Result.map
                                        (\oven ->
                                            ("""{"components":[],"consumptions":[{"processId":"{{id}}"}]}"""
                                                |> String.replace "{{id}}" (Process.idToString oven.id)
                                            )
                                                |> decodeJson (Query.decode db.processes)
                                                |> Result.map .consumptions
                                                |> Expect.equal (Ok (Just [ Consumption.consumption Nothing oven.id ]))
                                        )
                                    |> TestUtils.resultToExpectation
                        , test "should reject a productmassdependent consumption with an amount" <|
                            \() ->
                                GTU.findProcessByLabel requirements "Cuisson au four"
                                    |> Result.map
                                        (\oven ->
                                            ("""{"components":[],"consumptions":[{"amount":1,"processId":"{{id}}"}]}"""
                                                |> String.replace "{{id}}" (Process.idToString oven.id)
                                            )
                                                |> decodeJson (Query.decode db.processes)
                                                |> expectResultErrorContains "le champ amount n'est pas accepté"
                                        )
                                    |> TestUtils.resultToExpectation
                        , test "should reject a non-productmassdependent consumption without an amount" <|
                            \() ->
                                Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                    |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                    |> Result.map
                                        (\packaging ->
                                            ("""{"components":[],"consumptions":["{{id}}"]}"""
                                                |> String.replace "{{id}}" (Process.idToString packaging.id)
                                            )
                                                |> decodeJson (Query.decode db.processes)
                                                |> expectResultErrorContains "le champ amount est requis"
                                        )
                                    |> TestUtils.resultToExpectation
                        , test "should decode a non-productmassdependent consumption with an amount" <|
                            \() ->
                                Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                    |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                    |> Result.map
                                        (\packaging ->
                                            ("""{"components":[],"consumptions":[{"amount":2,"processId":"{{id}}"}]}"""
                                                |> String.replace "{{id}}" (Process.idToString packaging.id)
                                            )
                                                |> decodeJson (Query.decode db.processes)
                                                |> Result.map .consumptions
                                                |> Expect.equal (Ok (Just [ Consumption.consumption (Just (Amount.fromFloat 2)) packaging.id ]))
                                        )
                                    |> TestUtils.resultToExpectation
                        , test "should decode an explicit empty assembly operations list" <|
                            \() ->
                                """{"components":[],"assembly":{"operations":[]}}"""
                                    |> decodeJson (Query.decode db.processes)
                                    |> Result.map (.assembly >> .operations)
                                    |> Expect.equal (Ok (Just []))
                        , test "should decode explicitly disabled cooling" <|
                            \() ->
                                """{"components":[],"transportOptions":{"cooling":false}}"""
                                    |> decodeJson (Query.decode db.processes)
                                    |> Result.map (.transportOptions >> .cooling)
                                    |> Expect.equal (Ok (Just False))
                        ]
                    , describe "encoding"
                        [ test "should omit unspecified consumptions, cooling, and assembly operations when encoding" <|
                            \() ->
                                empty
                                    |> Query.encode
                                    |> Encode.encode 0
                                    |> Expect.all
                                        [ String.contains "\"consumptions\"" >> Expect.equal False
                                        , String.contains "\"cooling\"" >> Expect.equal False
                                        , String.contains "\"operations\"" >> Expect.equal False
                                        ]
                        , test "should encode an explicit empty consumptions list" <|
                            \() ->
                                { empty | consumptions = Just [] }
                                    |> Query.encode
                                    |> Encode.encode 0
                                    |> String.contains "\"consumptions\":[]"
                                    |> Expect.equal True
                        , test "should encode an explicit empty assembly operations list" <|
                            \() ->
                                { empty | assembly = { emptyAssembly | operations = Just [] } }
                                    |> Query.encode
                                    |> Encode.encode 0
                                    |> String.contains "\"operations\":[]"
                                    |> Expect.equal True
                        , test "should encode explicit cooling false" <|
                            \() ->
                                { empty | transportOptions = { defaultTransportOptions | cooling = Just False } }
                                    |> Query.encode
                                    |> Encode.encode 0
                                    |> String.contains "\"cooling\":false"
                                    |> Expect.equal True
                        ]
                    , test "should default product category assembly to an empty list when omitted" <|
                        \() ->
                            """[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test",
                                  "scope": "food2"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .assembly)
                                |> Expect.equal (Ok (Just []))
                    , test "should default product category consumptions to an empty list when omitted" <|
                        \() ->
                            """[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test",
                                  "scope": "food2"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .consumptions)
                                |> Expect.equal (Ok (Just []))
                    , test "should decode product category consumptions with optional amounts" <|
                        \() ->
                            Result.map2
                                (\refrigeration panCooking ->
                                    ("""[{
                                      "cooling": false,
                                      "consumptions": [
                                        { "processId": "{{refrigerationId}}" },
                                        { "amount": 5.5, "processId": "{{panCookingId}}" }
                                      ],
                                      "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                      "label": "Test",
                                      "scope": "food2"
                                    }]"""
                                        |> String.replace "{{refrigerationId}}" (Process.idToString refrigeration.id)
                                        |> String.replace "{{panCookingId}}" (Process.idToString panCooking.id)
                                    )
                                        |> Product.decodeListFromJsonString
                                        |> Result.map (List.head >> Maybe.map .consumptions)
                                        |> Expect.equal
                                            (Ok
                                                (Just
                                                    [ { amount = Nothing
                                                      , processId = refrigeration.id
                                                      }
                                                    , { amount = Just (Amount.fromFloat 5.5)
                                                      , processId = panCooking.id
                                                      }
                                                    ]
                                                )
                                            )
                                )
                                (GTU.findProcessByLabel requirements "Réfrigération")
                                (GTU.findProcessByLabel requirements "Cuisson à la poêle")
                                |> TestUtils.resultToExpectation
                    , test "should decode product category consumptions from process ids" <|
                        \() ->
                            Result.map2
                                (\refrigeration ovenCooking ->
                                    ("""[{
                                      "cooling": false,
                                      "consumptions": ["{{refrigerationId}}", "{{ovenCookingId}}"],
                                      "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                      "label": "Test category",
                                      "scope": "food2"
                                    }]"""
                                        |> String.replace "{{refrigerationId}}" (Process.idToString refrigeration.id)
                                        |> String.replace "{{ovenCookingId}}" (Process.idToString ovenCooking.id)
                                    )
                                        |> Product.decodeListFromJsonString
                                        |> Result.map (List.head >> Maybe.map .consumptions)
                                        |> Expect.equal
                                            (Ok
                                                (Just
                                                    [ { amount = Nothing
                                                      , processId = refrigeration.id
                                                      }
                                                    , { amount = Nothing
                                                      , processId = ovenCooking.id
                                                      }
                                                    ]
                                                )
                                            )
                                )
                                (GTU.findProcessByLabel requirements "Réfrigération")
                                (GTU.findProcessByLabel requirements "Cuisson au four")
                                |> TestUtils.resultToExpectation
                    , test "should decode product category assembly from process ids" <|
                        \() ->
                            GTU.findProcessByLabel requirements "Assemblage"
                                |> Result.map
                                    (\assemblage ->
                                        ("""[{
                                      "assembly": ["{{assemblageId}}"],
                                      "cooling": false,
                                      "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                      "label": "Test category",
                                      "scope": "veli"
                                    }]"""
                                            |> String.replace "{{assemblageId}}" (Process.idToString assemblage.id)
                                        )
                                            |> Product.decodeListFromJsonString
                                            |> Result.map (List.head >> Maybe.map .assembly)
                                            |> Expect.equal (Ok (Just [ assemblage.id ]))
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should default a missing deadstocks key to zero" <|
                        \() ->
                            """[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test category",
                                  "scope": "object"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .deadstocks)
                                |> Expect.equal (Ok (Just Split.zero))
                    , test "should decode a deadstocks percent" <|
                        \() ->
                            """[{
                                  "cooling": false,
                                  "deadstocks": 15,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test category",
                                  "scope": "object"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .deadstocks)
                                |> Expect.equal (Ok (Just Split.fifteen))
                    , test "should clear product, distribution, consumptions, assembly operations, and category cooling when unset" <|
                        \() ->
                            requirements.db.products
                                |> List.head
                                |> Result.fromMaybe "no product categories in test db"
                                |> Result.map
                                    (\categoryProduct ->
                                        empty
                                            |> Query.updateProduct (Just categoryProduct)
                                            |> Query.updateProduct Nothing
                                            |> Expect.all
                                                [ .product >> Expect.equal Nothing
                                                , .assembly >> .operations >> Expect.equal Nothing
                                                , .distribution >> Expect.equal Nothing
                                                , .consumptions >> Expect.equal Nothing
                                                , .transportOptions >> .cooling >> Expect.equal Nothing
                                                ]
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should reset product category-dependent fields to Nothing when selecting a product" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\categoryProduct ->
                                        empty
                                            |> Query.updateProduct (Just categoryProduct)
                                            |> Expect.all
                                                [ .product >> Expect.equal (Just categoryProduct.id)
                                                , .assembly >> .operations >> Expect.equal Nothing
                                                , .consumptions >> Expect.equal Nothing
                                                , .distribution >> Expect.equal Nothing
                                                , .transportOptions >> .cooling >> Expect.equal Nothing
                                                ]
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should apply category default consumptions when selecting a product" <|
                        \() ->
                            Result.map2
                                (\categoryProduct refrigeration ->
                                    empty
                                        |> Query.updateProduct (Just categoryProduct)
                                        |> Query.getConsumptions requirements
                                        |> List.map .processId
                                        |> Expect.equal [ refrigeration.id ]
                                )
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                (GTU.findProcessByLabel requirements "Réfrigération")
                                |> TestUtils.resultToExpectation
                    , test "should replace resolved consumptions when selecting another product category" <|
                        \() ->
                            Result.map2
                                (\charcuterie frozen ->
                                    empty
                                        |> Query.updateProduct (Just charcuterie)
                                        |> Query.updateProduct (Just frozen)
                                        |> Query.getConsumptions requirements
                                        |> List.map .processId
                                        |> Expect.equal (List.map .processId frozen.consumptions)
                                )
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                (GTU.findProductCategoryByLabel requirements "Produits congelés")
                                |> TestUtils.resultToExpectation
                    , test "should not reset explicit consumptions when re-selecting the same product" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\categoryProduct ->
                                        empty
                                            |> Query.updateProduct (Just categoryProduct)
                                            |> (\query -> { query | consumptions = Just [] })
                                            |> Query.updateProduct (Just categoryProduct)
                                            |> .consumptions
                                            |> Expect.equal (Just [])
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should let an explicit consumptions list take precedence over the category" <|
                        \() ->
                            Result.map2
                                (\charcuterie ovenCooking ->
                                    { empty
                                        | consumptions = Just [ Consumption.consumption Nothing ovenCooking.id ]
                                        , product = Just charcuterie.id
                                    }
                                        |> Query.getConsumptions requirements
                                        |> List.map .processId
                                        |> Expect.equal [ ovenCooking.id ]
                                )
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                (GTU.findProcessByLabel requirements "Cuisson au four")
                                |> TestUtils.resultToExpectation
                    , test "should let an explicit empty consumptions list take precedence over the category" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\charcuterie ->
                                        { empty
                                            | consumptions = Just []
                                            , product = Just charcuterie.id
                                        }
                                            |> Query.getConsumptions requirements
                                            |> Expect.equal []
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should resolve no consumptions when product and query are unspecified" <|
                        \() ->
                            empty
                                |> Query.getConsumptions requirements
                                |> Expect.equal []
                    , test "should preserve explicit consumptions so deleting them all does not leverage category defaults" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\charcuterie ->
                                        empty
                                            |> Query.updateProduct (Just charcuterie)
                                            |> Query.removeConsumption requirements 0
                                            |> Expect.all
                                                [ .consumptions >> Expect.equal (Just [])
                                                , Query.getConsumptions requirements >> Expect.equal []
                                                ]
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should preserve category consumptions when adding one" <|
                        \() ->
                            Result.map2
                                (\charcuterie ovenCooking ->
                                    empty
                                        |> Query.updateProduct (Just charcuterie)
                                        |> Query.addConsumption requirements ovenCooking
                                        |> Query.getConsumptions requirements
                                        |> List.map .processId
                                        |> Expect.equal (List.map .processId charcuterie.consumptions ++ [ ovenCooking.id ])
                                )
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                (GTU.findProcessByLabel requirements "Cuisson au four")
                                |> TestUtils.resultToExpectation
                    , test "should not update the amount of a productmassdependent consumption" <|
                        \() ->
                            Result.map2
                                (\charcuterie refrigeration ->
                                    empty
                                        |> Query.updateProduct (Just charcuterie)
                                        |> Query.updateConsumptionAmount requirements 0 (Amount.fromFloat 3)
                                        |> .consumptions
                                        |> Expect.equal (Just [ Consumption.consumption Nothing refrigeration.id ])
                                )
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                (GTU.findProcessByLabel requirements "Réfrigération")
                                |> TestUtils.resultToExpectation
                    , test "should update a non-productmassdependent consumption amount" <|
                        \() ->
                            GTU.findProcessByLabel requirements "Sachet en plastique (PE) flow pack et étui carton pour pizza, réfrigérée - 380g"
                                |> Result.map
                                    (\packaging ->
                                        { empty
                                            | consumptions = Just [ Consumption.consumption (Just (Amount.fromFloat 1)) packaging.id ]
                                        }
                                            |> Query.updateConsumptionAmount requirements 0 (Amount.fromFloat 3)
                                            |> .consumptions
                                            |> Expect.equal (Just [ Consumption.consumption (Just (Amount.fromFloat 3)) packaging.id ])
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should apply category default assembly operations when selecting a product" <|
                        \() ->
                            Result.map2
                                (\categoryProduct assemblage ->
                                    empty
                                        |> Query.updateProduct (Just categoryProduct)
                                        |> Query.getAssemblyOperations requirements
                                        |> Expect.equal [ assemblage.id ]
                                )
                                (GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                                (GTU.findProcessByLabel requirements "Assemblage")
                                |> TestUtils.resultToExpectation
                    , test "should replace resolved assembly operations when selecting another product category" <|
                        \() ->
                            Result.map2
                                (\bikes charcuterie ->
                                    empty
                                        |> Query.updateProduct (Just bikes)
                                        |> Query.updateProduct (Just charcuterie)
                                        |> Expect.all
                                            [ .assembly >> .operations >> Expect.equal Nothing
                                            , Query.getAssemblyOperations requirements >> Expect.equal []
                                            ]
                                )
                                (GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                |> TestUtils.resultToExpectation
                    , test "should not reset explicit assembly operations when re-selecting the same product" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg"
                                |> Result.map
                                    (\categoryProduct ->
                                        empty
                                            |> Query.updateProduct (Just categoryProduct)
                                            |> (\({ assembly } as query) ->
                                                    { query | assembly = { assembly | operations = Just [] } }
                                               )
                                            |> Query.updateProduct (Just categoryProduct)
                                            |> .assembly
                                            |> .operations
                                            |> Expect.equal (Just [])
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should let an explicit assembly operations list take precedence over the category" <|
                        \() ->
                            Result.map2
                                (\bikes regulatoryAssemblage ->
                                    { empty
                                        | assembly = { emptyAssembly | operations = Just [ regulatoryAssemblage.id ] }
                                        , product = Just bikes.id
                                    }
                                        |> Query.getAssemblyOperations requirements
                                        |> Expect.equal [ regulatoryAssemblage.id ]
                                )
                                (GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                                (GTU.findProcessByLabel requirements "Assemblage - calcul réglementaire Score Environnemental VE")
                                |> TestUtils.resultToExpectation
                    , test "should let an explicit empty assembly operations list take precedence over the category" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg"
                                |> Result.map
                                    (\bikes ->
                                        { empty
                                            | assembly = { emptyAssembly | operations = Just [] }
                                            , product = Just bikes.id
                                        }
                                            |> Query.getAssemblyOperations requirements
                                            |> Expect.equal []
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should resolve no assembly operations when product and query are unspecified" <|
                        \() ->
                            empty
                                |> Query.getAssemblyOperations requirements
                                |> Expect.equal []
                    , test "should preserve explicit assembly operations so deleting them all does not leverage category defaults" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg"
                                |> Result.map
                                    (\bikes ->
                                        empty
                                            |> Query.updateProduct (Just bikes)
                                            |> Query.removeAssemblyOperation requirements 0
                                            |> Expect.all
                                                [ .assembly >> .operations >> Expect.equal (Just [])
                                                , Query.getAssemblyOperations requirements >> Expect.equal []
                                                ]
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should preserve category assembly operations when adding one" <|
                        \() ->
                            Result.map2
                                (\bikes regulatoryAssemblage ->
                                    empty
                                        |> Query.updateProduct (Just bikes)
                                        |> Query.addAssemblyOperation requirements regulatoryAssemblage
                                        |> Query.getAssemblyOperations requirements
                                        |> Expect.equal (bikes.assembly ++ [ regulatoryAssemblage.id ])
                                )
                                (GTU.findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                                (GTU.findProcessByLabel requirements "Assemblage - calcul réglementaire Score Environnemental VE")
                                |> TestUtils.resultToExpectation
                    , test "should use product category cooling when the query doesn't set it" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\charcuterie ->
                                        empty
                                            |> Query.updateProduct (Just charcuterie)
                                            |> Query.getTransportCooling requirements
                                            |> Expect.equal True
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should let an explicit cooling value have precedence over product category defaults" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\charcuterie ->
                                        empty
                                            |> Query.updateProduct (Just charcuterie)
                                            |> Query.setTransportCooling False
                                            |> Query.getTransportCooling requirements
                                            |> Expect.equal False
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should disable product category cooling when the query doesn't set it" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Céréales brutes"
                                |> Result.map
                                    (\cereals ->
                                        empty
                                            |> Query.updateProduct (Just cereals)
                                            |> Query.getTransportCooling requirements
                                            |> Expect.equal False
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should resolve product category distribution when the query doesn't set it" <|
                        \() ->
                            GTU.findProductCategoryByLabel requirements "Charcuterie"
                                |> Result.map
                                    (\charcuterie ->
                                        empty
                                            |> Query.updateProduct (Just charcuterie)
                                            |> Query.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                            |> Expect.equal charcuterie.distribution
                                    )
                                |> TestUtils.resultToExpectation
                    , test "should let explicit distribution taking precedence over product category value" <|
                        \() ->
                            Result.map2
                                (\charcuterie frozen ->
                                    empty
                                        |> Query.updateProduct (Just charcuterie)
                                        |> Query.updateDistribution frozen.distribution
                                        |> Query.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> Expect.equal frozen.distribution
                                )
                                (GTU.findProductCategoryByLabel requirements "Charcuterie")
                                (GTU.findProductCategoryByLabel requirements "Produits congelés")
                                |> TestUtils.resultToExpectation
                    , test "should reject a query carrying an unknown product id" <|
                        \() ->
                            Product.idFromString GTU.nonExistentUuid
                                |> Result.andThen
                                    (\id ->
                                        { empty | product = Just id }
                                            |> Query.validate requirements
                                    )
                                |> expectResultErrorContains "Catégorie de produit introuvable"
                    , test "should reject a query with an invalid product uuid" <|
                        \() ->
                            """{"components":[],"product":"not-a-uuid"}"""
                                |> decodeJson (Query.decode db.processes)
                                |> Expect.err
                    , test "should fall back to the sectored default distribution process when product is unset" <|
                        \() ->
                            empty
                                |> Query.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                |> Expect.equal
                                    (requirements.config.distribution.defaultProcess
                                        |> Sector.dictGetMaybe (Sector.Generic Sector.Food2)
                                        |> Maybe.map .id
                                    )
                    , test "should not fall back to a sectored default distribution process from another sector" <|
                        \() ->
                            empty
                                |> Query.getDistributionProcessId requirements
                                |> Expect.equal Nothing
                    ]
                ]
            )
        ]
