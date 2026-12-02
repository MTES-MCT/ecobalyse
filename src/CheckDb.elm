port module CheckDb exposing (main)

import Data.Db exposing (Db)
import Data.Example as Example exposing (Example)
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.Config as GenericConfig
import Data.Generic.Consumption as Consumption exposing (Consumption)
import Data.Generic.Item as Item
import Data.Generic.ProductCategory as ProductCategory exposing (ProductCategory)
import Data.Process as Process exposing (Process)
import Data.Process.Category as ProcessCategory
import Data.Sector as Sector
import Data.Uuid as Uuid
import Dict exposing (Dict)
import Dict.Any as AnyDict
import List.Extra as LE
import Set exposing (Set)
import Static.ProdDb as ProdDb
import Static.ProdJson as ProdJson
import Static.TestDb as TestDb
import Static.TestJson as TestJson


type alias Flags =
    { componentConfigJson : String
    , detailedProcessesJson : Maybe String
    }


type alias Error =
    String


init : Flags -> ( (), Cmd () )
init flags =
    ( ()
    , case checkStaticDatabases flags of
        Err errors ->
            logAndExit { message = formatErrors errors, status = 1 }

        Ok message ->
            logAndExit { message = message, status = 0 }
    )


{-| Adds a titled error section only when the section has entries.
-}
addGroupedErrors : String -> List Error -> List Error -> List Error
addGroupedErrors label errors =
    (++) <|
        if List.isEmpty errors then
            []

        else
            (label ++ ":")
                :: (errors
                        |> LE.unique
                        |> List.map (\err -> "  - " ++ err)
                   )


backtick : String -> String
backtick string =
    "`" ++ string ++ "`"


{-| Validates component config JSON against a static database.
-}
checkComponentConfig : Db -> String -> List Error
checkComponentConfig db jsonConfig =
    case GenericConfig.parse db jsonConfig of
        Err err ->
            [ err ]

        Ok config ->
            checkDefaultExamples db config


{-| Validates that default example UUIDs in config point to existing examples
with matching sectors.
-}
checkDefaultExamples : Db -> GenericConfig.Config -> List Error
checkDefaultExamples db config =
    config.defaultExamples
        |> AnyDict.toList
        |> List.concatMap
            (\( sector, uuid ) ->
                case db.generic.examples |> Example.findByUuid uuid of
                    Err err ->
                        [ err ]

                    Ok example ->
                        if example.sector == sector then
                            []

                        else
                            [ "Default example"
                                ++ Uuid.toString uuid
                                ++ " doesn't belong to the sector "
                                ++ Sector.toString sector
                            ]
            )


{-| Returns missing component ids referenced by a component item.
-}
checkComponentItemId : Set String -> Item.Item -> List String
checkComponentItemId knownComponentStringIds item =
    item.id
        |> Maybe.map
            (Component.idToString
                >> (\stringId ->
                        if Set.member stringId knownComponentStringIds then
                            []

                        else
                            [ stringId ]
                   )
            )
        |> Maybe.withDefault []


{-| Validates process references used by generic components.
-}
checkComponentsProcessIds : Set String -> Db -> List Error
checkComponentsProcessIds knownProcessStringIds db =
    db.components
        |> List.filter (.sectors >> List.any Sector.isGeneric)
        |> List.concatMap
            (\component ->
                component.elements
                    |> List.concatMap
                        (\{ material, transforms } ->
                            (material.id |> checkProcessId knownProcessStringIds component "element.material")
                                ++ (transforms |> List.map .id |> List.concatMap (checkProcessId knownProcessStringIds component "element.transforms"))
                        )
            )


{-| Ensures a component-referenced process is allowed for the component sector.
-}
checkComponentProcessSector :
    Dict String Process
    -> Component
    -> Example query
    -> String
    -> Process.Id
    -> List Error
