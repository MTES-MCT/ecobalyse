module Data.Generic.QueryTest exposing (..)

import Data.Country.Code as CountryCode
import Data.Generic.Amount as Amount
import Data.Generic.Consumption as Consumption
import Data.Generic.Item as Item
import Data.Generic.ProductCategory as Product
import Data.Generic.Query as Query
    exposing
        ( defaultTransportOptions
        , emptyAssembly
        , emptyQuery
        )
import Data.Process as Process
import Data.Sector as Sector
import Data.Split as Split
import Data.Unit as Unit
import Expect
import GenericFixtures
import GenericTestUtils
    exposing
        ( createTestRequirements
        , findProcessByLabel
        , findProductCategoryByLabel
        , nonExistentUuid
        , updateRequirementsProcess
        )
import Json.Encode as Encode
import Test exposing (..)
import TestUtils
    exposing
        ( decodeJson
        , decodeJsonThen
        , expectResultErrorContains
        , expectStringContains
        , it
        , itFromResult
        , itFromResult2
        , suiteFromResult
        , suiteFromResult4
        , suiteWithDb
        )


suite : Test
suite =
    suiteWithDb "Data.Generic.Query" <|
        \db ->
            let
                fixtures =
                    GenericFixtures.fixtures db
            in
            [ suiteFromResult "setupRequirements"
                (createTestRequirements db)
                (\requirements ->
                    [ it "queryToString with an empty query"
                        (Query.queryToString db emptyQuery
                            |> Expect.equal (Ok "")
                        )
                    , itFromResult "queryToString with a product category"
                        (List.head db.products
                            |> Result.fromMaybe "No product categories in db"
                            |> Result.andThen
                                (\product ->
                                    { emptyQuery | product = Just product.id }
                                        |> Query.queryToString db
                                        |> Result.map (\description -> ( product.label, description ))
                                )
                        )
                        (\( label, description ) -> Expect.equal label description)
                    , suiteFromResult "queryToString with items, assembly, packaging, distribution and consumption"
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
                            |> decodeJsonThen (Query.decodeQuery db.processes) (Query.queryToString db)
                        )
                        (\description ->
                            [ it "should have the expected items description"
                                (description
                                    |> expectStringContains "1 Pied 70 cm (plein bois) [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]"
                                )
                            , it "should have the expected assembly description"
                                (description
                                    |> expectStringContains "Assemblage (France)\u{00A0}: Fake assembly process"
                                )
                            , it "should have the expected packaging description"
                                (description
                                    |> expectStringContains "Emballage\u{00A0}: 2Item(s) Sachet en plastique (PP) pour chips - 150g - Proxy"
                                )
                            , it "should have the expected distribution description"
                                (description
                                    |> expectStringContains "Distribution\u{00A0}: Vente au détail\u{202F}: produit sec"
                                )
                            , it "should have the expected consumption description"
                                (description
                                    |> expectStringContains "Consommation\u{00A0}: 1kWh Electricité basse tension, France"
                                )
                            ]
                        )
                    , let
                        query =
                            { emptyQuery
                                | assembly =
                                    { country = Just CountryCode.france
                                    , operations = Nothing
                                    }
                            }
                      in
                      describe "mapItems"
                        [ it "should reset the assembly country when mapItems empties the list"
                            (query
                                |> Query.mapItems (always [])
                                |> .assembly
                                |> .country
                                |> Expect.equal Nothing
                            )
                        , it "should preserve the assembly country when mapItems keeps the list"
                            (query
                                |> Query.mapItems (always [ Item.createItem Nothing ])
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                            )
                        ]
                    , let
                        query =
                            { emptyQuery
                                | assembly =
                                    { country = Just CountryCode.france
                                    , operations = Nothing
                                    }
                            }
                      in
                      describe "setQueryItems"
                        [ it "should preserve the assembly country for a single item"
                            (query
                                |> Query.setQueryItems [ Item.createItem Nothing ]
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                            )
                        , it "should preserve the assembly country for multiple items"
                            (query
                                |> Query.setQueryItems [ Item.createItem Nothing, Item.createItem Nothing ]
                                |> .assembly
                                |> .country
                                |> Expect.equal (Just CountryCode.france)
                            )
                        , it "should reset the assembly country when the list becomes empty"
                            (query
                                |> Query.setQueryItems []
                                |> .assembly
                                |> .country
                                |> Expect.equal Nothing
                            )
                        ]
                    , suiteFromResult4 "validateQuery"
                        -- Non-existing process
                        (Process.idFromString nonExistentUuid)
                        -- Steel process
                        fixtures.steel
                        -- Sawing process
                        fixtures.sawing
                        -- Dry distribution process
                        fixtures.dryDistribution
                        -- Tests
                        (\nonExistingProcessId steelProcess sawingProcess dryDistributionProcess ->
                            [ describe "amount validation"
                                [ it "should reject a non-positive amount" <|
                                    ({ emptyQuery
                                        | consumptions =
                                            Just [ Consumption.consumption (Just (Amount.fromFloat -1)) steelProcess.id ]
                                     }
                                        |> Query.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains "Une quantité doit être supérieure ou égale à zéro"
                                    )
                                ]
                            , describe "distribution validation"
                                [ it "should accept a distribution process" <|
                                    (emptyQuery
                                        |> Query.updateDistribution (Just dryDistributionProcess.id)
                                        |> Query.validateQuery requirements
                                        |> Expect.ok
                                    )
                                , it "should reject a distribution referencing a missing process" <|
                                    (emptyQuery
                                        |> Query.updateDistribution (Just nonExistingProcessId)
                                        |> Query.validateQuery requirements
                                        |> expectResultErrorContains "Procédé introuvable par id"
                                    )
                                , it "should reject a distribution referencing a process that is not a distribution" <|
                                    (emptyQuery
                                        |> Query.updateDistribution (Just sawingProcess.id)
                                        |> Query.validateQuery requirements
                                        |> expectResultErrorContains "Le procédé n'est pas une distribution"
                                    )
                                , it "should reject a distribution referencing a process that does not accept a volume" <|
                                    (emptyQuery
                                        |> Query.updateDistribution (Just dryDistributionProcess.id)
                                        |> Query.validateQuery
                                            (requirements
                                                |> updateRequirementsProcess dryDistributionProcess
                                                    (\p -> { p | unit = Process.SquareMeter })
                                            )
                                        |> expectResultErrorContains "Le procédé de distribution doit accepter un volume"
                                    )
                                , it "should reject a distribution referencing a process with the wrong sector" <|
                                    (emptyQuery
                                        |> Query.updateDistribution (Just dryDistributionProcess.id)
                                        |> Query.validateQuery
                                            (requirements
                                                |> updateRequirementsProcess dryDistributionProcess
                                                    (\p -> { p | sectors = [] })
                                            )
                                        |> expectResultErrorContains
                                            ("Le procédé "
                                                ++ Process.idToString dryDistributionProcess.id
                                                ++ " n'est pas disponible pour le périmètre "
                                                ++ Sector.toLabel (Sector.Generic Sector.Object)
                                            )
                                    )
                                ]
                            , describe "durability validation"
                                (let
                                    validateDurability sector durability =
                                        emptyQuery
                                            |> Query.updateDurability (Unit.ratio durability)
                                            |> Query.validateQuery { requirements | sector = Sector.Generic sector }
                                 in
                                 [ it "should accept a durability param enabled by config"
                                    (validateDurability Sector.Object 1.42
                                        |> Expect.ok
                                    )
                                 , it "should reject a durability param disabled by config"
                                    (validateDurability Sector.Food2 1.42
                                        |> expectResultErrorContains
                                            ("La durabilité n'est pas activée pour le périmètre "
                                                ++ Sector.toLabel (Sector.Generic Sector.Food2)
                                            )
                                    )
                                 , it "should accept durability at the default bounds for object"
                                    (validateDurability Sector.Object 0.5
                                        |> Expect.ok
                                    )
                                 , it "should accept durability at the default upper bound for object"
                                    (validateDurability Sector.Object 1.5
                                        |> Expect.ok
                                    )
                                 , it "should reject durability below the default bounds for object"
                                    (validateDurability Sector.Object 0.49
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should reject durability above the default bounds for object"
                                    (validateDurability Sector.Object 1.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should accept durability at the default bounds for veli"
                                    (validateDurability Sector.Veli 0.5
                                        |> Expect.ok
                                    )
                                 , it "should accept durability at the default upper bound for veli"
                                    (validateDurability Sector.Veli 1.5
                                        |> Expect.ok
                                    )
                                 , it "should reject durability below the default bounds for veli"
                                    (validateDurability Sector.Veli 0.49
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should reject durability above the default bounds for veli"
                                    (validateDurability Sector.Veli 1.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 1.5"
                                    )
                                 , it "should accept durability at the apparel bounds"
                                    (validateDurability Sector.Apparel 0.67
                                        |> Expect.ok
                                    )
                                 , it "should accept durability at the apparel upper bound"
                                    (validateDurability Sector.Apparel 1.45
                                        |> Expect.ok
                                    )
                                 , it "should reject durability below the apparel bounds"
                                    (validateDurability Sector.Apparel 0.66
                                        |> expectResultErrorContains "compris(e) entre 0.67 et 1.45"
                                    )
                                 , it "should reject durability above the apparel bounds"
                                    (validateDurability Sector.Apparel 1.46
                                        |> expectResultErrorContains "compris(e) entre 0.67 et 1.45"
                                    )
                                 , it "should accept durability at the furniture upper bound"
                                    (validateDurability Sector.Furniture 2.5
                                        |> Expect.ok
                                    )
                                 , it "should reject durability above the furniture bounds"
                                    (validateDurability Sector.Furniture 2.51
                                        |> expectResultErrorContains "compris(e) entre 0.5 et 2.5"
                                    )
                                 ]
                                )
                            , describe "process validation"
                                [ it "should reject a consumption referencing a missing process" <|
                                    ({ emptyQuery
                                        | consumptions =
                                            Just [ Consumption.consumption (Just (Amount.fromFloat 1)) nonExistingProcessId ]
                                     }
                                        |> Query.validateQuery requirements
                                        |> expectResultErrorContains ("Aucun procédé scopé Objets avec cet id: " ++ Process.idToString nonExistingProcessId)
                                    )
                                , it "should reject a consumption referencing a process with the wrong sector" <|
                                    ({ emptyQuery
                                        | consumptions =
                                            -- Note: the sawing process isn't sectored for Food2
                                            Just [ Consumption.consumption (Just (Amount.fromFloat 1)) sawingProcess.id ]
                                     }
                                        |> Query.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains ("Aucun procédé scopé Alimentaire BÉTA avec cet id: " ++ Process.idToString sawingProcess.id)
                                    )
                                , itFromResult "should reject a productmassdependent consumption with an amount"
                                    (findProcessByLabel requirements "Cuisson au four")
                                    (\oven ->
                                        { emptyQuery
                                            | consumptions = Just [ Consumption.consumption (Just (Amount.fromFloat 1)) oven.id ]
                                        }
                                            |> Query.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                            |> expectResultErrorContains "le champ amount n'est pas accepté"
                                    )
                                , itFromResult "should reject a non-productmassdependent consumption without an amount"
                                    (Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                        |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                    )
                                    (\packaging ->
                                        { emptyQuery
                                            | consumptions = Just [ Consumption.consumption Nothing packaging.id ]
                                        }
                                            |> Query.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                            |> expectResultErrorContains "le champ amount est requis"
                                    )
                                , it "should reject a packaging referencing a missing process" <|
                                    ({ emptyQuery
                                        | packagings =
                                            [ Query.packaging (Amount.fromFloat 1) nonExistingProcessId
                                            ]
                                     }
                                        |> Query.validateQuery requirements
                                        |> expectResultErrorContains ("Aucun procédé scopé Objets avec cet id: " ++ Process.idToString nonExistingProcessId)
                                    )
                                , it "should reject a packaging referencing a process with the wrong sector" <|
                                    ({ emptyQuery
                                        | packagings =
                                            -- Note: the sawing process isn't sectored for Food2
                                            [ Query.packaging (Amount.fromFloat 1) sawingProcess.id
                                            ]
                                     }
                                        |> Query.validateQuery { requirements | sector = Sector.Generic Sector.Food2 }
                                        |> expectResultErrorContains ("Aucun procédé scopé Alimentaire BÉTA avec cet id: " ++ Process.idToString sawingProcess.id)
                                    )
                                ]
                            ]
                        )
                    , describe "optional product category"
                        [ describe "decoding"
                            [ it "should decode a query with no product field defined" <|
                                ("""{"components":[]}"""
                                    |> decodeJson (Query.decodeQuery db.processes)
                                    |> Result.map .product
                                    |> Expect.equal (Ok Nothing)
                                )
                            , it "should decode omitted consumptions, cooling, and assembly operations as unspecified" <|
                                ("""{"components":[]}"""
                                    |> decodeJson (Query.decodeQuery db.processes)
                                    |> Result.map
                                        (\query ->
                                            ( query.consumptions
                                            , query.transportOptions.cooling
                                            , query.assembly.operations
                                            )
                                        )
                                    |> Expect.equal (Ok ( Nothing, Nothing, Nothing ))
                                )
                            , it "should decode an explicit empty consumptions list" <|
                                ("""{"components":[],"consumptions":[]}"""
                                    |> decodeJson (Query.decodeQuery db.processes)
                                    |> Result.map .consumptions
                                    |> Expect.equal (Ok (Just []))
                                )
                            , itFromResult "should decode a productmassdependent consumption as a uuid"
                                (findProcessByLabel requirements "Cuisson au four")
                                (\oven ->
                                    ("""{"components":[],"consumptions":["{{id}}"]}"""
                                        |> String.replace "{{id}}" (Process.idToString oven.id)
                                    )
                                        |> decodeJson (Query.decodeQuery db.processes)
                                        |> Result.map .consumptions
                                        |> Expect.equal (Ok (Just [ Consumption.consumption Nothing oven.id ]))
                                )
                            , itFromResult "should decode a productmassdependent consumption as an object without amount"
                                (findProcessByLabel requirements "Cuisson au four")
                                (\oven ->
                                    ("""{"components":[],"consumptions":[{"processId":"{{id}}"}]}"""
                                        |> String.replace "{{id}}" (Process.idToString oven.id)
                                    )
                                        |> decodeJson (Query.decodeQuery db.processes)
                                        |> Result.map .consumptions
                                        |> Expect.equal (Ok (Just [ Consumption.consumption Nothing oven.id ]))
                                )
                            , itFromResult "should reject a productmassdependent consumption with an amount"
                                (findProcessByLabel requirements "Cuisson au four")
                                (\oven ->
                                    ("""{"components":[],"consumptions":[{"amount":1,"processId":"{{id}}"}]}"""
                                        |> String.replace "{{id}}" (Process.idToString oven.id)
                                    )
                                        |> decodeJson (Query.decodeQuery db.processes)
                                        |> expectResultErrorContains "le champ amount n'est pas accepté"
                                )
                            , itFromResult "should reject a non-productmassdependent consumption without an amount"
                                (Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                    |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                )
                                (\packaging ->
                                    ("""{"components":[],"consumptions":["{{id}}"]}"""
                                        |> String.replace "{{id}}" (Process.idToString packaging.id)
                                    )
                                        |> decodeJson (Query.decodeQuery db.processes)
                                        |> expectResultErrorContains "le champ amount est requis"
                                )
                            , itFromResult "should decode a non-productmassdependent consumption with an amount"
                                (Process.idFromString "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c"
                                    |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                                )
                                (\packaging ->
                                    ("""{"components":[],"consumptions":[{"amount":2,"processId":"{{id}}"}]}"""
                                        |> String.replace "{{id}}" (Process.idToString packaging.id)
                                    )
                                        |> decodeJson (Query.decodeQuery db.processes)
                                        |> Result.map .consumptions
                                        |> Expect.equal (Ok (Just [ Consumption.consumption (Just (Amount.fromFloat 2)) packaging.id ]))
                                )
                            , it "should decode an explicit empty assembly operations list" <|
                                ("""{"components":[],"assembly":{"operations":[]}}"""
                                    |> decodeJson (Query.decodeQuery db.processes)
                                    |> Result.map (.assembly >> .operations)
                                    |> Expect.equal (Ok (Just []))
                                )
                            , it "should decode explicitly disabled cooling" <|
                                ("""{"components":[],"transportOptions":{"cooling":false}}"""
                                    |> decodeJson (Query.decodeQuery db.processes)
                                    |> Result.map (.transportOptions >> .cooling)
                                    |> Expect.equal (Ok (Just False))
                                )
                            ]
                        , describe "encoding"
                            [ it "should omit unspecified consumptions, cooling, and assembly operations when encoding" <|
                                (emptyQuery
                                    |> Query.encodeQuery
                                    |> Encode.encode 0
                                    |> Expect.all
                                        [ String.contains "\"consumptions\"" >> Expect.equal False
                                        , String.contains "\"cooling\"" >> Expect.equal False
                                        , String.contains "\"operations\"" >> Expect.equal False
                                        ]
                                )
                            , it "should encode an explicit empty consumptions list" <|
                                ({ emptyQuery | consumptions = Just [] }
                                    |> Query.encodeQuery
                                    |> Encode.encode 0
                                    |> String.contains "\"consumptions\":[]"
                                    |> Expect.equal True
                                )
                            , it "should encode an explicit empty assembly operations list" <|
                                ({ emptyQuery | assembly = { emptyAssembly | operations = Just [] } }
                                    |> Query.encodeQuery
                                    |> Encode.encode 0
                                    |> String.contains "\"operations\":[]"
                                    |> Expect.equal True
                                )
                            , it "should encode explicit cooling false" <|
                                ({ emptyQuery | transportOptions = { defaultTransportOptions | cooling = Just False } }
                                    |> Query.encodeQuery
                                    |> Encode.encode 0
                                    |> String.contains "\"cooling\":false"
                                    |> Expect.equal True
                                )
                            ]
                        , it "should default product category assembly to an empty list when omitted" <|
                            ("""[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test",
                                  "scope": "food2"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .assembly)
                                |> Expect.equal (Ok (Just []))
                            )
                        , it "should default product category consumptions to an empty list when omitted" <|
                            ("""[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test",
                                  "scope": "food2"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .consumptions)
                                |> Expect.equal (Ok (Just []))
                            )
                        , itFromResult2 "should decode product category consumptions with optional amounts"
                            (findProcessByLabel requirements "Réfrigération")
                            (findProcessByLabel requirements "Cuisson à la poêle")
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
                        , itFromResult2 "should decode product category consumptions from process ids"
                            (findProcessByLabel requirements "Réfrigération")
                            (findProcessByLabel requirements "Cuisson au four")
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
                        , itFromResult "should decode product category assembly from process ids"
                            (findProcessByLabel requirements "Assemblage")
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
                        , it "should default a missing deadstocks key to zero" <|
                            ("""[{
                                  "cooling": false,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test category",
                                  "scope": "object"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .deadstocks)
                                |> Expect.equal (Ok (Just Split.zero))
                            )
                        , it "should decode a deadstocks percent" <|
                            ("""[{
                                  "cooling": false,
                                  "deadstocks": 15,
                                  "id": "5fad4e70-5736-552d-a686-97e4fb627c37",
                                  "label": "Test category",
                                  "scope": "object"
                                }]"""
                                |> Product.decodeListFromJsonString
                                |> Result.map (List.head >> Maybe.map .deadstocks)
                                |> Expect.equal (Ok (Just Split.fifteen))
                            )
                        , itFromResult "should clear product, distribution, consumptions, assembly operations, and category cooling when unset"
                            (requirements.db.products |> List.head |> Result.fromMaybe "no product categories in test db")
                            (\categoryProduct ->
                                emptyQuery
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
                        , itFromResult "should reset product category-dependent fields to Nothing when selecting a product"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> Expect.all
                                        [ .product >> Expect.equal (Just categoryProduct.id)
                                        , .assembly >> .operations >> Expect.equal Nothing
                                        , .consumptions >> Expect.equal Nothing
                                        , .distribution >> Expect.equal Nothing
                                        , .transportOptions >> .cooling >> Expect.equal Nothing
                                        ]
                            )
                        , itFromResult2 "should apply category default consumptions when selecting a product"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Réfrigération")
                            (\categoryProduct refrigeration ->
                                emptyQuery
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> Query.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal [ refrigeration.id ]
                            )
                        , itFromResult2 "should replace resolved consumptions when selecting another product category"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProductCategoryByLabel requirements "Produits congelés")
                            (\charcuterie frozen ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.updateProduct (Just frozen)
                                    |> Query.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal (List.map .processId frozen.consumptions)
                            )
                        , itFromResult "should not reset explicit consumptions when re-selecting the same product"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> (\query -> { query | consumptions = Just [] })
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> .consumptions
                                    |> Expect.equal (Just [])
                            )
                        , itFromResult2 "should let an explicit consumptions list take precedence over the category"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Cuisson au four")
                            (\charcuterie ovenCooking ->
                                { emptyQuery
                                    | consumptions = Just [ Consumption.consumption Nothing ovenCooking.id ]
                                    , product = Just charcuterie.id
                                }
                                    |> Query.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal [ ovenCooking.id ]
                            )
                        , itFromResult "should let an explicit empty consumptions list take precedence over the category"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                { emptyQuery
                                    | consumptions = Just []
                                    , product = Just charcuterie.id
                                }
                                    |> Query.getConsumptions requirements
                                    |> Expect.equal []
                            )
                        , it "should resolve no consumptions when product and query are unspecified" <|
                            (emptyQuery
                                |> Query.getConsumptions requirements
                                |> Expect.equal []
                            )
                        , itFromResult "should preserve explicit consumptions so deleting them all does not leverage category defaults"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.removeConsumption requirements 0
                                    |> Expect.all
                                        [ .consumptions >> Expect.equal (Just [])
                                        , Query.getConsumptions requirements >> Expect.equal []
                                        ]
                            )
                        , itFromResult2 "should preserve category consumptions when adding one"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Cuisson au four")
                            (\charcuterie ovenCooking ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.addConsumption requirements ovenCooking
                                    |> Query.getConsumptions requirements
                                    |> List.map .processId
                                    |> Expect.equal (List.map .processId charcuterie.consumptions ++ [ ovenCooking.id ])
                            )
                        , itFromResult2 "should not update the amount of a productmassdependent consumption"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProcessByLabel requirements "Réfrigération")
                            (\charcuterie refrigeration ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.updateConsumptionAmount requirements 0 (Amount.fromFloat 3)
                                    |> .consumptions
                                    |> Expect.equal (Just [ Consumption.consumption Nothing refrigeration.id ])
                            )
                        , itFromResult "should update a non-productmassdependent consumption amount"
                            (findProcessByLabel requirements "Sachet en plastique (PE) flow pack et étui carton pour pizza, réfrigérée - 380g")
                            (\packaging ->
                                { emptyQuery
                                    | consumptions = Just [ Consumption.consumption (Just (Amount.fromFloat 1)) packaging.id ]
                                }
                                    |> Query.updateConsumptionAmount requirements 0 (Amount.fromFloat 3)
                                    |> .consumptions
                                    |> Expect.equal (Just [ Consumption.consumption (Just (Amount.fromFloat 3)) packaging.id ])
                            )
                        , itFromResult2 "should apply category default assembly operations when selecting a product"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProcessByLabel requirements "Assemblage")
                            (\categoryProduct assemblage ->
                                emptyQuery
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> Query.getAssemblyOperations requirements
                                    |> Expect.equal [ assemblage.id ]
                            )
                        , itFromResult2 "should replace resolved assembly operations when selecting another product category"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\bikes charcuterie ->
                                emptyQuery
                                    |> Query.updateProduct (Just bikes)
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Expect.all
                                        [ .assembly >> .operations >> Expect.equal Nothing
                                        , Query.getAssemblyOperations requirements >> Expect.equal []
                                        ]
                            )
                        , itFromResult "should not reset explicit assembly operations when re-selecting the same product"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (\categoryProduct ->
                                emptyQuery
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> (\({ assembly } as query) ->
                                            { query | assembly = { assembly | operations = Just [] } }
                                       )
                                    |> Query.updateProduct (Just categoryProduct)
                                    |> .assembly
                                    |> .operations
                                    |> Expect.equal (Just [])
                            )
                        , itFromResult2 "should let an explicit assembly operations list take precedence over the category"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProcessByLabel requirements "Assemblage - calcul réglementaire Score Environnemental VE")
                            (\bikes regulatoryAssemblage ->
                                { emptyQuery
                                    | assembly = { emptyAssembly | operations = Just [ regulatoryAssemblage.id ] }
                                    , product = Just bikes.id
                                }
                                    |> Query.getAssemblyOperations requirements
                                    |> Expect.equal [ regulatoryAssemblage.id ]
                            )
                        , itFromResult "should let an explicit empty assembly operations list take precedence over the category"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (\bikes ->
                                { emptyQuery
                                    | assembly = { emptyAssembly | operations = Just [] }
                                    , product = Just bikes.id
                                }
                                    |> Query.getAssemblyOperations requirements
                                    |> Expect.equal []
                            )
                        , it "should resolve no assembly operations when product and query are unspecified" <|
                            (emptyQuery
                                |> Query.getAssemblyOperations requirements
                                |> Expect.equal []
                            )
                        , itFromResult "should preserve explicit assembly operations so deleting them all does not leverage category defaults"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (\bikes ->
                                emptyQuery
                                    |> Query.updateProduct (Just bikes)
                                    |> Query.removeAssemblyOperation requirements 0
                                    |> Expect.all
                                        [ .assembly >> .operations >> Expect.equal (Just [])
                                        , Query.getAssemblyOperations requirements >> Expect.equal []
                                        ]
                            )
                        , itFromResult2 "should preserve category assembly operations when adding one"
                            (findProductCategoryByLabel requirements "VAEs de moins de 100kg")
                            (findProcessByLabel requirements "Assemblage - calcul réglementaire Score Environnemental VE")
                            (\bikes regulatoryAssemblage ->
                                emptyQuery
                                    |> Query.updateProduct (Just bikes)
                                    |> Query.addAssemblyOperation requirements regulatoryAssemblage
                                    |> Query.getAssemblyOperations requirements
                                    |> Expect.equal (bikes.assembly ++ [ regulatoryAssemblage.id ])
                            )
                        , itFromResult "should use product category cooling when the query doesn't set it"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.getTransportCooling requirements
                                    |> Expect.equal True
                            )
                        , itFromResult "should let an explicit cooling value have precedence over product category defaults"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.setTransportCooling False
                                    |> Query.getTransportCooling requirements
                                    |> Expect.equal False
                            )
                        , itFromResult "should disable product category cooling when the query doesn't set it"
                            (findProductCategoryByLabel requirements "Céréales brutes")
                            (\cereals ->
                                emptyQuery
                                    |> Query.updateProduct (Just cereals)
                                    |> Query.getTransportCooling requirements
                                    |> Expect.equal False
                            )
                        , itFromResult "should resolve product category distribution when the query doesn't set it"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (\charcuterie ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                    |> Expect.equal charcuterie.distribution
                            )
                        , itFromResult2 "should let explicit distribution taking precedence over product category value"
                            (findProductCategoryByLabel requirements "Charcuterie")
                            (findProductCategoryByLabel requirements "Produits congelés")
                            (\charcuterie frozen ->
                                emptyQuery
                                    |> Query.updateProduct (Just charcuterie)
                                    |> Query.updateDistribution frozen.distribution
                                    |> Query.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                    |> Expect.equal frozen.distribution
                            )
                        , it "should reject a query carrying an unknown product id" <|
                            (Product.idFromString nonExistentUuid
                                |> Result.andThen
                                    (\id ->
                                        { emptyQuery | product = Just id }
                                            |> Query.validateQuery requirements
                                    )
                                |> expectResultErrorContains "Catégorie de produit introuvable"
                            )
                        , it "should reject a query with an invalid product uuid" <|
                            ("""{"components":[],"product":"not-a-uuid"}"""
                                |> decodeJson (Query.decodeQuery db.processes)
                                |> Expect.err
                            )
                        , it "should fall back to the sectored default distribution process when product is unset" <|
                            (emptyQuery
                                |> Query.getDistributionProcessId { requirements | sector = Sector.Generic Sector.Food2 }
                                |> Expect.equal
                                    (requirements.config.distribution.defaultProcess
                                        |> Sector.dictGetMaybe (Sector.Generic Sector.Food2)
                                        |> Maybe.map .id
                                    )
                            )
                        , it "should not fall back to a sectored default distribution process from another sector" <|
                            (emptyQuery
                                |> Query.getDistributionProcessId requirements
                                |> Expect.equal Nothing
                            )
                        ]
                    ]
                )
            ]
