module Data.Generic.Item exposing
    ( Custom
    , ExpandedItem
    , Index
    , Item
    , ProductionItem(..)
    , Quantity
    , TargetElement
    , TargetItem
    , addElement
    , addElementTransform
    , addItem
    , addOrSetProcess
    , createItem
    , customElements
    , decodeItem
    , elementTransforms
    , encodeItem
    , expandItems
    , finalElementAmount
    , itemToComponent
    , itemToString
    , itemsToString
    , productionItemToLabel
    , quantityFromInt
    , quantityToInt
    , removeElement
    , removeElementTransform
    , scaleElementsToUnitMass
    , setElementMaterial
    , targetElementToString
    , updateElementAmount
    , updateElementMaterialCountry
    , updateElementTransformCountry
    , updateItem
    , updateItemCustomName
    , validateItem
    )

import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Country.Code as CountryCode
import Data.Generic
    exposing
        ( Component
        , DataContainer
        , Element
        , ExpandedElement
        , Id(..)
        , decodeElement
        , decodeUnitMass
        , elementToString
        , emptyComponent
        , encodeElement
        , expandElements
        , findById
        , getElementMass
        , idToString
        )
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category exposing (Category)
import Data.Unit as Unit
import Data.Uuid as Uuid
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Result.Extra as RE


{-| A compact reference to a component, a quantity of it, a production localization
and optional overrides, typically used for queries
-}
type alias Item =
    { custom : Maybe Custom
    , id : Maybe Id
    , quantity : Quantity
    , unitMass : Maybe Mass
    }


type alias ExpandedItem =
    { component : Component
    , elements : List ExpandedElement
    , quantity : Quantity
    }


{-| FIXME: find a better name for this type

This is used to represent a custom/altered component, which is a component that is not part of the database.
It is also used to override the component name in the production tbale as well as the elements and quantity.

-}
type alias Custom =
    { elements : List Element
    , name : Maybe String
    }


type alias Index =
    Int


{-| The type of item to add at the production stage of the life cycle: either an existing Component
or a raw material Process (which is turned into a custom component).
-}
type ProductionItem
    = ComponentItem Component
    | MaterialItem Process


{-| Index of an item element and associated source component
-}
type alias TargetElement =
    ( TargetItem, Index )


{-| Index of an item and associated source component
-}
type alias TargetItem =
    ( Component, Index )


{-| A number of components
-}
type Quantity
    = Quantity Int


{-| Add a new element, defined by a required material process, to an item.
-}
addElement : TargetItem -> Process -> List Item -> Result String (List Item)
addElement targetItem material items =
    if not <| List.member Category.Material material.categories then
        Err "L'ajout d'un élément ne peut se faire qu'à partir d'un procédé matière"

    else
        items
            |> updateItemCustom targetItem
                (\custom ->
                    { custom
                        | elements =
                            custom.elements
                                ++ [ { amount = Amount.fromFloat 1
                                     , material = { country = Process.getDefaultOrigin material, id = material.id }
                                     , transforms = []
                                     }
                                   ]
                        , name =
                            -- Only seed the custom name from raw material process when it's the first element of
                            -- a *still unnamed* custom
                            case ( custom.name, custom.elements ) of
                                ( Nothing, [] ) ->
                                    material.displayName

                                _ ->
                                    custom.name
                    }
                )
            |> Ok


addElementTransform : TargetElement -> Maybe CountryCode.Code -> Process -> List Item -> Result String (List Item)
addElementTransform targetElement maybeCountry transform items =
    if not <| List.member Category.Transform transform.categories then
        Err "Seuls les procédés de catégorie `transformation` sont mobilisables comme procédés de transformation"

    else
        items
            |> updateElement targetElement
                (\el -> { el | transforms = el.transforms ++ [ { country = maybeCountry, id = transform.id } ] })
            |> Ok


addItem : Maybe Id -> List Item -> List Item
addItem maybeId items =
    items ++ [ createItem maybeId ]