checkComponentProcessSector processes component example fieldName processId =
    let
        processIdString =
            Process.idToString processId
    in
    case processes |> Dict.get processIdString of
        Just process ->
            let
                missingSectors =
                    component.sectors
                        |> List.filter (\sector -> List.member sector process.sectors |> not)
            in
            if List.isEmpty missingSectors then
                []

            else
                formatError
                    [ "Process " ++ processLabel process
                    , "is not sectored for " ++ backtick (missingSectors |> List.map Sector.toString |> String.join ", ")
                    , "but is referenced in " ++ backtick fieldName
                    , "by component " ++ componentLabel component
                    , "used by example " ++ exampleLabel example
                    ]

        Nothing ->
            []


{-| Validates example/component sector compatibility and nested process sectors.
-}
checkComponentSectorMismatch : Dict String Process -> Example query -> Component -> List Error
checkComponentSectorMismatch processes example component =
    let
        sectorMismatchErrors =
            if List.member example.sector component.sectors then
                []

            else
                formatError
                    [ "Example " ++ exampleLabel example
                    , "references component " ++ componentLabel component
                    , "but sectors are incompatible"
                    ]

        processSectorErrors =
            component.elements
                |> List.concatMap
                    (\{ material, transforms } ->
                        []
                            |> (++) (material.id |> checkComponentProcessSector processes component example "element.material")
                            |> (++) (transforms |> List.map .id |> List.concatMap (checkComponentProcessSector processes component example "element.transforms"))
                    )
    in
    sectorMismatchErrors ++ processSectorErrors


{-| Checks that an Example consumptions are linked to existing sector-compatible processes.
-}
checkExampleConsumption : Dict String Process -> Example query -> Consumption -> List Error
checkExampleConsumption processes example consumption =
    let
        processIdString =
            Process.idToString consumption.processId
    in
    case processes |> Dict.get processIdString of
        Just process ->
            if List.member example.sector process.sectors then
                case Consumption.validate (Dict.values processes) consumption of
                    Err error ->
                        formatError
                            [ "Example " ++ exampleLabel example
                            , error
                            ]

                    Ok _ ->
                        []

            else
                formatError
                    [ "Example " ++ exampleLabel example
                    , "references process " ++ processLabel process
                    , "in consumptions but isn't sectored for " ++ backtick (Sector.toString example.sector)
                    ]

        Nothing ->
            formatError
                [ "Example " ++ exampleLabel example
                , "references missing process " ++ processIdString ++ " in consumptions"
                ]


{-| Resolves a component Item from within an Example query and validates its sector.
-}
checkExampleComponentItem : Dict String Process -> Dict String Component -> Example query -> Item.Item -> List Error
checkExampleComponentItem processes components example =
    .id
        >> Maybe.map Component.idToString
        >> Maybe.andThen (\id -> Dict.get id components)
        >> Maybe.map (checkComponentSectorMismatch processes example)
        >> Maybe.withDefault []


{-| Reports missing component ids referenced by generic examples.
-}
checkExamplesComponentIds : Set String -> Db -> List Error
checkExamplesComponentIds knownComponentStringIds db =
    db.generic.examples
        |> List.filter (.sector >> Sector.isGeneric)
        |> List.concatMap
            (\example ->
                example.query.items
                    |> List.concatMap (checkComponentItemId knownComponentStringIds)
                    |> List.concatMap
                        (\missingComponentId ->
                            formatError
                                [ "Missing component id " ++ missingComponentId
                                , "referenced by example " ++ exampleLabel example
                                ]
                        )
            )


{-| Runs sector checks between examples, their components, and referenced processes.
-}
checkExamplesSector : Db -> List Error
checkExamplesSector db =
    let
        ( processesMap, componentsMap ) =
            ( processById db.processes
            , componentById db.components
            )
    in
    db.generic.examples
        |> List.filter (.sector >> Sector.isGeneric)
        |> List.concatMap
            (\example ->
                List.concat
                    [ example.query.items
                        |> List.concatMap (checkExampleComponentItem processesMap componentsMap example)
                    , example.query.consumptions
                        |> Maybe.withDefault []
                        |> List.concatMap (checkExampleConsumption processesMap example)
                    ]
            )


