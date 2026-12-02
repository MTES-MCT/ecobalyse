module Data.Generic exposing
    ( Component
    , Config
    , Custom
    , DataContainer
    , Element
    , ExpandedElement
    , ExpandedItem
    , ExpandedLocalizedProcess
    , Id
    , Index
    , Item
    , ProductionItem(..)
    , Quantity
    , Requirements
    , TargetElement
    , TargetItem
    , addElement
    , addElementTransform
    , addItem
    , addOrSetProcess
    , amountProcessToString
    , applyDefaultOrigins
    , createItem
    , customElements
    , decode
    , decodeItem
    , decodeListFromJsonString
    , elementMassShare
    , elementTransforms
    , emptyComponent
    , encodeId
    , encodeItem
    , expandElement
    , expandElements
    , expandItems
    , finalElementAmount
    , findById
    , getDocLink
    , getFinalElementCountry
    , idFromString
    , idToString
    , isEmpty
    , itemToComponent
    , itemToString
    , itemsToString
    , massFromProcess
    , nonLocalizedExpandedProcess
    , nonLocalizedProcess
    , parseConfig
    , productionItemToLabel
    , quantityFromInt
    , quantityToInt
    , removeElement
    , removeElementTransform
    , scaleElementsToUnitMass
    , setElementMaterial
    , targetElementToString
    , toSearchableString
    , transformListToString
    , updateElementAmount
    , updateElementMaterialCountry
    , updateElementTransformCountry
    , updateItem
    , updateItemCustomName
    , validateItem
    )

import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Format as DataFormat
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Generic.Config as Config
import Data.Generic.ProductCategory exposing (ProductCategory)
import Data.Impact.Definition exposing (Definitions)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category exposing (Category)
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Transport as Transport
import Data.Unit as Unit
import Data.Uuid as Uuid exposing (Uuid)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Result.Extra as RE


type Id
    = Id Uuid


{-| A Component is a named collection of elements
-}
type alias Component =
    { comment : Maybe String
    , elements : List Element
    , id : Maybe Id
    , name : String
    , published : Bool
    , sectors : List Sector
    }


{-| Proxified for convenience
-}
type alias Config =
    Config.Config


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


{-| A Db-like interface holding components and processes
-}
type alias DataContainer db =
    { db
        | components : List Component
        , countries : List Country
        , definitions : Definitions
        , distances : Transport.Distances
        , processes : List Process
        , products : List ProductCategory
    }


{-| A compact representation of an amount of material and optional transformations of it
-}
type alias Element =
    { amount : Amount
    , material : LocalizedProcess
    , transforms : List LocalizedProcess
    }


{-| A full representation of an amount of material and optional transformations of it

Note: the `country` field is propagated from the parent component item, for convenience

-}
type alias ExpandedElement =
    { amount : Amount
    , material : ExpandedLocalizedProcess
    , transforms : List ExpandedLocalizedProcess
    }


type alias Index =
    Int


{-| A process id with an optional country
-}
type alias LocalizedProcess =
    { country : Maybe CountryCode.Code
    , id : Process.Id
    }


{-| A full process with an optional country
-}
type alias ExpandedLocalizedProcess =
    { country : Maybe Country
    , process : Process
    }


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


type alias Requirements db =
    { config : Config
    , db : DataContainer db
    , sector : Sector
    }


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


amountProcessToString : Amount -> Process -> String
amountProcessToString amount process =
    DataFormat.float 5 (Amount.toFloat amount)
        ++ Process.unitToString process.unit
        ++ " "
        ++ Process.getDisplayName process


{-| Fill unset element countries from each process default origin when known
-}
applyDefaultOrigins : List Process -> Component -> Component
applyDefaultOrigins processes component =
    let
        applyLocalizedProcess ({ country, id } as localizedProcess) =
            case country of
                Just _ ->
                    localizedProcess

                Nothing ->
                    { localizedProcess
                        | country =
                            processes
                                |> Process.findById id
                                |> Result.map Process.getDefaultOrigin
                                |> Result.withDefault Nothing
                    }
    in
    { component
        | elements =
            component.elements
                |> List.map
                    (\({ material, transforms } as element) ->
                        { element
                            | material = applyLocalizedProcess material
                            , transforms = List.map applyLocalizedProcess transforms
                        }
                    )
    }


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