addOrSetProcess : DataContainer db -> Category -> TargetItem -> Maybe Index -> Process -> List Item -> Result String (List Item)
addOrSetProcess db category targetItem maybeElementIndex process items =
    case ( category, maybeElementIndex ) of
        ( Category.Material, Just elementIndex ) ->
            items |> setElementMaterial db ( targetItem, elementIndex ) process

        ( Category.Material, Nothing ) ->
            items |> addElement targetItem process

        ( Category.Transform, Just elementIndex ) ->
            let
                maybeCountry =
                    items |> getTransformDefaultCountry targetItem maybeElementIndex
            in
            items |> addElementTransform ( targetItem, elementIndex ) maybeCountry process

        ( Category.Transform, Nothing ) ->
            Err "Un procédé de transformation ne peut être ajouté qu'à un élément existant"

        _ ->
            Err <| "Catégorie de procédé non supportée\u{00A0}: " ++ Category.toLabel category


{-| Create a component from a custom definition
-}
componentFromCustom : Maybe Component -> Maybe Custom -> Component
componentFromCustom maybeComponent maybeCustom =
    let
        component =
            maybeComponent |> Maybe.withDefault emptyComponent
    in
    case maybeCustom of
        Just { elements, name } ->
            { component
                | elements = elements
                , name = name |> Maybe.withDefault component.name
            }

        Nothing ->
            component


createItem : Maybe Id -> Item
createItem maybeId =
    { custom = Nothing
    , id = maybeId
    , quantity = quantityFromInt 1
    , unitMass = Nothing
    }


customElements : Component -> Maybe Custom -> List Element
customElements { elements } =
    Maybe.map .elements >> Maybe.withDefault elements


decodeCustom : Decoder Custom
decodeCustom =
    Decode.succeed Custom
        |> Decode.required "elements" (Decode.list decodeElement)
        |> DU.strictOptional "name" Decode.string


decodeItem : Decoder Item
decodeItem =
    Decode.succeed Item
        |> Decode.custom decodeItemCustom
        |> DU.strictOptional "id" (Decode.map Id Uuid.decoder)
        |> Decode.required "quantity" decodeQuantity
        |> DU.strictOptional "unitMass" decodeUnitMass


decodeItemCustom : Decoder (Maybe Custom)
decodeItemCustom =
    -- Test and validate nested `custom` legacy prop for backward
    -- compatibility (saved bookmarks, admin, previous api calls, etc)
    DE.optionalField "custom" decodeCustom
        |> Decode.andThen
            (\maybeNested ->
                case maybeNested of
                    Just custom ->
                        Decode.succeed (Just custom)

                    Nothing ->
                        -- Test for flat form: `elements` on the item itself
                        -- Note: decodeCustom needs the *whole* object
                        DE.optionalField "elements" Decode.value
                            |> Decode.andThen
                                (\maybeElements ->
                                    case maybeElements of
                                        Just _ ->
                                            Decode.map Just decodeCustom

                                        -- Regular item: no custom prop, nothing to decode
                                        Nothing ->
                                            Decode.succeed Nothing
                                )
            )


decodeQuantity : Decoder Quantity
decodeQuantity =
    Decode.int
        |> Decode.andThen
            (\int ->
                if int < 1 then
                    Decode.fail "La quantité doit être un nombre entier positif"

                else
                    Decode.succeed int
            )
        |> Decode.map Quantity


elementTransforms : TargetElement -> List Item -> List Process.Id
elementTransforms ( targetItem, elementIndex ) =
    itemElements targetItem
        >> LE.getAt elementIndex
        >> Maybe.map .transforms
        >> Maybe.map (List.map .id)
        >> Maybe.withDefault []


encodeItem : Item -> Encode.Value
encodeItem item =
    EU.optionalPropertiesObject
        ([ ( "id", item.id |> Maybe.map (idToString >> Encode.string) )
         , ( "quantity", item.quantity |> quantityToInt |> Encode.int |> Just )
         , ( "unitMass", item.unitMass |> Maybe.map (Mass.inKilograms >> Encode.float) )
         ]
            ++ (case item.custom of
                    Just custom ->
                        [ ( "name"
                          , custom.name
                                |> Maybe.map String.trim
                                |> Maybe.andThen
                                    (\name ->
                                        if name == "" then
                                            Nothing

                                        else
                                            Just name
                                    )
                                |> Maybe.map Encode.string
                          )
                        , ( "elements", custom.elements |> Encode.list encodeElement |> Just )
                        ]

                    Nothing ->
                        []
               )
        )