{-| Checks that a product category assembly process exists, is sectored, is an assembly process, and is in kg.
-}
checkProductCategoryAssembly : Dict String Process -> ProductCategory -> Process.Id -> List Error
checkProductCategoryAssembly processes product processId =
    let
        processIdString =
            Process.idToString processId
    in
    case processes |> Dict.get processIdString of
        Just process ->
            if process.sectors |> List.member (Sector.Generic product.sector) |> not then
                formatError
                    [ "Product category " ++ productCategoryLabel product
                    , "references process " ++ processLabel process
                    , "in assembly but isn't sectored for " ++ backtick (Sector.toStringGeneric product.sector)
                    ]

            else if not (List.member ProcessCategory.Assembly process.categories) then
                formatError
                    [ "Product category " ++ productCategoryLabel product
                    , "references process " ++ processLabel process
                    , "in assembly but the process is not an assembly process"
                    ]

            else if process.unit /= Process.Kilogram then
                formatError
                    [ "Product category " ++ productCategoryLabel product
                    , "references process " ++ processLabel process
                    , "in assembly but the process unit is not kg"
                    ]

            else
                []

        Nothing ->
            formatError
                [ "Product category " ++ productCategoryLabel product
                , "references missing process " ++ processIdString ++ " in assembly"
                ]


{-| Validates process references used by generic product category assembly defaults.
-}
checkProductCategoryAssemblies : Db -> List Error
checkProductCategoryAssemblies db =
    db.products
        |> List.concatMap
            (\product ->
                product.assembly
                    |> List.concatMap (product |> checkProductCategoryAssembly (processById db.processes))
            )


{-| Checks that a product category consumption references an existing, sector-compatible process.
Amount is required unless the process is product-mass-dependent, and forbidden otherwise.
-}
checkProductCategoryConsumption : Dict String Process -> ProductCategory -> Consumption -> List Error
checkProductCategoryConsumption processes product consumption =
    let
        processIdString =
            Process.idToString consumption.processId
    in
    case processes |> Dict.get processIdString of
        Just process ->
            if process.sectors |> List.member (Sector.Generic product.sector) |> not then
                formatError
                    [ "Product category " ++ productCategoryLabel product
                    , "references process " ++ processLabel process
                    , "in consumptions but isn't sectored for " ++ backtick (Sector.toStringGeneric product.sector)
                    ]

            else
                case Consumption.validate (Dict.values processes) consumption of
                    Err error ->
                        formatError
                            [ "Product category " ++ productCategoryLabel product
                            , error
                            ]

                    Ok _ ->
                        []

        Nothing ->
            formatError
                [ "Product category " ++ productCategoryLabel product
                , "references missing process " ++ processIdString ++ " in consumptions"
                ]


{-| Validates process references used by generic product category consumptions.
-}
checkProductCategoryConsumptions : Db -> List Error
checkProductCategoryConsumptions db =
    db.products
        |> List.concatMap
            (\product ->
                product.consumptions
                    |> List.concatMap (product |> checkProductCategoryConsumption (processById db.processes))
            )


{-| Reports a missing process id referenced from a component field.
-}
checkProcessId : Set String -> Component -> String -> Process.Id -> List Error
checkProcessId knownProcessStringIds component fieldName processId =
    let
        processStringId =
            Process.idToString processId
    in
    if Set.member processStringId knownProcessStringIds |> not then
        formatError
            [ "Missing process id " ++ processStringId
            , "referenced by component " ++ componentLabel component
            , "in " ++ backtick fieldName
            ]

    else
        []


{-| Checks a static database and config comformity, then returns a list of errors.
-}
checkStaticDatabase : String -> String -> Result String Db -> List Error
checkStaticDatabase dbName config dbResult =
    let
        section title =
            dbName ++ " - " ++ title
    in
    case dbResult of
        Err errorMessage ->
            [] |> addGroupedErrors (section "Database decoding checks") [ errorMessage ]

        Ok db ->
            let
                ( knownComponentStringIds, knownProcessStringIds ) =
                    ( knownComponentIds db
                    , knownProcessIds db
                    )
            in
            []
                |> addGroupedErrors (section "Examples components checks") (checkExamplesComponentIds knownComponentStringIds db)
                |> addGroupedErrors (section "Components processes checks") (checkComponentsProcessIds knownProcessStringIds db)
                |> addGroupedErrors (section "Product category assembly checks") (checkProductCategoryAssemblies db)
                |> addGroupedErrors (section "Product category consumptions checks") (checkProductCategoryConsumptions db)
                |> addGroupedErrors (section "Scoping checks") (checkExamplesSector db)
                |> addGroupedErrors (section "Component config checks") (checkComponentConfig db config)


