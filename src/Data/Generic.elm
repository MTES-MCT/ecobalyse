module Data.Generic exposing
    ( Assembly
    , Component
    , Config
    , Custom
    , DataContainer
    , DistributionProcessError(..)
    , Element
    , ExpandedElement
    , ExpandedItem
    , ExpandedLocalizedProcess
    , ExpandedQuantifiedProcess
    , Id
    , Index
    , Item
    , Packaging
    , ProductionItem(..)
    , Quantity
    , Query
    , Requirements
    , TargetElement
    , TargetItem
    , TransportOptions
    , addAssemblyOperation
    , addConsumption
    , addElement
    , addElementTransform
    , addItem
    , addOrSetProcess
    , applyDefaultOrigins
    , consumption
    , createItem
    , customElements
    , decode
    , decodeItem
    , decodeListFromJsonString
    , decodeQuery
    , defaultDurability
    , defaultTransportOptions
    , elementMassShare
    , elementTransforms
    , emptyAssembly
    , emptyComponent
    , emptyQuery
    , encodeBase64Query
    , encodeId
    , encodeItem
    , encodeQuery
    , expandAssembly
    , expandConsumptions
    , expandElement
    , expandElements
    , expandItems
    , expandPackagings
    , finalElementAmount
    , findById
    , getAssemblyOperations
    , getAvailableDistributionProcesses
    , getConsumptions
    , getDeadstocks
    , getDistributionProcess
    , getDistributionProcessId
    , getDocLink
    , getFinalElementCountry
    , getPackagingProcessId
    , getTransportCooling
    , idFromString
    , idToString
    , isEmpty
    , itemToComponent
    , itemToString
    , itemsToString
    , mapItems
    , massFromProcess
    , nonLocalizedExpandedProcess
    , nonLocalizedProcess
    , packaging
    , parseBase64Query
    , parseConfig
    , productionItemToLabel
    , quantityFromInt
    , quantityToInt
    , queryToString
    , removeAssemblyOperation
    , removeConsumption
    , removeElement
    , removeElementTransform
    , removePackaging
    , scaleElementsToUnitMass
    , setElementMaterial
    , setQueryItems
    , setTransportByAir
    , setTransportCooling
    , targetElementToString
    , toSearchableString
    , transformListToString
    , tryMapItems
    , updateAssemblyCountry
    , updateConsumptionAmount
    , updateDistribution
    , updateDurability
    , updateElementAmount
    , updateElementMaterialCountry
    , updateElementTransformCountry
    , updateItem
    , updateItemCustomName
    , updatePackagingAmount
    , updateProduct
    , updateRecyclable
    , validateItem
    , validateQuery
    )

import Base64
import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Format as DataFormat
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Generic.Config as Config
import Data.Generic.Consumption as Consumption exposing (Consumption)
import Data.Generic.ProductCategory as ProductCategory exposing (ProductCategory)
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
import Url.Parser as Parser exposing (Parser)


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


type alias Query =
    { assembly : Assembly
    , consumptions : Maybe (List Consumption)
    , distribution : Maybe Process.Id

    -- Note: component durability is experimental, future work may eventually be needed to
    -- reuse existing mechanics and handle holistic durability like it's implemented for textile,
    -- though it's still an ongoing discussion and we need to move forward and iterate.
    , durability : Maybe Unit.Ratio

    -- FIXME: Rename to composition? or production?
    , items : List Item
    , packagings : List Packaging
    , product : Maybe ProductCategory.Id

    -- FIXME: this should be Maybe Bool so we could have a product category default value
    , recyclable : Bool
    , transportOptions : TransportOptions
    }


{-| Assembly step query, composed of an optional localization and successive
transformations operated on the output mass of the production stage.

`operations` is `Nothing` when unspecified (product category default applies),
`Just []` when explicitly empty, and `Just [id, …]` when explicitly set.

-}
type alias Assembly =
    { country : Maybe CountryCode.Code
    , operations : Maybe (List Process.Id)
    }


{-| Errors related to distribution process handling and availability
-}
type DistributionProcessError
    = DistributionGenericError String
    | DistributionNothingAvailable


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


{-| Packaging process id and a quantity of its unit
-}
type Packaging
    = Packaging QuantifiedProcess