expandItem : DataContainer db -> Item -> Result String ExpandedItem
expandItem db { custom, id, quantity } =
    case id of
        Just id_ ->
            db.components
                |> findById id_
                |> Result.andThen (expandExistingItem db custom quantity)

        Nothing ->
            expandNewItem db custom quantity


expandExistingItem : DataContainer db -> Maybe Custom -> Quantity -> Component -> Result String ExpandedItem
expandExistingItem db custom quantity component =
    custom
        |> customElements component
        |> expandElements db
        |> Result.map
            (\expandedElements ->
                { component = custom |> componentFromCustom (Just component)
                , elements = expandedElements
                , quantity = quantity
                }
            )


expandNewItem : DataContainer db -> Maybe Custom -> Quantity -> Result String ExpandedItem
expandNewItem db custom quantity =
    let
        newComponent =
            custom |> componentFromCustom Nothing
    in
    Ok ExpandedItem
        |> RE.andMap (Ok newComponent)
        |> RE.andMap
            (custom
                |> customElements newComponent
                |> expandElements db
            )
        |> RE.andMap (Ok quantity)


{-| Take a list of component items and resolve them with actual components and processes
-}
expandItems : DataContainer a -> List Item -> Result String (List ExpandedItem)
expandItems db =
    List.map (expandItem db) >> RE.combine


{-| Final element amount once the item unit mass is applied.

Take an element amount and apply the item unit mass ratio to it.

-}
finalElementAmount : DataContainer db -> Component -> Item -> Amount -> Result String Amount
finalElementAmount db component item amount =
    item.unitMass
        |> unitMassRatio db (item.custom |> customElements component)
        |> Result.map (\ratio -> amount |> Amount.applyRatio ratio)


{-| Find the country a new transform should default to either:

  - the one of the step it will follow, that is the last existing transform of the target element
  - or its material when no transforms are present yet

-}
getTransformDefaultCountry : TargetItem -> Maybe Index -> List Item -> Maybe CountryCode.Code
getTransformDefaultCountry targetItem maybeElementIndex items =
    maybeElementIndex
        |> Maybe.andThen
            (\elementIndex ->
                items
                    |> itemElements targetItem
                    |> LE.getAt elementIndex
            )
        |> Maybe.andThen
            (\{ material, transforms } ->
                case LE.last transforms of
                    Just lastTransform ->
                        lastTransform.country

                    Nothing ->
                        material.country
            )


isCustomized : Component -> Custom -> Bool
isCustomized component custom =
    case component.id of
        Just _ ->
            List.any identity
                [ custom.elements /= component.elements
                , custom.name /= Nothing && custom.name /= Just component.name
                ]

        -- New component are always customized
        Nothing ->
            True


itemElements : TargetItem -> List Item -> List Element
itemElements ( component, itemIndex ) =
    LE.getAt itemIndex
        >> Maybe.andThen .custom
        >> customElements component


itemToComponent : DataContainer db -> Item -> Result String Component
itemToComponent { components } { custom, id } =
    case id of
        Just id_ ->
            findById id_ components
                |> Result.map (\component -> custom |> componentFromCustom (Just component))

        Nothing ->
            custom |> componentFromCustom Nothing |> Ok


itemToString : DataContainer db -> Item -> Result String String
itemToString db { custom, id, quantity } =
    let
        toString component =
            custom
                |> customElements component
                |> RE.combineMap (elementToString db.processes)
                |> Result.map (String.join " | ")
                |> Result.map
                    (\processesString ->
                        String.fromInt (quantityToInt quantity)
                            ++ " "
                            ++ (custom |> componentFromCustom (Just component) |> .name)
                            ++ " [ "
                            ++ processesString
                            ++ " ]"
                    )
    in
    case id of
        Just id_ ->
            findById id_ db.components
                |> Result.andThen toString

        Nothing ->
            custom
                |> componentFromCustom Nothing
                |> toString


