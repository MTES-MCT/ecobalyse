module Data.Generic.ItemTest exposing (..)

import Data.Common.EncodeUtils as EU
import Data.Country.Code as CountryCode
import Data.Generic.Amount as Amount
import Data.Generic.Component as Component
import Data.Generic.Item as Item exposing (Item)
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Query exposing (defaultTransportOptions)
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category
import Data.Split as Split
import Expect
import GenericFixtures exposing (chair)
import GenericTestUtils as GTU
import Json.Decode as Decode
import Json.Encode as Encode
import List.Extra as LE
import Mass
import Quantity
import Test exposing (..)
import TestUtils
    exposing
        ( db
        , decodeJson
        , decodeJsonThen
        , expectAllSucceed
        , expectFloatMostlyEqual
        , expectOk
        , expectResultErrorContains
        )


suite : Test
suite =
    let
        fixtures =
            GenericFixtures.fixtures db

        requirements =
            GTU.createTestRequirements db
    in
    describe "Data.Generic.Item"
        [ describe "setupRequirements"
            [ describe "addElement"
                [ test "should add a new element using a valid material" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            validMaterial =
                                TestUtils.orCrash "validMaterial" fixtures.steel
                        in
                        chair ()
                            |> Item.addElement ( testComponent, 1 ) validMaterial
                            |> TestUtils.expectOk
                                (\items ->
                                    items
                                        -- get second component item
                                        |> LE.getAt 1
                                        -- access its custom property
                                        |> Maybe.andThen .custom
                                        -- access the second element
                                        |> Maybe.andThen (.elements >> LE.getAt 1)
                                        -- and its material process id
                                        |> Maybe.map (.material >> .id)
                                        -- it should be equal to the one we swapped in
                                        |> Expect.equal (Just validMaterial.id)
                                )
                , test "should not overwrite the item name when adding an element" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            validMaterial =
                                TestUtils.orCrash "validMaterial" fixtures.steel
                        in
                        chair ()
                            |> Item.addElement ( testComponent, 1 ) validMaterial
                            |> Result.map (LE.getAt 1 >> Maybe.andThen .custom >> Maybe.andThen .name)
                            |> TestUtils.expectOk (Expect.equal Nothing)
                , test "should preserve an existing custom name when adding an element" <|
                    \() ->
                        let
                            validMaterial =
                                TestUtils.orCrash "validMaterial" fixtures.steel
                        in
                        [ Item.createItem Nothing ]
                            |> Item.addElement ( Component.empty, 0 ) validMaterial
                            |> Result.map (Item.updateItemCustomName ( Component.empty, 0 ) "custom label")
                            |> Result.andThen (Item.addElement ( Component.empty, 0 ) validMaterial)
                            |> Result.map (LE.getAt 0 >> Maybe.andThen .custom >> Maybe.andThen .name)
                            |> TestUtils.expectOk (Expect.equal (Just "custom label"))
                , test "should use raw material name when adding the first element to an item" <|
                    \() ->
                        let
                            validMaterial =
                                TestUtils.orCrash "validMaterial" fixtures.steel
                        in
                        [ Item.createItem Nothing ]
                            |> Item.addElement ( Component.empty, 0 ) validMaterial
                            |> Result.map (LE.getAt 0 >> Maybe.andThen .custom >> Maybe.andThen .name)
                            |> TestUtils.expectOk (Expect.equal validMaterial.displayName)
                , test "should reject an invalid element material" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            invalidMaterial =
                                TestUtils.orCrash "invalidMaterial" fixtures.injectionMoulding
                        in
                        chair ()
                            |> Item.addElement ( testComponent, 1 ) invalidMaterial
                            |> expectResultErrorContains "L'ajout d'un élément ne peut se faire qu'à partir d'un procédé matière"
                ]
            , describe "addElementTransform"
                [ test "should add a valid transformation process to a component element" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            validTransformProcess =
                                TestUtils.orCrash "validTransformProcess" fixtures.injectionMoulding
                        in
                        chair ()
                            |> Item.addElementTransform ( ( testComponent, 1 ), 0 ) Nothing validTransformProcess
                            |> Result.map
                                (\items ->
                                    items
                                        -- get second component item
                                        |> LE.getAt 1
                                        -- access its custom property
                                        |> Maybe.andThen .custom
                                        -- access the first element
                                        |> Maybe.andThen (.elements >> LE.getAt 0)
                                        -- and its material process id
                                        |> Maybe.map .transforms
                                )
                            |> TestUtils.expectOk (Expect.equal (Just [ Component.nonLocalizedProcess validTransformProcess.id ]))
                , test "should reject an invalid transformation process" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            invalidTransformProcess =
                                TestUtils.orCrash "invalidTransformProcess" fixtures.wood
                        in
                        chair ()
                            |> Item.addElementTransform ( ( testComponent, 1 ), 0 ) Nothing invalidTransformProcess
                            |> expectResultErrorContains "Seuls les procédés de catégorie `transformation` sont mobilisables comme procédés de transformation"
                ]
            , let
                itemsWithMaterialCountry =
                    decodeJson (Decode.list Item.decode) <|
                        """ [ { "quantity": 1, "custom": { "name": "Test", "elements": [
                                { "amount": 1, "material": { "id": "6527710e-2434-5347-9bef-2205e0aa4f66", "country": "FR" }, "transforms": [] }
                            ] } } ] """

                itemsWithExistingTransform =
                    decodeJson (Decode.list Item.decode) <|
                        """ [ { "quantity": 1, "custom": { "name": "Test", "elements": [
                                { "amount": 1, "material": { "id": "6527710e-2434-5347-9bef-2205e0aa4f66", "country": "FR" }, "transforms": [
                                    { "id": "111539de-deea-588a-9581-6f6ceaa2dfa9", "country": "DE" }
                                ] }
                            ] } } ] """
              in
              describe "addOrSetProcess transform default country"
                [ test "should default a new transform country to the element material country" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            targetItem =
                                ( testComponent, 0 )

                            transform =
                                TestUtils.orCrash "transform" fixtures.injectionMoulding
                        in
                        itemsWithMaterialCountry
                            |> Result.andThen (Item.addOrSetProcess requirements.db Category.Transform targetItem (Just 0) transform)
                            |> Result.map (elementTransformCountryAt 0 0 0)
                            |> TestUtils.expectOk (Expect.equal (Just CountryCode.france))
                , test "should default a new transform country to the last transform country" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            targetItem =
                                ( testComponent, 0 )

                            transform =
                                TestUtils.orCrash "transform" fixtures.sawing
                        in
                        itemsWithExistingTransform
                            |> Result.andThen (Item.addOrSetProcess requirements.db Category.Transform targetItem (Just 0) transform)
                            |> Result.map (elementTransformCountryAt 0 0 1)
                            |> TestUtils.expectOk (Expect.equal (Just (CountryCode.fromString "DE")))
                ]
            , describe "addItem"
                [ test "should allow adding the same component twice" <|
                    \() ->
                        let
                            testComponent =
                                fixtures.chairBack
                                    |> TestUtils.orCrash "testComponent"
                        in
                        []
                            |> Item.addItem testComponent.id
                            |> Item.addItem testComponent.id
                            |> List.length
                            |> Expect.equal 2
                ]
            , describe "Unit mass handling" <|
                unitMassTestSuite requirements fixtures
            , describe "decode"
                [ test "should decode an item" <|
                    \() ->
                        """{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }"""
                            |> decodeJson Item.decode
                            |> Expect.ok
                , test "should decode a catalogue item without a custom payload" <|
                    \() ->
                        """{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 1 }"""
                            |> decodeJson Item.decode
                            |> Result.map .custom
                            |> Expect.equal (Ok Nothing)
                , test "should decode an item with a custom material country override" <|
                    \() ->
                        """{
                                  "quantity": 1,
                                  "custom": {
                                    "elements": [
                                      {
                                        "amount": 1,
                                        "material": {
                                          "id": "17431e06-2973-516e-b043-be9ad405e4fb",
                                          "country": "CN"
                                        }
                                      }
                                    ]
                                  }
                                }"""
                            |> decodeJsonThen Item.decode
                                (.custom
                                    >> Maybe.andThen (.elements >> LE.getAt 0)
                                    >> Maybe.map (.material >> .country)
                                    >> Result.fromMaybe "Missing custom element material country"
                                )
                            |> TestUtils.expectOk (Expect.equal (Just CountryCode.china))
                , test "should decode an item with a custom transform country override" <|
                    \() ->
                        """{
                                  "quantity": 1,
                                  "custom": {
                                    "elements": [
                                      {
                                        "amount": 1,
                                        "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                                        "transforms": [
                                          {
                                            "id": "931c9bb0-619a-5f75-b41b-ab8061e2ad92",
                                            "country": "CN"
                                          }
                                        ]
                                      }
                                    ]
                                  }
                                }"""
                            |> decodeJsonThen Item.decode
                                (.custom
                                    >> Maybe.andThen (.elements >> LE.getAt 0)
                                    >> Maybe.andThen (.transforms >> LE.getAt 0)
                                    >> Maybe.map .country
                                    >> Result.fromMaybe "Missing custom element transform country"
                                )
                            |> TestUtils.expectOk (Expect.equal (Just CountryCode.china))
                , test "should decode an item with name and elements at the root" <|
                    \() ->
                        """{
                                  "quantity": 1,
                                  "name": "Tomate FR",
                                  "elements": [
                                    {
                                      "amount": 0.2,
                                      "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                    }
                                  ]
                                }"""
                            |> decodeJsonThen Item.decode
                                (.custom
                                    >> Maybe.andThen .name
                                    >> Result.fromMaybe "Missing custom name"
                                )
                            |> TestUtils.expectOk (Expect.equal "Tomate FR")
                , test "should reject an item with an invalid nested custom object" <|
                    \() ->
                        """{"quantity":1,"custom":{"name":"X"}}"""
                            |> decodeJson Item.decode
                            |> expectResultErrorContains "elements"
                , test "should reject an item with invalid elements at the root" <|
                    \() ->
                        """{"quantity":1,"name":"X","elements":[{"amount":1}]}"""
                            |> decodeJson Item.decode
                            |> expectResultErrorContains "material"
                , test "should prefer a nested custom object over root elements" <|
                    \() ->
                        """{
                                  "quantity": 1,
                                  "name": "Flat name",
                                  "elements": [
                                    {
                                      "amount": 1,
                                      "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                    }
                                  ],
                                  "custom": {
                                    "name": "Nested name",
                                    "elements": [
                                      {
                                        "amount": 0.5,
                                        "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                      }
                                    ]
                                  }
                                }"""
                            |> decodeJsonThen Item.decode
                                (.custom
                                    >> Maybe.andThen .name
                                    >> Result.fromMaybe "Missing custom name"
                                )
                            |> TestUtils.expectOk (Expect.equal "Nested name")
                , test "should encode custom fields at the item root" <|
                    \() ->
                        """{
                                  "quantity": 1,
                                  "custom": {
                                    "name": "Test",
                                    "elements": [
                                      {
                                        "amount": 1,
                                        "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                      }
                                    ]
                                  }
                                }"""
                            |> decodeJsonThen Item.decode
                                (Item.encode >> Encode.encode 0 >> Ok)
                            |> TestUtils.expectOk
                                (Expect.all
                                    [ String.contains "\"custom\"" >> Expect.equal False
                                    , String.contains "\"elements\"" >> Expect.equal True
                                    , String.contains "\"name\":\"Test\"" >> Expect.equal True
                                    ]
                                )
                ]
            , let
                data () =
                    """{ "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                                                     "quantity": 1,
                                                     "custom": {
                                                       "name": "custom name",
                                                       "elements": [
                                                         {
                                                           "amount": 0.00044,
                                                           "material": "17431e06-2973-516e-b043-be9ad405e4fb"
                                                         }
                                                       ]
                                                     }
                                                   }"""
                        |> decodeJson Item.decode
                        |> Result.andThen
                            (\item ->
                                item
                                    |> Item.toComponent db
                                    |> Result.map (\component -> ( item.custom, component ))
                            )
                        |> TestUtils.orCrash "data"
              in
              describe "toComponent"
                [ test "should merge custom item elements into a final component" <|
                    \() ->
                        let
                            ( maybeCustom, component ) =
                                data ()
                        in
                        Expect.equal component.elements
                            (maybeCustom
                                |> Maybe.map .elements
                                |> Maybe.withDefault []
                            )
                , test "should merge custom item name into a final component" <|
                    \() ->
                        let
                            ( _, component ) =
                                data ()
                        in
                        Expect.equal component.name "custom name"
                ]
            , test "toString with an existing component" <|
                \() ->
                    """ { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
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
                            }"""
                        |> decodeJsonThen Item.decode (Item.toString db)
                        |> TestUtils.expectOk
                            (Expect.equal "1 Pied 70 cm (plein bois) [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]")
            , test "toString with an existing component and a custom name" <|
                \() ->
                    -- setup
                    """ { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08",
                               "quantity": 1,
                               "custom": {
                                 "name": "Customized existing component",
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
                            }"""
                        |> decodeJsonThen Item.decode (Item.toString db)
                        |> TestUtils.expectOk
                            (Expect.equal "1 Customized existing component [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]")
            , test "toString with a new component" <|
                \() ->
                    """ { "quantity": 1,
                               "custom": {
                                 "name": "Custom new component",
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
                            }"""
                        |> decodeJsonThen Item.decode (Item.toString db)
                        |> TestUtils.expectOk
                            (Expect.equal "1 Custom new component [ 4,40e-4m3 Bois d'oeuvre (Feuillus / Hêtre) | 8,80e-4kg Plastique granulé (PP) ]")
            , describe "removeElement"
                [ test "should remove an item element" <|
                    \() ->
                        let
                            testComponent =
                                fixtures.sofaFabric |> TestUtils.orCrash "testComponent"

                            material =
                                fixtures.steel |> TestUtils.orCrash "material"
                        in
                        """[ { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 } ]"""
                            |> decodeJsonThen (Decode.list Item.decode)
                                (Item.addElement ( testComponent, 0 ) material
                                    >> Result.map (Item.removeElement ( ( testComponent, 0 ), 1 ))
                                )
                            |> Result.map
                                (\items ->
                                    items
                                        -- get the first component item
                                        |> LE.getAt 0
                                        -- access its custom property
                                        |> Maybe.andThen .custom
                                        -- get custom elements length
                                        |> Maybe.map (.elements >> List.length)
                                )
                            |> TestUtils.expectOk (Expect.equal (Just 2))
                ]
            , describe "removeElementTransform"
                [ test "should remove an element transform" <|
                    \() ->
                        let
                            testComponent =
                                fixtures.chairBack |> TestUtils.orCrash "testComponent"

                            testProcess =
                                fixtures.injectionMoulding |> TestUtils.orCrash "testProcess"
                        in
                        chair ()
                            |> Item.addElementTransform ( ( testComponent, 1 ), 0 ) Nothing testProcess
                            |> Result.map (Item.removeElementTransform ( ( testComponent, 1 ), 0 ) 0)
                            |> Result.map (LE.getAt 1)
                            |> TestUtils.expectOk
                                (Expect.equal
                                    (Just
                                        { custom = Nothing
                                        , id = testComponent.id
                                        , quantity = Item.quantityFromInt 1
                                        , unitMass = Nothing
                                        }
                                    )
                                )
                ]
            , describe "setElementMaterial"
                [ test "should set a valid element material" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            validTestProcess =
                                TestUtils.orCrash "validTestProcess" fixtures.steel
                        in
                        chair ()
                            |> Item.setElementMaterial requirements.db ( ( testComponent, 1 ), 0 ) validTestProcess
                            |> TestUtils.expectOk
                                (\items ->
                                    items
                                        -- get second component item
                                        |> LE.getAt 1
                                        -- access its custom property
                                        |> Maybe.andThen .custom
                                        -- access the first element
                                        |> Maybe.andThen (.elements >> LE.getAt 0)
                                        -- and its material process id
                                        |> Maybe.map (.material >> .id)
                                        -- it should be equal to the one we swapped in
                                        |> Expect.equal (Just validTestProcess.id)
                                )
                , test "should reject an invalid element material" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "testComponent" fixtures.chairBack

                            invalidTestProcess =
                                TestUtils.orCrash "invalidTestProcess" fixtures.injectionMoulding
                        in
                        chair ()
                            |> Item.setElementMaterial requirements.db ( ( testComponent, 1 ), 0 ) invalidTestProcess
                            |> expectResultErrorContains "Seuls les procédés de catégorie `material` sont mobilisables comme matière"
                ]
            , describe "updateItemCustomName"
                [ test "should set a custom name to a component item" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "sofaFabric" fixtures.sofaFabric
                        in
                        """ [ { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 } ]"""
                            |> decodeJsonThen (Decode.list Item.decode)
                                (Item.updateItemCustomName ( testComponent, 0 ) "My custom component" >> Ok)
                            |> Result.map
                                (\items ->
                                    items
                                        |> LE.getAt 0
                                        |> Maybe.andThen .custom
                                        |> Maybe.andThen .name
                                )
                            |> TestUtils.expectOk (Expect.equal (Just "My custom component"))
                , test "should trim a custom item name when serializing it" <|
                    \() ->
                        let
                            testComponent =
                                TestUtils.orCrash "sofaFabric" fixtures.sofaFabric
                        in
                        """ [ { "id": "8ca2ca05-8aec-4121-acaa-7cdcc03150a9", "quantity": 1 } ]"""
                            |> decodeJsonThen (Decode.list Item.decode)
                                (Item.updateItemCustomName ( testComponent, 0 ) " My custom component " >> Ok)
                            |> Result.map (Encode.list Item.encode >> Encode.encode 0)
                            |> Result.andThen (decodeJson (Decode.list Item.decode))
                            |> Result.map
                                (\items ->
                                    items
                                        |> LE.getAt 0
                                        |> Maybe.andThen .custom
                                        |> Maybe.andThen .name
                                )
                            |> TestUtils.expectOk (Expect.equal (Just "My custom component"))
                ]
            , describe "validate"
                [ test "should reject a non-positive quantity" <|
                    \() ->
                        Item.createItem Nothing
                            |> (\item -> { item | quantity = Item.quantityFromInt 0 })
                            |> Item.validate db.components
                            |> expectResultErrorContains "La quantité doit être un nombre entier positif"
                , test "should reject an item referencing a missing component" <|
                    \() ->
                        Component.idFromString "64fa65b3-c2df-4fd0-958b-83965bd6aa09"
                            |> Result.map (\badId -> Item.createItem (Just badId))
                            |> Result.andThen (Item.validate db.components)
                            |> expectResultErrorContains "Aucun composant avec id="
                ]
            ]
        ]