decode : Decoder Component
decode =
    Decode.succeed Component
        |> DU.strictOptional "comment" Decode.string
        |> Decode.required "elements" (Decode.list decodeElement)
        |> DU.strictOptional "id" (Decode.map Id Uuid.decoder)
        |> Decode.required "name" Decode.string
        -- If there is no published field provided, we’re reading the values from
        -- static files and by default, all components in the static files should
        -- be considered as published
        |> Decode.optional "published" Decode.bool True
        |> Decode.required "scopes"
            (Decode.list Sector.decode
                |> Decode.map
                    (\sectors ->
                        if List.isEmpty sectors then
                            -- Always ensure at least one sector is present
                            [ Sector.Generic Sector.Object ]

                        else
                            sectors
                    )
            )


decodeCustom : Decoder Custom
decodeCustom =
    Decode.succeed Custom
        |> Decode.required "elements" (Decode.list decodeElement)
        |> DU.strictOptional "name" Decode.string


decodeElement : Decoder Element
decodeElement =
    Decode.succeed Element
        |> Decode.required "amount" Amount.decode
        |> Decode.required "material" decodeMaterial
        |> Decode.optional "transforms" decodeTransforms []


decodeLocalizedProcess : Decoder LocalizedProcess
decodeLocalizedProcess =
    Decode.succeed (\country id -> { country = country, id = id })
        |> DU.strictOptional "country" CountryCode.decode
        |> Decode.required "id" Process.decodeId


decodeMaterial : Decoder LocalizedProcess
decodeMaterial =
    Decode.oneOf
        [ decodeLocalizedProcess

        -- Backward-compatible decoder for materials when they were just process ids
        , Process.decodeId |> Decode.map nonLocalizedProcess
        ]


decodeTransforms : Decoder (List LocalizedProcess)
decodeTransforms =
    Decode.oneOf
        [ Decode.list decodeLocalizedProcess

        -- Backward-compatible decoder for transforms when they were just process ids
        , Decode.list (Process.decodeId |> Decode.map nonLocalizedProcess)
        ]


decodeUnitMass : Decoder Mass
decodeUnitMass =
    Decode.float
        |> Decode.andThen
            (\kilograms ->
                if kilograms > 0 then
                    Decode.succeed (Mass.kilograms kilograms)

                else
                    Decode.fail "La masse unitaire doit être strictement positive"
            )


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


decodeList : Decoder (List Component)
decodeList =
    Decode.list decode


decodeListFromJsonString : String -> Result String (List Component)
decodeListFromJsonString =
    Decode.decodeString decodeList
        >> Result.mapError Decode.errorToString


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


{-| Share of an element's mass in a component's unit mass.

When the unit mass is 0, the share is 0.

-}
elementMassShare : Mass -> Mass -> Split
elementMassShare elementMass unitMass =
    if unitMass == Quantity.zero then
        Split.zero

    else
        Mass.inKilograms elementMass
            / Mass.inKilograms unitMass
            |> clamp 0 1
            |> Split.fromFloat
            |> Result.withDefault Split.zero


elementToString : List Process -> Element -> Result String String
elementToString processes element =
    processes
        |> Process.findById element.material.id
        |> Result.map (amountProcessToString element.amount)


elementTransforms : TargetElement -> List Item -> List Process.Id
elementTransforms ( targetItem, elementIndex ) =
    itemElements targetItem
        >> LE.getAt elementIndex
        >> Maybe.map .transforms
        >> Maybe.map (List.map .id)
        >> Maybe.withDefault []


elementsToString : DataContainer db -> Component -> Result String String
elementsToString db component =
    component.elements
        |> RE.combineMap (elementToString db.processes)
        |> Result.map (String.join " | ")


emptyComponent : Component
emptyComponent =
    { comment = Nothing
    , elements = []
    , id = Nothing
    , name = ""
    , published = False
    , sectors = [ Sector.Generic Sector.Object ]
    }


encodeElement : Element -> Encode.Value
encodeElement element =
    EU.optionalPropertiesObject
        [ ( "amount", Amount.encode element.amount |> Just )
        , ( "material", encodeLocalizedProcess element.material |> Just )
        , ( "transforms"
          , if List.isEmpty element.transforms then
                Nothing

            else
                Just (element.transforms |> Encode.list encodeTransform)
          )
        ]


encodeLocalizedProcess : LocalizedProcess -> Encode.Value
encodeLocalizedProcess localizedProcess =
    case localizedProcess.country of
        Just country ->
            Encode.object
                [ ( "country", CountryCode.encode country )
                , ( "id", Process.encodeId localizedProcess.id )
                ]

        Nothing ->
            Process.encodeId localizedProcess.id