itemsToString : DataContainer db -> List Item -> Result String String
itemsToString db =
    RE.combineMap (itemToString db)
        >> Result.map (String.join ", ")


productionItemToLabel : ProductionItem -> String
productionItemToLabel productionItem =
    case productionItem of
        ComponentItem { name } ->
            name

        MaterialItem process ->
            Process.getDisplayName process


quantityFromInt : Int -> Quantity
quantityFromInt int =
    Quantity int


quantityToInt : Quantity -> Int
quantityToInt (Quantity int) =
    int


{-| Remove an element from an item
-}
removeElement : TargetElement -> List Item -> List Item
removeElement ( targetItem, elementIndex ) =
    updateItemCustom targetItem
        (\custom ->
            { custom
                | elements =
                    custom.elements |> LE.removeAt elementIndex
            }
        )


removeElementTransform : TargetElement -> Index -> List Item -> List Item
removeElementTransform targetElement transformIndex =
    updateElement targetElement <|
        \el -> { el | transforms = el.transforms |> LE.removeAt transformIndex }


{-| Scale the amounts of a list of elements against a ratio
-}
scaleElementAmounts : Unit.Ratio -> List Element -> List Element
scaleElementAmounts ratio =
    List.map
        (\element ->
            { element
                | amount = element.amount |> Amount.applyRatio ratio
            }
        )


{-| Scale the amounts of a list of elements against a unit mass
-}
scaleElementsToUnitMass : DataContainer db -> Maybe Mass -> List Element -> Result String (List Element)
scaleElementsToUnitMass db maybeUnitMass elements =
    case maybeUnitMass of
        Just _ ->
            maybeUnitMass
                |> unitMassRatio db elements
                |> Result.map (\ratio -> elements |> scaleElementAmounts ratio)

        Nothing ->
            Ok elements


setElementMaterial : DataContainer db -> TargetElement -> Process -> List Item -> Result String (List Item)
setElementMaterial db targetElement material items =
    if not <| List.member Category.Material material.categories then
        Err "Seuls les procédés de catégorie `material` sont mobilisables comme matière"

    else
        items
            |> updateElement targetElement
                (\el ->
                    let
                        materialType =
                            List.head (Process.getMaterialTypes material)
                    in
                    { el
                      -- preserve initial material country
                        | material = { country = el.material.country, id = material.id }

                        -- preserve compatible transforms
                        , transforms =
                            el.transforms
                                |> List.map
                                    (\localizedProcess ->
                                        db.processes
                                            |> Process.findById localizedProcess.id
                                            |> Result.map (\fullProcess -> ( localizedProcess, fullProcess ))
                                    )
                                |> RE.combine
                                |> Result.map
                                    (List.filter
                                        (\( _, transform ) ->
                                            materialType /= Nothing && List.head (Process.getMaterialTypes transform) == materialType
                                        )
                                    )
                                |> Result.map (List.map Tuple.first)
                                |> Result.withDefault []
                    }
                )
            |> Ok


{-| Compute the ratio between a mass (usually a unit mass) and the total mass of a
list of elements (a component elements)
-}
unitMassRatio : DataContainer db -> List Element -> Maybe Mass -> Result String Unit.Ratio
unitMassRatio db elements maybeUnitMass =
    case maybeUnitMass of
        Just unitMass ->
            elements
                |> List.map (getElementMass db)
                |> RE.combine
                |> Result.map (List.foldl Quantity.plus Quantity.zero)
                |> Result.andThen
                    (\unscaledMass ->
                        if unscaledMass == Quantity.zero then
                            Err <|
                                "Impossible de spécifier la masse unitaire d’un composant lorsque "
                                    ++ "la masse des éléments qui le constituent est nulle"

                        else
                            Ok <| Unit.ratio (Mass.inKilograms unitMass / Mass.inKilograms unscaledMass)
                    )

        Nothing ->
            Ok (Unit.ratio 1)