{-| Decodes the public databases and the fixture database.

Note: the detailed public database is checked when its process file is available and readable.

-}
checkStaticDatabases : Flags -> Result (List Error) String
checkStaticDatabases { componentConfigJson, detailedProcessesJson } =
    let
        dbsToCheck =
            List.filterMap identity
                [ detailedProcessesJson
                    |> Maybe.map (\detailedJson -> ( "Detailed Db", componentConfigJson, ProdDb.dbFromJsonStrings detailedJson ))
                , Just ( "Non-detailed Db", componentConfigJson, ProdDb.dbFromJsonStrings ProdJson.processesJson )
                , Just ( "Fixtures Db", TestJson.componentConfigJson, TestDb.dbFromJsonStrings TestJson.processesJson )
                ]

        dbNames =
            dbsToCheck
                |> List.map (\( dbName, _, _ ) -> dbName)
    in
    case
        dbsToCheck
            |> List.concatMap
                (\( dbName, config, dbResult ) ->
                    checkStaticDatabase dbName config dbResult
                )
    of
        [] ->
            dbNames
                |> List.map (\dbName -> "✅ " ++ dbName ++ " looks fine")
                |> String.join "\n"
                |> Ok

        errors ->
            Err errors


componentLabel : Component -> String
componentLabel component =
    quote component.name
        ++ " ("
        ++ backtick (component.sectors |> List.map Sector.toString |> String.join ", ")
        ++ ", "
        ++ (component.id
                |> Maybe.map Component.idToString
                |> Maybe.withDefault "N/A"
           )
        ++ ")"


{-| Builds a lookup map of components keyed by component id.
-}
componentById : List Component -> Dict String Component
componentById =
    List.filterMap
        (\component ->
            component.id
                |> Maybe.map (\componentId -> ( Component.idToString componentId, component ))
        )
        >> Dict.fromList


exampleLabel : Example query -> String
exampleLabel example =
    quote example.name
        ++ " ("
        ++ backtick (Sector.toString example.sector)
        ++ ", "
        ++ Uuid.toString example.id
        ++ ")"


formatError : List String -> List Error
formatError lines =
    case lines of
        [] ->
            []

        x :: xs ->
            (x :: List.map (\l -> "\n    " ++ l) xs)
                |> String.concat
                |> List.singleton


formatErrors : List Error -> Error
formatErrors errors =
    "Static DB checks failed:\n" ++ String.join "\n" errors


{-| Extracts all declared component ids from a database.
-}
knownComponentIds : Db -> Set String
knownComponentIds =
    .components
        >> List.filterMap .id
        >> List.map Component.idToString
        >> Set.fromList


{-| Extracts all declared process ids from a database.
-}
knownProcessIds : Db -> Set String
knownProcessIds =
    .processes
        >> List.map (.id >> Process.idToString)
        >> Set.fromList


{-| Builds a lookup map of processes keyed by process id.
-}
processById : List Process -> Dict String Process
processById =
    List.map (\process -> ( Process.idToString process.id, process ))
        >> Dict.fromList


processLabel : Process -> String
processLabel process =
    quote (Process.getDisplayName process)
        ++ " ("
        ++ Process.idToString process.id
        ++ ")"


productCategoryLabel : ProductCategory -> String
productCategoryLabel product =
    quote product.label
        ++ " ("
        ++ backtick (Sector.toStringGeneric product.sector)
        ++ ", "
        ++ ProductCategory.idToString product.id
        ++ ")"


quote : String -> String
quote string =
    "“" ++ string ++ "”"


main : Program Flags () ()
main =
    Platform.worker
        { init = init
        , subscriptions = always Sub.none
        , update = \_ _ -> ( (), Cmd.none )
        }


port logAndExit : { message : String, status : Int } -> Cmd msg