encodeTransform : LocalizedProcess -> Encode.Value
encodeTransform transform =
    encodeLocalizedProcess transform


encodeId : Id -> Encode.Value
encodeId =
    idToString >> Encode.string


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


{-| Turn an Element to an ExpandedElement
-}
expandElement : DataContainer db -> Element -> Result String ExpandedElement
expandElement ({ countries, processes } as db) { amount, material, transforms } =
    Ok (ExpandedElement amount)
        |> RE.andMap
            (Ok (\country process -> { country = country, process = process })
                |> RE.andMap (Country.resolveMaybe material.country countries)
                |> RE.andMap (Process.findById material.id processes)
            )
        |> RE.andMap (expandTransforms db transforms)


{-| Take a list of elements and resolve them with fully qualified processes
-}
expandElements : DataContainer db -> List Element -> Result String (List ExpandedElement)
expandElements db =
    RE.combineMap (expandElement db)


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


{-| Turn a list of localized processes into expanded localized processes
-}
expandTransforms : DataContainer db -> List LocalizedProcess -> Result String (List ExpandedLocalizedProcess)
expandTransforms { countries, processes } =
    List.map
        (\{ country, id } ->
            Ok ExpandedLocalizedProcess
                |> RE.andMap (Country.resolveMaybe country countries)
                |> RE.andMap (Process.findById id processes)
        )
        >> RE.combine


{-| Final element amount once the item unit mass is applied.

Take an element amount and apply the item unit mass ratio to it.

-}
finalElementAmount : DataContainer db -> Component -> Item -> Amount -> Result String Amount
finalElementAmount db component item amount =
    item.unitMass
        |> unitMassRatio db (item.custom |> customElements component)
        |> Result.map (\ratio -> amount |> Amount.applyRatio ratio)


{-| Lookup a Component from a provided Id
-}
findById : Id -> List Component -> Result String Component
findById id =
    LE.find (.id >> (==) (Just id))
        >> Result.fromMaybe ("Aucun composant avec id=" ++ idToString id)


{-| Retrieve a documentation link from config, if defined
Note: proxified from Config for convenience
-}
getDocLink : Config.Config -> Sector -> String -> Maybe String
getDocLink =
    Config.getDocLink


{-| Compute the mass of an element, as implied by its amount and process
-}
getElementMass : DataContainer db -> Element -> Result String Mass
getElementMass db element =
    expandElement db element
        |> Result.map (\{ amount, material } -> massFromProcess amount material.process)


{-| Get an element's country last transform if any, or the country of its material otherwise.
-}
getFinalElementCountry : ExpandedElement -> Maybe Country
getFinalElementCountry { material, transforms } =
    LE.last transforms
        |> Maybe.map .country
        |> Maybe.withDefault material.country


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


idFromString : String -> Result String Id
idFromString =
    Uuid.fromString >> Result.map Id


idToString : Id -> String
idToString (Id uuid) =
    Uuid.toString uuid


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


isEmpty : Component -> Bool
isEmpty component =
    List.isEmpty component.elements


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


{-| Converts a process amount to a mass in kilograms.

  - Kilogram processes: the amount is already a mass
  - Other units: amount × massPerUnit (density). Missing density yields 0 kg.

-}
massFromProcess : Amount -> Process -> Mass
massFromProcess amount process =
    Mass.kilograms <|
        if process.unit == Process.Kilogram then
            Amount.toFloat amount

        else
            Amount.toFloat amount * Maybe.withDefault 0 process.massPerUnit


nonLocalizedExpandedProcess : Process -> ExpandedLocalizedProcess
nonLocalizedExpandedProcess process =
    { country = Nothing, process = process }


nonLocalizedProcess : Process.Id -> LocalizedProcess
nonLocalizedProcess id =
    { country = Nothing, id = id }


{-| Proxified for convenience
-}
parseConfig : DataContainer db -> String -> Result String Config
parseConfig =
    Config.parse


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


toSearchableString : DataContainer db -> Component -> String
toSearchableString db component =
    String.join " "
        [ component.id |> Maybe.map idToString |> Maybe.withDefault ""
        , component.name
        , component.comment |> Maybe.withDefault ""
        , component |> elementsToString db |> Result.withDefault ""
        ]


transformListToString : List ExpandedLocalizedProcess -> String
transformListToString =
    List.map
        (\{ country, process } ->
            Process.getDisplayName process
                ++ (case country of
                        Just { name } ->
                            " (" ++ name ++ ")"

                        Nothing ->
                            ""
                   )
        )
        >> String.join ", "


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