targetElementToString : TargetElement -> String
targetElementToString ( ( _, index ), elementIndex ) =
    String.join "-" [ String.fromInt index, String.fromInt elementIndex ]


updateCustom : Component -> (Custom -> Custom) -> Maybe Custom -> Maybe Custom
updateCustom component fn maybeCustom =
    case maybeCustom of
        Just custom ->
            let
                updated =
                    fn custom
            in
            if isCustomized component updated then
                Just updated

            else
                Nothing

        Nothing ->
            Just <| fn { elements = component.elements, name = Nothing }


updateElement : TargetElement -> (Element -> Element) -> List Item -> List Item
updateElement ( ( component, itemIndex ), elementIndex ) update =
    updateItem itemIndex <|
        \item ->
            { item
                | custom =
                    item.custom
                        |> updateCustom component
                            (\custom ->
                                { custom
                                    | elements =
                                        custom.elements
                                            |> LE.updateAt elementIndex update
                                }
                            )
            }


{-| Update the amount of a target element in an Item. If the component's unit mass is known, apply
the ratio to all elements except the one being edited, so that those elements keep the final mass
they had under that unit mass once it is cleared.
-}
updateElementAmount : DataContainer db -> TargetElement -> Amount -> List Item -> Result String (List Item)
updateElementAmount db ( ( component, itemIndex ), elementIndex ) newAmount items =
    case LE.getAt itemIndex items of
        Just item ->
            let
                elements =
                    item.custom |> customElements component
            in
            if elementIndex < 0 || elementIndex >= List.length elements then
                Ok items

            else
                item.unitMass
                    |> unitMassRatio db elements
                    |> Result.map
                        (\ratio ->
                            let
                                -- apply the ratio to all elements except the one being edited
                                updatedElements =
                                    elements
                                        |> List.indexedMap
                                            (\index element ->
                                                if index == elementIndex then
                                                    { element | amount = newAmount }

                                                else
                                                    { element
                                                        | amount = element.amount |> Amount.applyRatio ratio
                                                    }
                                            )
                            in
                            items
                                |> updateItem itemIndex
                                    (\current ->
                                        { current
                                            | custom =
                                                -- write updated custom elements back to the item
                                                current.custom
                                                    |> updateCustom component
                                                        (\custom -> { custom | elements = updatedElements })

                                            -- clear unit mass value as it's no longer valid
                                            , unitMass = Nothing
                                        }
                                    )
                        )

        Nothing ->
            Ok items


updateElementMaterialCountry : TargetElement -> Maybe CountryCode.Code -> List Item -> List Item
updateElementMaterialCountry targetElement maybeCountryCode =
    updateElement targetElement <|
        \({ material } as el) -> { el | material = { material | country = maybeCountryCode } }


updateElementTransformCountry : TargetElement -> Index -> Maybe CountryCode.Code -> List Item -> List Item
updateElementTransformCountry targetElement transformIndex maybeCountryCode =
    updateElement targetElement <|
        \el ->
            { el
                | transforms =
                    el.transforms
                        |> LE.updateAt transformIndex (\step -> { step | country = maybeCountryCode })
            }


updateItemCustom : TargetItem -> (Custom -> Custom) -> List Item -> List Item
updateItemCustom ( component, itemIndex ) fn =
    updateItem itemIndex <|
        \item ->
            { item
                | custom =
                    item.custom
                        |> updateCustom component fn
            }


updateItemCustomName : TargetItem -> String -> List Item -> List Item
updateItemCustomName targetItem name =
    updateItemCustom targetItem <|
        \custom -> { custom | name = Just name }


updateItem : Index -> (Item -> Item) -> List Item -> List Item
updateItem itemIndex =
    LE.updateAt itemIndex


validateItem : List Component -> Item -> Result String Item
validateItem components item =
    if quantityToInt item.quantity < 1 then
        Err "La quantité doit être un nombre entier positif"

    else
        case item.id of
            Just id ->
                case findById id components of
                    Err err ->
                        Err err

                    Ok _ ->
                        -- component exists
                        Ok item

            Nothing ->
                -- component is being created
                Ok item
