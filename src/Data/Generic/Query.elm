module Data.Generic.Query exposing
    ( Assembly
    , DistributionProcessError(..)
    , ExpandedQuantifiedProcess
    , Packaging
    , Query
    , TransportOptions
    , addAssemblyOperation
    , addConsumption
    , decodeQuery
    , defaultDurability
    , defaultTransportOptions
    , emptyAssembly
    , emptyQuery
    , encodeBase64Query
    , encodeQuery
    , expandAssembly
    , expandConsumptions
    , expandPackagings
    , getAssemblyOperations
    , getAvailableDistributionProcesses
    , getConsumptions
    , getDeadstocks
    , getDistributionProcess
    , getDistributionProcessId
    , getPackagingProcessId
    , getTransportCooling
    , mapItems
    , packaging
    , parseBase64Query
    , queryToString
    , removeAssemblyOperation
    , removeConsumption
    , removePackaging
    , setQueryItems
    , setTransportByAir
    , setTransportCooling
    , tryMapItems
    , updateAssemblyCountry
    , updateConsumptionAmount
    , updateDistribution
    , updateDurability
    , updatePackagingAmount
    , updateProduct
    , updateRecyclable
    , validateQuery
    )

import Base64
import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Generic
    exposing
        ( DataContainer
        , Requirements
        , amountProcessToString
        )
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Generic.Config as Config
import Data.Generic.Consumption as Consumption exposing (Consumption)
import Data.Generic.Item
    exposing
        ( Index
        , Item
        , decodeItem
        , encodeItem
        , itemsToString
        , validateItem
        )
import Data.Generic.ProductCategory as ProductCategory exposing (ProductCategory)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Unit as Unit
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import List.Extra as LE
import Result.Extra as RE
import Url.Parser as Parser exposing (Parser)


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


type alias TransportOptions =
    { byAir : Split
    , cooling : Maybe Bool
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


decodePackaging : Decoder Packaging
decodePackaging =
    decodeQuantifiedProcess
        |> Decode.map Packaging


decodeQuantifiedProcess : Decoder QuantifiedProcess
decodeQuantifiedProcess =
    Decode.succeed QuantifiedProcess
        |> Decode.required "amount" Amount.decode
        |> Decode.required "processId" Process.decodeId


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


emptyAssembly : Assembly
emptyAssembly =
    { country = Nothing
    , operations = Nothing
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


encodePackaging : Packaging -> Encode.Value
encodePackaging (Packaging quantifiedProcess) =
    encodeQuantifiedProcess quantifiedProcess


encodeQuantifiedProcess : QuantifiedProcess -> Encode.Value
encodeQuantifiedProcess v =
    Encode.object
        [ ( "amount", v.amount |> Amount.toFloat |> Encode.float )
        , ( "processId", v.processId |> Process.encodeId )
        ]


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


getPackagingProcessId : Packaging -> Process.Id
getPackagingProcessId (Packaging { processId }) =
    processId


getProductCategory : List ProductCategory -> Query -> Maybe ProductCategory
getProductCategory products { product } =
    product
        |> resolveProductCategory products
        |> Result.toMaybe
        |> Maybe.withDefault Nothing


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


mapItems : (List Item -> List Item) -> Query -> Query
mapItems fn query =
    setQueryItems (fn query.items) query


packaging : Amount -> Process.Id -> Packaging
packaging amount =
    QuantifiedProcess amount >> Packaging


parseBase64Query : Parser (Maybe Query -> a) a
parseBase64Query =
    Parser.custom "QUERY" <|
        decodeBase64Query
            >> Result.toMaybe
            >> Just


quantifiedProcessesToString : String -> List ExpandedQuantifiedProcess -> String
quantifiedProcessesToString label processes =
    processes
        |> List.map (\{ amount, process } -> amountProcessToString amount process)
        |> String.join ", "
        |> (++) (label ++ "\u{00A0}: ")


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
queryProductToString db maybeProductId =
    case maybeProductId of
        Just productId ->
            ProductCategory.findById productId db.products
                |> Result.map (.label >> Just)

        Nothing ->
            Ok Nothing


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
    case maybeProductId of
        Just productId ->
            requirements.db.products
                |> ProductCategory.findById productId
                |> Result.andThen
                    (\product ->
                        if requirements.sector == Sector.Generic product.sector then
                            Ok productId

                        else
                            Err <|
                                "La catégorie de produit "
                                    ++ product.label
                                    ++ " n’est pas disponible pour le périmètre "
                                    ++ Sector.toLabel requirements.sector
                    )
                |> Result.map Just

        Nothing ->
            Ok Nothing