{-| A generic compact representation of a process and an amount of it.
This is used by `Packaging`.
-}
type alias QuantifiedProcess =
    { amount : Amount
    , processId : Process.Id
    }


{-| An expanded representation of a process and an amount of it.
This is used by resolved consumptions and packagings.
-}
type alias ExpandedQuantifiedProcess =
    { amount : Amount
    , process : Process
    }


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


type alias TransportOptions =
    { byAir : Split
    , cooling : Maybe Bool
    }


type alias Requirements db =
    { config : Config
    , db : DataContainer db
    , sector : Sector
    }


{-| Add a new assembly operation process to a query.
-}
addAssemblyOperation : Requirements db -> Process -> Query -> Query
addAssemblyOperation requirements process ({ assembly } as query) =
    { query
        | assembly =
            { assembly
                | operations = Just (getAssemblyOperations requirements query ++ [ process.id ])
            }
    }


addConsumption : Requirements db -> Process -> Query -> Query
addConsumption requirements process query =
    { query
        | consumptions =
            Just (getConsumptions requirements query ++ [ Consumption.fromProcess process ])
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


consumption : Maybe Amount -> Process.Id -> Consumption
consumption amount processId =
    { amount = amount, processId = processId }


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


decodeBase64Query : String -> Result String Query
decodeBase64Query =
    Base64.decode
        >> Result.andThen
            (Decode.decodeString (decodeQuery [])
                >> Result.mapError Decode.errorToString
            )


{-| Decodes and validates a consumption from a list of processes.
-}
decodeConsumption : List Process -> Decoder Consumption
decodeConsumption processes =
    if List.isEmpty processes then
        Consumption.decode

    else
        Consumption.decodeAndValidate processes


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


decodePackaging : Decoder Packaging
decodePackaging =
    decodeQuantifiedProcess
        |> Decode.map Packaging


decodeQuantifiedProcess : Decoder QuantifiedProcess
decodeQuantifiedProcess =
    Decode.succeed QuantifiedProcess
        |> Decode.required "amount" Amount.decode
        |> Decode.required "processId" Process.decodeId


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


decodeQuery : List Process -> Decoder Query
decodeQuery processes =
    decodeAssembly
        |> Decode.andThen
            (\assembly ->
                Decode.succeed (Query assembly)
                    |> DU.strictOptional "consumptions" (Decode.list (decodeConsumption processes))
                    |> DU.strictOptional "distribution" Process.decodeId
                    |> DU.strictOptional "durability" Unit.decodeRatio
                    |> Decode.required "components" (Decode.list decodeItem)
                    |> Decode.optional "packagings" (Decode.list decodePackaging) []
                    |> DU.strictOptional "product" ProductCategory.decodeId
                    |> Decode.optional "recyclable" Decode.bool True
                    |> Decode.optional "transportOptions" decodeTransportOptions defaultTransportOptions
            )


{-| Assembly field decoder
-}
decodeAssembly : Decoder Assembly
decodeAssembly =
    Decode.oneOf
        [ Decode.field "assembly"
            (Decode.succeed Assembly
                |> DU.strictOptional "country" CountryCode.decode
                |> DU.strictOptional "operations" (Decode.list Process.decodeId)
            )
        , Decode.field "assemblyCountry" CountryCode.decode
            |> Decode.map (\country -> { emptyAssembly | country = Just country })
        , Decode.succeed emptyAssembly
        ]


decodeTransportOptions : Decoder TransportOptions
decodeTransportOptions =
    Decode.succeed TransportOptions
        |> Decode.optional "byAir" Split.decodePercent Split.zero
        |> DU.strictOptional "cooling" Decode.bool


defaultDurability : Unit.Ratio
defaultDurability =
    Unit.ratio 1


defaultTransportOptions : TransportOptions
defaultTransportOptions =
    { byAir = Split.zero
    , cooling = Nothing
    }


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


emptyAssembly : Assembly
emptyAssembly =
    { country = Nothing
    , operations = Nothing
    }


emptyComponent : Component
emptyComponent =
    { comment = Nothing
    , elements = []
    , id = Nothing
    , name = ""
    , published = False
    , sectors = [ Sector.Generic Sector.Object ]
    }


emptyQuery : Query
emptyQuery =
    { assembly = emptyAssembly
    , consumptions = Nothing
    , distribution = Nothing
    , durability = Nothing
    , items = []
    , packagings = []
    , product = Nothing
    , recyclable = True
    , transportOptions = defaultTransportOptions
    }


encodeBase64Query : Query -> String
encodeBase64Query =
    encodeQuery >> Encode.encode 0 >> Base64.encode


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


encodePackaging : Packaging -> Encode.Value
encodePackaging (Packaging quantifiedProcess) =
    encodeQuantifiedProcess quantifiedProcess


encodeQuantifiedProcess : QuantifiedProcess -> Encode.Value
encodeQuantifiedProcess v =
    Encode.object
        [ ( "amount", v.amount |> Amount.toFloat |> Encode.float )
        , ( "processId", v.processId |> Process.encodeId )
        ]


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


encodeQuery : Query -> Encode.Value
encodeQuery query =
    EU.optionalPropertiesObject
        [ ( "assembly"
          , if query.assembly == emptyAssembly then
                Nothing

            else
                encodeAssembly query.assembly |> Just
          )
        , ( "components", query.items |> Encode.list encodeItem |> Just )
        , ( "consumptions", query.consumptions |> Maybe.map (Encode.list Consumption.encode) )
        , ( "distribution", query.distribution |> Maybe.map Process.encodeId )
        , ( "durability", query.durability |> Maybe.map Unit.encodeRatio )
        , ( "packagings"
          , if List.isEmpty query.packagings then
                Nothing

            else
                query.packagings |> Encode.list encodePackaging |> Just
          )
        , ( "product", query.product |> Maybe.map ProductCategory.encodeId )
        , ( "recyclable", query.recyclable |> Encode.bool |> Just )
        , ( "transportOptions", encodeTransportOptions query.transportOptions )
        ]


encodeAssembly : Assembly -> Encode.Value
encodeAssembly assembly =
    if assembly == emptyAssembly then
        Encode.null

    else
        EU.optionalPropertiesObject
            [ ( "country", assembly.country |> Maybe.map CountryCode.encode )
            , ( "operations", assembly.operations |> Maybe.map (Encode.list Process.encodeId) )
            ]


encodeTransportOptions : TransportOptions -> Maybe Encode.Value
encodeTransportOptions { byAir, cooling } =
    let
        fields =
            List.filterMap identity
                [ if byAir == defaultTransportOptions.byAir then
                    Nothing

                  else
                    Just ( "byAir", Split.encodePercent byAir )
                , cooling |> Maybe.map (\c -> ( "cooling", Encode.bool c ))
                ]
    in
    if List.isEmpty fields then
        Nothing

    else
        Just (Encode.object fields)


{-| Map assembly operations to their Process.
-}
expandAssembly : List Process -> List Process.Id -> Result String (List Process)
expandAssembly processes operations =
    operations
        |> RE.combineMap (\id -> processes |> Process.findById id)


{-| Resolve full use consumption processes linked to their respective ids
-}
expandConsumptions : List Process -> List Consumption -> Result String (List ExpandedQuantifiedProcess)
expandConsumptions processes =
    List.map
        (\useConsumption ->
            { amount = Maybe.withDefault (Amount.fromFloat 0) useConsumption.amount
            , processId = useConsumption.processId
            }
        )
        >> expandQuantifiedProcesses processes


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


{-| Resolve packaging Amount and fully qualified Process
-}
expandPackagings : List Process -> List Packaging -> Result String (List ExpandedQuantifiedProcess)
expandPackagings processes =
    List.map (\(Packaging quantifiedProcess) -> quantifiedProcess)
        >> expandQuantifiedProcesses processes


{-| Expands a QuantifiedProcess, resolving its Process.Id to an actuel Process
-}
expandQuantifiedProcesses : List Process -> List QuantifiedProcess -> Result String (List ExpandedQuantifiedProcess)
expandQuantifiedProcesses processes =
    List.map
        (\{ amount, processId } ->
            processes
                |> Process.findById processId
                |> Result.map (ExpandedQuantifiedProcess amount)
        )
        >> RE.combine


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


{-| Get the assembly operations:

  - from the query itself when set (`Just`, including an explicit empty list)
  - or the ones from the product category if not set
  - or an empty list if product category is not set

-}
getAssemblyOperations : Requirements db -> Query -> List Process.Id
getAssemblyOperations { db } query =
    case query.assembly.operations of
        Just operations ->
            operations

        Nothing ->
            query
                |> getProductCategory db.products
                |> Maybe.map .assembly
                |> Maybe.withDefault []


getAvailableDistributionProcesses : DataContainer db -> Sector -> List Process
getAvailableDistributionProcesses db sector =
    db.processes
        |> Sector.anyOf [ sector ]
        |> Process.listByCategory Category.Distribution
        |> List.filter (.unit >> (==) Process.CubicMeter)


{-| Get the use-stage consumptions:

  - from the query itself when set (`Just`, including an explicit empty list)
  - or the ones from the product category if not set
  - or an empty list if product category is not set

-}
getConsumptions : Requirements db -> Query -> List Consumption
getConsumptions { db } query =
    case query.consumptions of
        Just consumptions ->
            consumptions

        Nothing ->
            query
                |> getProductCategory db.products
                |> Maybe.map .consumptions
                |> Maybe.withDefault []


{-| Get the deadstock rate of query product category if any, or 0% by default.
-}
getDeadstocks : Requirements db -> Query -> Split
getDeadstocks { db } query =
    query
        |> getProductCategory db.products
        |> Maybe.map .deadstocks
        |> Maybe.withDefault Split.zero


{-| Get the distribution process:

  - from the query itself when set
  - or the one from the product category if not set
  - or the default one for the sector if product category is not set

-}
getDistributionProcessId : Requirements db -> Query -> Maybe Process.Id
getDistributionProcessId { config, db, sector } query =
    case query.distribution of
        Just processId ->
            Just processId

        Nothing ->
            case query |> getProductCategory db.products |> Maybe.andThen .distribution of
                Just processId ->
                    Just processId

                Nothing ->
                    config.distribution.defaultProcess
                        |> Sector.dictGetMaybe sector
                        |> Maybe.map .id


{-| Retrieve a documentation link from config, if defined
Note: proxified from Config for convenience
-}
getDocLink : Config.Config -> Sector -> String -> Maybe String
getDocLink =
    Config.getDocLink


{-| Retrieves a distribution process for a query, using an explicit distribution id
when provided, falling back to the selected product category default, then to the
sectored default from config.
-}
getDistributionProcess : Requirements db -> Query -> Result DistributionProcessError Process
getDistributionProcess ({ db, sector } as requirements) query =
    case getDistributionProcessId requirements query of
        Just processId ->
            getAvailableDistributionProcesses db sector
                |> Process.findById processId
                |> Result.mapError DistributionGenericError

        Nothing ->
            Err DistributionNothingAvailable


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


getPackagingProcessId : Packaging -> Process.Id
getPackagingProcessId (Packaging { processId }) =
    processId


getProductCategory : List ProductCategory -> Query -> Maybe ProductCategory
getProductCategory products { product } =
    product
        |> resolveProductCategory products
        |> Result.toMaybe
        |> Maybe.withDefault Nothing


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


{-| Get the to-distribution cooling option:

  - from the query itself when set
  - or the one from the product category if not set
  - or `False` if product category is not set

-}
getTransportCooling : Requirements db -> Query -> Bool
getTransportCooling { db } query =
    case query.transportOptions.cooling of
        Just cooling ->
            cooling

        Nothing ->
            query
                |> getProductCategory db.products
                |> Maybe.map .cooling
                |> Maybe.withDefault False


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


mapItems : (List Item -> List Item) -> Query -> Query
mapItems fn query =
    setQueryItems (fn query.items) query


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


packaging : Amount -> Process.Id -> Packaging
packaging amount =
    QuantifiedProcess amount >> Packaging


parseBase64Query : Parser (Maybe Query -> a) a
parseBase64Query =
    Parser.custom "QUERY" <|
        decodeBase64Query
            >> Result.toMaybe
            >> Just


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


quantifiedProcessesToString : String -> List ExpandedQuantifiedProcess -> String
quantifiedProcessesToString label processes =
    processes
        |> List.map (\{ amount, process } -> amountProcessToString amount process)
        |> String.join ", "
        |> (++) (label ++ "\u{00A0}: ")


quantityFromInt : Int -> Quantity
quantityFromInt int =
    Quantity int


quantityToInt : Quantity -> Int
quantityToInt (Quantity int) =
    int


queryAssemblyToString : DataContainer db -> Assembly -> Result String (Maybe String)
queryAssemblyToString db { country, operations } =
    Result.map2
        (\maybeCountry maybeOperations ->
            case ( maybeCountry, maybeOperations ) of
                ( Nothing, Nothing ) ->
                    Nothing

                ( Just name, Nothing ) ->
                    Just ("Assemblage (" ++ name ++ ")")

                ( Nothing, Just ops ) ->
                    Just ("Assemblage\u{00A0}: " ++ ops)

                ( Just name, Just ops ) ->
                    Just ("Assemblage (" ++ name ++ ")\u{00A0}: " ++ ops)
        )
        (case country of
            Just code ->
                Country.findByCode code db.countries
                    |> Result.map (.name >> Just)

            Nothing ->
                Ok Nothing
        )
        (case operations of
            Just [] ->
                Ok (Just "aucun")

            Just ids ->
                ids
                    |> RE.combineMap (\id -> Process.findById id db.processes |> Result.map Process.getDisplayName)
                    |> Result.map (String.join ", " >> Just)

            Nothing ->
                Ok Nothing
        )


queryConsumptionsToString : DataContainer db -> Maybe (List Consumption) -> Result String (Maybe String)
queryConsumptionsToString db maybeConsumptions =
    case maybeConsumptions of
        Just [] ->
            Ok Nothing

        Just consumptions ->
            expandConsumptions db.processes consumptions
                |> Result.map (quantifiedProcessesToString "Consommation" >> Just)

        Nothing ->
            Ok Nothing


queryDistributionToString : DataContainer db -> Maybe Process.Id -> Result String (Maybe String)
queryDistributionToString db maybeProcessId =
    case maybeProcessId of
        Just processId ->
            Process.findById processId db.processes
                |> Result.map (\process -> Just ("Distribution\u{00A0}: " ++ Process.getDisplayName process))

        Nothing ->
            Ok Nothing


queryItemsToString : DataContainer db -> List Item -> Result String (Maybe String)
queryItemsToString db items =
    if List.isEmpty items then
        Ok Nothing

    else
        itemsToString db items
            |> Result.map Just


queryPackagingsToString : DataContainer db -> List Packaging -> Result String (Maybe String)
queryPackagingsToString db packagings =
    if List.isEmpty packagings then
        Ok Nothing

    else
        expandPackagings db.processes packagings
            |> Result.map (quantifiedProcessesToString "Emballage" >> Just)


queryProductToString : DataContainer db -> Maybe ProductCategory.Id -> Result String (Maybe String)
queryProductToString { products } maybeProductId =
    maybeProductId
        |> resolveProductCategory products
        |> Result.map (Maybe.map .label)


queryToString : DataContainer db -> Query -> Result String String
queryToString db query =
    [ queryProductToString db query.product
    , queryItemsToString db query.items
    , queryAssemblyToString db query.assembly
    , queryPackagingsToString db query.packagings
    , queryDistributionToString db query.distribution
    , queryConsumptionsToString db query.consumptions
    ]
        |> RE.combine
        |> Result.map (List.filterMap identity >> String.join ", ")


removeAssemblyOperation : Requirements db -> Index -> Query -> Query
removeAssemblyOperation requirements index ({ assembly } as query) =
    { query
        | assembly =
            { assembly
                | operations = Just (getAssemblyOperations requirements query |> LE.removeAt index)
            }
    }


removeConsumption : Requirements db -> Index -> Query -> Query
removeConsumption requirements index query =
    { query | consumptions = Just (getConsumptions requirements query |> LE.removeAt index) }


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


removePackaging : Index -> Query -> Query
removePackaging index query =
    { query | packagings = query.packagings |> LE.removeAt index }


{-| Resolve and expand an optional product category id against the database:

  - `Ok Nothing` when no id is set
  - `Err` when the id is unknown

-}
resolveProductCategory : List ProductCategory -> Maybe ProductCategory.Id -> Result String (Maybe ProductCategory)
resolveProductCategory products maybeProductId =
    case maybeProductId of
        Just productId ->
            products
                |> ProductCategory.findById productId
                |> Result.map Just

        Nothing ->
            Ok Nothing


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


setQueryItems : List Item -> Query -> Query
setQueryItems items query =
    let
        currentAssembly =
            query.assembly
    in
    { query
        | assembly =
            { currentAssembly
                | country =
                    if List.isEmpty items then
                        Nothing

                    else
                        currentAssembly.country
            }
        , items = items
    }


setTransportByAir : Split -> Query -> Query
setTransportByAir byAir ({ transportOptions } as query) =
    { query | transportOptions = { transportOptions | byAir = byAir } }


setTransportCooling : Bool -> Query -> Query
setTransportCooling cooling ({ transportOptions } as query) =
    { query | transportOptions = { transportOptions | cooling = Just cooling } }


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


{-| Update a list of component items that may fail
-}
tryMapItems : (List Item -> Result String (List Item)) -> Query -> Result String Query
tryMapItems fn query =
    fn query.items
        |> Result.map (\items -> setQueryItems items query)


updateAssemblyCountry : Maybe CountryCode.Code -> Query -> Query
updateAssemblyCountry country ({ assembly } as query) =
    { query | assembly = { assembly | country = country } }


updateConsumptionAmount : Requirements db -> Index -> Amount -> Query -> Query
updateConsumptionAmount requirements index amount query =
    { query
        | consumptions =
            Just
                (getConsumptions requirements query
                    |> LE.updateAt index
                        (\useConsumption ->
                            case useConsumption.amount of
                                Just _ ->
                                    { useConsumption | amount = Just amount }

                                Nothing ->
                                    useConsumption
                        )
                )
    }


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


updateDistribution : Maybe Process.Id -> Query -> Query
updateDistribution maybeProcessId query =
    { query | distribution = maybeProcessId }


{-| Update the product in the query, resetting product-dependent fields along the way
-}
updateProduct : Maybe ProductCategory -> Query -> Query
updateProduct maybeProduct ({ assembly, transportOptions } as query) =
    let
        reset maybeProductId =
            { query
                | assembly = { assembly | operations = Nothing }
                , consumptions = Nothing
                , distribution = Nothing
                , product = maybeProductId
                , transportOptions = { transportOptions | cooling = Nothing }
            }
    in
    case maybeProduct of
        Just product ->
            if query.product == Just product.id then
                query

            else
                reset (Just product.id)

        Nothing ->
            reset Nothing


updateDurability : Unit.Ratio -> Query -> Query
updateDurability durability query =
    { query
        | durability =
            if durability == defaultDurability then
                Nothing

            else
                Just durability
    }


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


updatePackagingAmount : Index -> Amount -> Query -> Query
updatePackagingAmount index amount query =
    { query
        | packagings =
            query.packagings
                |> LE.updateAt index (\(Packaging p) -> Packaging { p | amount = amount })
    }


updateRecyclable : Bool -> Query -> Query
updateRecyclable recyclable query =
    { query | recyclable = recyclable }


validateAssembly : Requirements db -> Query -> Result String Assembly
validateAssembly requirements query =
    Ok Assembly
        |> RE.andMap (validateCountry requirements query.assembly.country)
        |> RE.andMap
            (getAssemblyOperations requirements query
                |> RE.combineMap (validateAssemblyProcessId requirements)
                |> Result.map (always query.assembly.operations)
            )


validateAssemblyProcessId : Requirements db -> Process.Id -> Result String Process.Id
validateAssemblyProcessId { db, sector } processId =
    case
        db.processes
            |> Sector.anyOf [ sector ]
            |> Process.findById processId
    of
        Err _ ->
            Err <|
                "Aucun procédé d’assemblage scopé "
                    ++ Sector.toLabel sector
                    ++ " avec cet id\u{202F}: "
                    ++ Process.idToString processId

        Ok process ->
            if not <| List.member Category.Assembly process.categories then
                Err "Le procédé n’est pas un assemblage"

            else if process.unit /= Process.Kilogram then
                Err "Le procédé d’assemblage doit accepter une masse en kg"

            else
                Ok process.id


validateConsumption : Requirements db -> Consumption -> Result String Consumption
validateConsumption requirements useConsumption =
    validateProcessId requirements useConsumption.processId
        |> Result.andThen (\_ -> Consumption.validate requirements.db.processes useConsumption)


validateCountry : Requirements db -> Maybe CountryCode.Code -> Result String (Maybe CountryCode.Code)
validateCountry { db, sector } maybeCountryCode =
    case maybeCountryCode of
        Just countryCode ->
            countryCode
                |> Country.validateForSector sector db.countries
                |> Result.map Just

        Nothing ->
            Ok Nothing


validateDistribution : Requirements db -> Maybe Process.Id -> Result String (Maybe Process.Id)
validateDistribution { db, sector } maybeProcessId =
    case maybeProcessId of
        Just processId ->
            case Process.findById processId db.processes of
                Err err ->
                    Err err

                Ok process ->
                    if not <| List.member Category.Distribution process.categories then
                        Err "Le procédé n'est pas une distribution"

                    else if process.unit /= Process.CubicMeter then
                        Err "Le procédé de distribution doit accepter un volume"

                    else if not <| List.member sector process.sectors then
                        Err <| "Le procédé " ++ Process.idToString processId ++ " n'est pas disponible pour le périmètre " ++ Sector.toLabel sector

                    else
                        Ok (Just processId)

        Nothing ->
            Ok Nothing


validateDurability : Requirements db -> Maybe Unit.Ratio -> Result String (Maybe Unit.Ratio)
validateDurability { config, sector } maybeDurability =
    case maybeDurability of
        Just durability ->
            if config.durability |> Config.sectorEnabled sector then
                durability
                    |> Config.validateDurability (Config.durabilityBounds sector config.durability)
                    |> Result.map Just

            else
                Err <| "La durabilité n'est pas activée pour le périmètre " ++ Sector.toLabel sector

        Nothing ->
            Ok Nothing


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


validatePackaging : Requirements db -> Packaging -> Result String Packaging
validatePackaging requirements (Packaging quantifiedProcess) =
    quantifiedProcess
        |> validateQuantifiedProcess requirements
        |> Result.map Packaging


validateProcessId : Requirements db -> Process.Id -> Result String Process.Id
validateProcessId { db, sector } processId =
    db.processes
        |> Sector.anyOf [ sector ]
        |> Process.findById processId
        |> Result.map .id
        |> Result.mapError
            (always <|
                "Aucun procédé scopé "
                    ++ Sector.toLabel sector
                    ++ " avec cet id: "
                    ++ Process.idToString processId
            )


validateQuantifiedProcess : Requirements db -> QuantifiedProcess -> Result String QuantifiedProcess
validateQuantifiedProcess requirements quantifiedProcess =
    Ok QuantifiedProcess
        |> RE.andMap (Amount.validate quantifiedProcess.amount)
        |> RE.andMap (validateProcessId requirements quantifiedProcess.processId)


validateQuery : Requirements db -> Query -> Result String Query
validateQuery ({ db } as requirements) query =
    Ok Query
        |> RE.andMap (validateAssembly requirements query)
        |> RE.andMap
            (getConsumptions requirements query
                |> RE.combineMap (validateConsumption requirements)
                |> Result.map (always query.consumptions)
            )
        |> RE.andMap (validateDistribution requirements (getDistributionProcessId requirements query))
        |> RE.andMap (validateDurability requirements query.durability)
        |> RE.andMap (query.items |> RE.combineMap (validateItem db.components))
        |> RE.andMap (query.packagings |> RE.combineMap (validatePackaging requirements))
        |> RE.andMap (validateProduct requirements query.product)
        |> RE.andMap (Ok query.recyclable)
        |> RE.andMap (Ok query.transportOptions)
        |> Result.mapError (\s -> "Requête invalide\u{202F}: " ++ s)


validateProduct : Requirements db -> Maybe ProductCategory.Id -> Result String (Maybe ProductCategory.Id)
validateProduct requirements maybeProductId =
    maybeProductId
        |> resolveProductCategory requirements.db.products
        |> Result.andThen
            (\maybeProduct ->
                case maybeProduct of
                    Just product ->
                        if requirements.sector == Sector.Generic product.sector then
                            Ok (Just product.id)

                        else
                            Err <|
                                "La catégorie de produit "
                                    ++ product.label
                                    ++ " n’est pas disponible pour le périmètre "
                                    ++ Sector.toLabel requirements.sector

                    Nothing ->
                        Ok Nothing
            )