unitMassTestSuite : Requirements db -> { a | wood : Result String Process } -> List Test
unitMassTestSuite requirements fixtures =
    let
        -- Fixtures
        -- 1kg of wood, sawed with 50% waste
        sawedWood =
            """{ "quantity": 1,
                     "elements": [
                       { "amount": 1,
                         "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                         "transforms": ["c172d131-b5d1-5d9b-822b-5762afb91c66"]
                       }
                     ]
                   }"""
                |> decodeJson Item.decode

        -- 1kg of steel with its unit mass overridden to 0.247kg
        steelWithCustomUnitMass =
            """{ "quantity": 1,
                     "unitMass": 0.247,
                     "elements": [
                       { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" }
                     ]
                   }"""
                |> decodeJson Item.decode

        -- Helpers
        applyToItem update item =
            update [ item ]
                |> Result.andThen (LE.getAt 0 >> Result.fromMaybe "element not found")

        updateFirstElementAmount amount =
            Amount.fromFloat amount
                |> Item.updateElementAmount requirements.db ( ( Component.empty, 0 ), 0 )
                |> applyToItem

        finalElementAmountFromFloat float item =
            Amount.fromFloat float
                |> Item.finalElementAmount requirements.db Component.empty item
                |> Result.map Amount.toFloat

        incomingAmount results =
            results
                |> Results.extractItems
                |> List.head
                |> Maybe.andThen
                    (Results.extractItems
                        >> LE.find (Results.extractStage >> (==) (Just Results.MaterialStage))
                    )
                |> Maybe.map (Results.extractAmount >> Amount.toFloat)
                |> Result.fromMaybe "missing incoming material amount"

        storedAmount item =
            case item.custom |> Maybe.map (.elements >> List.map (.amount >> Amount.toFloat)) of
                Just [ amount ] ->
                    Ok amount

                _ ->
                    Err "one stored amount was expected"

        computeItem =
            LifeCycle.computeItemResults requirements defaultTransportOptions []

        toComputedResults =
            decodeJsonThen Item.decode computeItem

        twoKilogramElements maybeUnitMass quantity =
            let
                kilogramElement materialId =
                    Encode.object
                        [ ( "amount", Encode.float 1 )
                        , ( "material", Encode.string materialId )
                        ]
            in
            EU.optionalPropertiesObject
                [ ( "elements"
                  , Encode.list kilogramElement
                        [ -- Steel
                          "6527710e-2434-5347-9bef-2205e0aa4f66"

                        -- Plastic
                        , "59b42284-3e45-5343-8a20-1d7d66137461"
                        ]
                        |> Just
                  )
                , ( "quantity", Encode.int quantity |> Just )
                , ( "unitMass", maybeUnitMass |> Maybe.map Encode.float )
                ]
                |> Encode.encode 0
    in
    [ test "should scale element masses to unitMass without rewriting stored amounts" <|
        \() ->
            Result.map2 Tuple.pair
                (twoKilogramElements Nothing 1 |> toComputedResults)
                (twoKilogramElements (Just 0.5) 1 |> toComputedResults)
                |> TestUtils.expectOk
                    (\( unscaled, scaled ) ->
                        let
                            elementMasses results =
                                Results.extractItems results
                                    |> List.map (Results.extractMass >> Mass.inKilograms)

                            shares results =
                                Results.extractItems results
                                    |> List.map
                                        (\elementResults ->
                                            Results.extractUnitMass results
                                                |> Component.elementMassShare (Results.extractMass elementResults)
                                        )
                        in
                        expectAllSucceed
                            [ Results.extractUnitMass scaled
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual 0.5
                            , case elementMasses scaled of
                                [ first, second ] ->
                                    expectAllSucceed
                                        [ first |> expectFloatMostlyEqual 0.25
                                        , second |> expectFloatMostlyEqual 0.25
                                        ]

                                _ ->
                                    Expect.fail "two element masses were expected"
                            , shares scaled
                                |> Expect.equal [ Split.half, Split.half ]
                            , Results.extractMass scaled
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual (Results.extractUnitMass scaled |> Mass.inKilograms)
                            , GTU.extractEcsImpact scaled
                                |> expectFloatMostlyEqual (GTU.extractEcsImpact unscaled * 0.25)
                            , twoKilogramElements (Just 0.5) 1
                                |> decodeJson Item.decode
                                |> Result.map
                                    (\item ->
                                        ( item.unitMass |> Maybe.map Mass.inKilograms
                                        , item.custom
                                            |> Maybe.map (.elements >> List.map (.amount >> Amount.toFloat))
                                        )
                                    )
                                |> Expect.equal (Ok ( Just 0.5, Just [ 1, 1 ] ))
                            ]
                    )
    , test "should multiply total mass by quantity while keeping unitMass" <|
        \() ->
            twoKilogramElements (Just 0.5) 2
                |> toComputedResults
                |> TestUtils.expectOk
                    (\results ->
                        expectAllSucceed
                            [ Results.extractUnitMass results
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual 0.5
                            , Results.extractMass results
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual 1
                            ]
                    )
    , test "should keep unit mass equal to the requested value when a transform wastes half the amount" <|
        \() ->
            """{ "quantity": 1,
                  "elements": [
                     { "amount": 1,
                       "material": "17431e06-2973-516e-b043-be9ad405e4fb",
                       "transforms": ["c172d131-b5d1-5d9b-822b-5762afb91c66"]
                     }
                  ]
                }"""
                |> decodeJsonThen Item.decode
                    (\item ->
                        item
                            |> LifeCycle.computeItemResults requirements defaultTransportOptions []
                            |> Result.andThen
                                (\unscaled ->
                                    let
                                        half =
                                            Mass.inKilograms (Results.extractMass unscaled) / 2
                                    in
                                    { item | unitMass = Just (Mass.kilograms half) }
                                        |> LifeCycle.computeItemResults requirements defaultTransportOptions []
                                        |> Result.map
                                            (\halved ->
                                                ( Mass.inKilograms (Results.extractMass unscaled)
                                                , Mass.inKilograms (Results.extractUnitMass halved)
                                                , Results.extractItems halved
                                                    |> List.head
                                                    |> Maybe.map (Results.extractAmount >> Amount.toFloat)
                                                )
                                            )
                                )
                    )
                |> TestUtils.expectOk
                    (\( unscaledKg, halvedKg, maybeAmount ) ->
                        expectAllSucceed
                            [ halvedKg |> expectFloatMostlyEqual (unscaledKg / 2)
                            , case maybeAmount of
                                Just amount ->
                                    amount |> expectFloatMostlyEqual (halvedKg / unscaledKg)

                                Nothing ->
                                    Expect.fail "missing element final amount"
                            ]
                    )
    , test "should reject a zero unitMass" <|
        \() ->
            """{"quantity": 1, "unitMass": 0}"""
                |> decodeJson Item.decode
                |> expectResultErrorContains "strictement positive"
    , test "should reject a negative unitMass" <|
        \() ->
            """{"quantity": 1, "unitMass": -1}"""
                |> decodeJson Item.decode
                |> expectResultErrorContains "strictement positive"
    , test "should fail to apply unitMass when element mass is zero" <|
        \() ->
            """{ "quantity": 1,
                  "unitMass": 1,
                  "elements": [
                    { "amount": 1, "material": "17431e06-2973-516e-b043-be9ad405e4fb" }
                  ]
                }"""
                |> decodeJsonThen Item.decode
                    (\item ->
                        case fixtures.wood of
                            Ok woodProcess ->
                                item
                                    |> LifeCycle.computeItemResults
                                        (requirements
                                            |> GTU.updateRequirementsProcess woodProcess
                                                (\process -> { process | massPerUnit = Nothing })
                                        )
                                        defaultTransportOptions
                                        []

                            Err error ->
                                Err error
                    )
                |> expectResultErrorContains "Impossible de spécifier la masse unitaire"
    , test "should expose the final element amount scaled to unitMass" <|
        \() ->
            steelWithCustomUnitMass
                |> Result.andThen (finalElementAmountFromFloat 1)
                |> TestUtils.expectOk
                    (expectFloatMostlyEqual 0.247)
    , test "should keep the stored amount when unitMass is absent" <|
        \() ->
            twoKilogramElements Nothing 1
                |> decodeJsonThen Item.decode
                    (\item ->
                        Amount.fromFloat 1
                            |> Item.finalElementAmount requirements.db Component.empty item
                    )
                |> TestUtils.expectOk
                    (Amount.toFloat >> expectFloatMostlyEqual 1)
    , test "should expose the final element amount rather than the incoming material amount" <|
        \() ->
            sawedWood
                |> Result.andThen
                    (\item ->
                        -- half the unitMass
                        computeItem item
                            |> Result.map
                                (\results ->
                                    { item
                                        | unitMass =
                                            Just <| Quantity.multiplyBy 0.5 (Results.extractUnitMass results)
                                    }
                                )
                    )
                |> Result.andThen
                    (\halved ->
                        Result.map2 Tuple.pair
                            (finalElementAmountFromFloat 1 halved)
                            (computeItem halved |> Result.andThen incomingAmount)
                    )
                |> TestUtils.expectOk
                    (\( amount, incoming ) ->
                        -- sawing wastes 50%, so the incoming amount is twice the final one
                        expectAllSucceed
                            [ amount |> expectFloatMostlyEqual 0.5
                            , incoming |> expectFloatMostlyEqual 1
                            ]
                    )
    , test "should restore a 1kg element amount, unit mass and incoming material when the final amount is edited back to 1" <|
        \() ->
            steelWithCustomUnitMass
                |> Result.andThen (updateFirstElementAmount 1)
                |> Result.andThen
                    (\updated ->
                        computeItem updated
                            |> Result.map (\results -> ( updated, results ))
                    )
                |> TestUtils.expectOk
                    (\( updated, results ) ->
                        expectAllSucceed
                            [ updated.unitMass |> Expect.equal Nothing
                            , storedAmount updated |> expectOk (expectFloatMostlyEqual 1)
                            , Results.extractUnitMass results
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual 1
                            , incomingAmount results |> expectOk (expectFloatMostlyEqual 1)
                            ]
                    )
    , test "should update final amounts and clear unitMass when an element amount changes" <|
        \() ->
            twoKilogramElements (Just 0.5) 1
                |> decodeJsonThen Item.decode
                    (\item ->
                        item
                            |> updateFirstElementAmount 0.4
                            |> Result.andThen
                                (\updated ->
                                    computeItem updated
                                        |> Result.map (\results -> ( updated, results ))
                                )
                    )
                |> TestUtils.expectOk
                    (\( updated, results ) ->
                        -- Unscaled mass is 1 + 1 = 2 kg, so the 0.5 kg override applies a ratio of 0.5 / 2 = 0.25;
                        -- Edited amount replaces the first element (0.4 kg);
                        -- The other element is rebased: 1 × 0.25 = 0.25 kg;
                        -- With the override cleared, unit mass is 0.4 + 0.25 = 0.65 kg.
                        expectAllSucceed
                            [ updated.unitMass |> Expect.equal Nothing
                            , case updated.custom |> Maybe.map (.elements >> List.map (.amount >> Amount.toFloat)) of
                                Just [ first, second ] ->
                                    expectAllSucceed
                                        [ first |> expectFloatMostlyEqual 0.4
                                        , second |> expectFloatMostlyEqual 0.25
                                        ]

                                _ ->
                                    Expect.fail "two updated amounts were expected"
                            , Results.extractUnitMass results
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual 0.65
                            ]
                    )
    , test "should keep unitMass and the summed mass when an element is added" <|
        \() ->
            Process.idFromString "59b42284-3e45-5343-8a20-1d7d66137461"
                |> Result.andThen (\id -> Process.findById id requirements.db.processes)
                |> Result.andThen
                    (\addedMaterial ->
                        """{ "quantity": 1,
                             "unitMass": 1,
                             "elements": [
                               { "amount": 1, "material": "6527710e-2434-5347-9bef-2205e0aa4f66" }
                             ]
                           }"""
                            |> decodeJsonThen Item.decode
                                (\item ->
                                    item
                                        |> applyToItem (Item.addElement ( Component.empty, 0 ) addedMaterial)
                                        |> Result.andThen
                                            (\withExtra ->
                                                computeItem withExtra
                                                    |> Result.map (\results -> ( withExtra, results ))
                                            )
                                )
                    )
                |> TestUtils.expectOk
                    (\( withExtra, results ) ->
                        expectAllSucceed
                            [ withExtra.unitMass
                                |> Maybe.map Mass.inKilograms
                                |> Expect.equal (Just 1)
                            , Results.extractUnitMass results
                                |> Mass.inKilograms
                                |> expectFloatMostlyEqual 1
                            , Results.extractItems results
                                |> List.map (Results.extractMass >> Mass.inKilograms)
                                |> List.sum
                                |> expectFloatMostlyEqual 1
                            ]
                    )
    , test "should omit unitMass when absent" <|
        \() ->
            """{"quantity": 1}"""
                |> decodeJsonThen Item.decode
                    (\item ->
                        Ok
                            ( item.unitMass
                            , Item.encode item |> Encode.encode 0
                            )
                    )
                |> TestUtils.expectOk
                    (\( unitMass, encoded ) ->
                        expectAllSucceed
                            [ unitMass |> Expect.equal Nothing
                            , encoded |> String.contains "unitMass" |> Expect.equal False
                            ]
                    )
    , test "should encode unitMass in kilograms when set" <|
        \() ->
            """{"quantity": 1, "unitMass": 0.5}"""
                |> decodeJsonThen Item.decode
                    (Item.encode >> Encode.encode 0 >> Ok)
                |> TestUtils.expectOk
                    (String.contains "\"unitMass\":0.5" >> Expect.equal True)
    ]


elementTransformCountryAt : Item.Index -> Item.Index -> Item.Index -> List Item -> Maybe CountryCode.Code
elementTransformCountryAt itemIndex elementIndex transformIndex items =
    items
        |> LE.getAt itemIndex
        |> Maybe.andThen .custom
        |> Maybe.andThen (.elements >> LE.getAt elementIndex)
        |> Maybe.andThen (.transforms >> LE.getAt transformIndex)
        |> Maybe.andThen .country
