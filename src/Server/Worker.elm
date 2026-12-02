port module Server.Worker exposing
    ( Model
    , Msg
    , handleRequest
    , input
    , output
    , worker
    )

import Data.Common.EncodeUtils as EU
import Data.Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Food.Ingredient as Ingredient
import Data.Food.Origin as Origin
import Data.Food.Query as FoodQuery
import Data.Food.Recipe as Recipe
import Data.Generic as Generic
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.ProductCategory as ProductCategory
import Data.Generic.Query as GenericQuery
import Data.Generic.Simulator as GenericSimulator
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Process as Process exposing (Process)
import Data.Process.Category as ProcessCategory
import Data.Sector as Sector exposing (GenericSector)
import Data.Textile.Inputs as Inputs
import Data.Textile.Material as Material exposing (Material)
import Data.Textile.Product as TextileProduct exposing (Product)
import Data.Textile.Query as TextileQuery
import Data.Textile.Simulator as Simulator exposing (Simulator)
import Data.Textile.WellKnown exposing (WellKnown)
import Data.Validation as Validation
import Dict
import Json.Encode as Encode
import List.Extra as LE
import Route as WebRoute
import Server.Request exposing (Request)
import Server.Route as Route


{-| The model is a list of cached databases; each cached database knows about
the component configuration, the database, and the raw processes JSON datas,
which may hold either restricted or detailed impacts data.

Notes:

  - even if this list may ever only contain two entries, the List API is
    convenient enough for retrieving a given cache entry.
  - this is how running the server api tests went from 80s just to 4s on
    a MacBook Pro M2 Max (and improved production api performances as well).

-}
type alias Model =
    List CachedDb


type Msg
    = Received Request


{-| Parsed database and component config, keyed by the raw processes JSON.

Authenticated requests receive detailed impacts, unauthenticated ones the public
processes file. Caching by that payload keeps the two datasets from mixing.

-}
type alias CachedDb =
    { config : Generic.Config
    , db : Db
    , processes : String
    }


type alias JsonResponse =
    ( Int, Encode.Value )


type alias GenericRequirements =
    { config : Generic.Config
    , db : Db
    , genericSector : GenericSector
    }


apiDocUrl : Request -> String
apiDocUrl request =
    serverRootUrl request ++ "#/api"


serverRootUrl : Request -> String
serverRootUrl request =
    request.protocol
        ++ "://"
        ++ request.host
        ++ (case request.version of
                Just version ->
                    "/versions/" ++ version ++ "/"

                Nothing ->
                    "/"
           )


sendResponse : Int -> Request -> Encode.Value -> Cmd Msg
sendResponse httpStatus { host, jsResponseHandler, method, protocol, url } body =
    Encode.object
        [ ( "status", Encode.int httpStatus )
        , ( "method", Encode.string method )
        , ( "protocol", Encode.string protocol )
        , ( "url", Encode.string url )
        , ( "host", Encode.string host )
        , ( "body", body )
        , ( "jsResponseHandler", jsResponseHandler )
        ]
        |> output


encodeValidationErrors : Request -> Validation.Errors -> Encode.Value
encodeValidationErrors request errors =
    Encode.object
        [ ( "error", Validation.encodeErrors errors )
        , ( "documentation", Encode.string <| apiDocUrl request )
        ]


toResponse : Request -> Result Validation.Errors Encode.Value -> JsonResponse
toResponse request encodedResult =
    case encodedResult of
        Err errors ->
            ( 400, encodeValidationErrors request <| errors )

        Ok encoded ->
            ( 200, encoded )


toAllImpactsSimple : Request -> WellKnown -> Simulator -> Encode.Value
toAllImpactsSimple request wellKnown { impacts, inputs } =
    Encode.object
        [ ( "webUrl", inputs |> toTextileWebUrl request Nothing |> Encode.string )
        , ( "impacts", ImpactSet.encode impacts )
        , ( "description", inputs |> Inputs.toString wellKnown |> Encode.string )
        , ( "query", inputs |> Inputs.toQuery |> TextileQuery.encode )
        ]


toFoodWebUrl : Request -> Definition.Trigram -> FoodQuery.Query -> String
toFoodWebUrl request trigram foodQuery =
    Just foodQuery
        |> WebRoute.FoodBuilder trigram
        |> WebRoute.toString
        |> (++) (serverRootUrl request)


toTextileWebUrl : Request -> Maybe Definition.Trigram -> Inputs.Inputs -> String
toTextileWebUrl request maybeTrigram textileQuery =
    Just (Inputs.toQuery textileQuery)
        |> WebRoute.TextileSimulator (Maybe.withDefault ImpactSet.default maybeTrigram)
        |> WebRoute.toString
        |> (++) (serverRootUrl request)


toDetailedTextileWebUrl : Request -> Simulator -> String
toDetailedTextileWebUrl request =
    .inputs >> toTextileWebUrl request Nothing


toSingleImpactSimple : Request -> WellKnown -> Definition.Trigram -> Simulator -> Encode.Value
toSingleImpactSimple request wellKnown trigram { impacts, inputs } =
    Encode.object
        [ ( "webUrl", toTextileWebUrl request (Just trigram) inputs |> Encode.string )
        , ( "impacts", ImpactSet.encodeSingleImpact impacts trigram )
        , ( "description", inputs |> Inputs.toString wellKnown |> Encode.string )
        , ( "query", inputs |> Inputs.toQuery |> TextileQuery.encode )
        ]


toFoodResults : Request -> FoodQuery.Query -> Recipe.Results -> Encode.Value
toFoodResults request query results =
    Encode.object
        [ ( "webUrl", query |> toFoodWebUrl request ImpactSet.default |> Encode.string )
        , ( "results", Recipe.encodeResults results )
        , ( "description", Encode.string "TODO" )
        , ( "query", FoodQuery.encode query )
        ]


executeFoodQuery : Request -> Db -> (Recipe.Results -> Encode.Value) -> FoodQuery.Query -> JsonResponse
executeFoodQuery request db encoder =
    Recipe.compute db
        >> Result.mapError Validation.fromErrorString
        >> Result.map (Tuple.second >> encoder)
        >> toResponse request


executeGenericQuery : GenericRequirements -> Request -> GenericQuery.Query -> JsonResponse
executeGenericQuery { config, db, genericSector } request query =
    query
        |> GenericSimulator.compute
            { config = config
            , db = db
            , sector = Sector.Generic genericSector
            }
        |> Result.mapError Validation.fromErrorString
        |> Result.map (toGenericResults request db genericSector query)
        |> toResponse request


executeTextileQuery : Request -> Db -> Generic.Config -> (Simulator -> Encode.Value) -> TextileQuery.Query -> JsonResponse
executeTextileQuery request db config encoder =
    Simulator.compute db config
        >> Result.mapError Validation.fromErrorString
        >> Result.map encoder
        >> toResponse request


encodeCountry : Country -> Encode.Value
encodeCountry { code, name } =
    Encode.object
        [ ( "code", CountryCode.encode code )
        , ( "name", Encode.string name )
        ]


encodeMaterial : Material -> Encode.Value
encodeMaterial { id, name } =
    Encode.object
        [ ( "id", Material.encodeId id )
        , ( "name", Encode.string name )
        ]


encodeProduct : Product -> Encode.Value
encodeProduct { id, name } =
    Encode.object
        [ ( "id", TextileProduct.encodeId id )
        , ( "name", Encode.string name )
        ]


encodeProcess : Process -> Encode.Value
encodeProcess process =
    Encode.object
        [ ( "id", process.id |> Process.idToString |> Encode.string )
        , ( "name", process |> Process.getDisplayName |> Encode.string )
        ]


encodeComponent : Component -> Encode.Value
encodeComponent { id, name } =
    EU.optionalPropertiesObject
        [ ( "id", id |> Maybe.map Component.encodeId )
        , ( "name", Encode.string name |> Just )
        ]


encodeGenericProcess : Process -> Encode.Value
encodeGenericProcess process =
    Encode.object
        [ ( "id", process.id |> Process.idToString |> Encode.string )
        , ( "name", process |> Process.getDisplayName |> Encode.string )
        , ( "unit", process.unit |> Process.unitToString |> Encode.string )
        , ( "categories", process.categories |> Encode.list ProcessCategory.encode )
        ]


encodeIngredient : Ingredient.Ingredient -> Encode.Value
encodeIngredient ingredient =
    Encode.object
        [ ( "id", Ingredient.idToString ingredient.id |> Encode.string )
        , ( "name", ingredient.name |> Encode.string )
        , ( "defaultOrigin", ingredient.defaultOrigin |> Origin.toLabel |> Encode.string )
        ]


encodeIngredients : List Ingredient.Ingredient -> Encode.Value
encodeIngredients ingredients =
    Encode.list encodeIngredient ingredients


{-| Retrieve a filtered list of processes; filters are applied using `AND` logic, and:

  - only `visible` processes are returned;
  - processes are always filtered against the generic sector provided.

-}
genericProcessesResponse : Db -> GenericSector -> List (Process -> Bool) -> JsonResponse
genericProcessesResponse db genericSector filters =
    filters
        |> List.foldl List.filter
            (db.processes
                |> List.filter .visible
                |> Sector.anyOf [ Sector.Generic genericSector ]
            )
        |> List.sortBy Process.getDisplayName
        |> Encode.list encodeGenericProcess
        |> respondWith 200


toGenericResults : Request -> Db -> GenericSector -> GenericQuery.Query -> LifeCycle.LifeCycle -> Encode.Value
toGenericResults request db genericSector query lifeCycle =
    EU.optionalPropertiesObject
        ([ ( "webUrl", toGenericWebUrl request genericSector query |> Encode.string |> Just )
         , ( "description", GenericQuery.toString db query |> Result.toMaybe |> Maybe.map Encode.string )
         , ( "query", GenericQuery.encode query |> Just )
         ]
            ++ (lifeCycle
                    |> LifeCycle.encodeApiResponse db.definitions query
                    |> List.map (\( key, value ) -> ( key, Just value ))
               )
        )


toGenericWebUrl : Request -> GenericSector -> GenericQuery.Query -> String
toGenericWebUrl request genericSector query =
    Just query
        |> WebRoute.GenericSimulator genericSector ImpactSet.default
        |> WebRoute.toString
        |> (++) (serverRootUrl request)


cmdRequest : CachedDb -> Request -> Cmd Msg
cmdRequest { config, db } request =
    let
        ( code, responseBody ) =
            handleConfiguredRequest db config request
    in
    sendResponse code request responseBody


respondWith : Int -> Encode.Value -> JsonResponse
respondWith =
    Tuple.pair


handleRequest : String -> Db -> Request -> JsonResponse
handleRequest componentConfigJson db request =
    case Generic.parseConfig db componentConfigJson of
        Err error ->
            ( 500, invalidServerConfigurationError error )

        Ok config ->
            handleConfiguredRequest db config request


handleConfiguredRequest : Db -> Generic.Config -> Request -> JsonResponse
handleConfiguredRequest db config request =
    case Route.endpoint db config request of
        -- GET routes
        Just Route.FoodGetCountryList ->
            db.countries
                |> Sector.anyOf [ Sector.Food ]
                |> Encode.list encodeCountry
                |> respondWith 200

        Just Route.FoodGetIngredientList ->
            db.food.ingredients
                |> encodeIngredients
                |> respondWith 200

        Just Route.FoodGetPackagingList ->
            db.processes
                |> Sector.anyOf [ Sector.Food ]
                |> List.filter (.categories >> List.member ProcessCategory.Packaging)
                |> Encode.list encodeProcess
                |> respondWith 200

        Just Route.FoodGetTransformList ->
            db.processes
                |> Sector.anyOf [ Sector.Food ]
                |> List.filter (.categories >> List.member ProcessCategory.Transform)
                |> Encode.list encodeProcess
                |> respondWith 200

        Just (Route.GenericGetAssemblyList genericSector) ->
            genericProcessesResponse db
                genericSector
                [ .categories >> List.member ProcessCategory.Assembly ]

        Just (Route.GenericGetCatalogList genericSector) ->
            db.components
                |> List.filter (not << Component.isEmpty)
                |> List.filter (.sectors >> List.member (Sector.Generic genericSector))
                |> Encode.list encodeComponent
                |> respondWith 200

        Just (Route.GenericGetCategoryList genericSector) ->
            db.products
                |> ProductCategory.findBySector genericSector
                |> Encode.list ProductCategory.encode
                |> respondWith 200

        Just (Route.GenericGetConsumptionList genericSector) ->
            genericProcessesResponse db
                genericSector
                [ .categories >> List.member ProcessCategory.Use ]

        Just (Route.GenericGetCountryList genericSector) ->
            db.countries
                |> Sector.anyOf [ Sector.Generic genericSector ]
                |> Encode.list encodeCountry
                |> respondWith 200

        Just (Route.GenericGetDistributionList genericSector) ->
            genericProcessesResponse db
                genericSector
                [ .categories >> List.member ProcessCategory.Distribution
                , .unit >> (==) Process.CubicMeter
                ]

        Just (Route.GenericGetMaterialList genericSector) ->
            genericProcessesResponse db
                genericSector
                [ .categories >> List.member ProcessCategory.Material
                , Process.hasCategory ProcessCategory.Packaging >> not
                ]

        Just (Route.GenericGetPackagingList genericSector) ->
            genericProcessesResponse db
                genericSector
                [ .categories >> List.member ProcessCategory.Packaging ]

        Just (Route.GenericGetTransformList _ (Err error)) ->
            Dict.singleton "materialType" error
                |> encodeValidationErrors request
                |> respondWith 400

        Just (Route.GenericGetTransformList genericSector (Ok materialType)) ->
            genericProcessesResponse db
                genericSector
                [ .categories >> List.member ProcessCategory.Transform
                , Process.getMaterialTypes >> List.member materialType
                ]

        Just Route.TextileGetCountryList ->
            db.countries
                |> Sector.anyOf [ Sector.Textile ]
                |> Encode.list encodeCountry
                |> respondWith 200

        Just Route.TextileGetMaterialList ->
            db.textile.materials
                |> Encode.list encodeMaterial
                |> respondWith 200

        Just Route.TextileGetProductList ->
            db.textile.products
                |> Encode.list encodeProduct
                |> respondWith 200

        Just Route.TextileGetTrimList ->
            db.components
                |> List.filter (.sectors >> List.member Sector.Textile)
                |> Encode.list encodeComponent
                |> respondWith 200

        -- POST routes
        Just (Route.FoodPostRecipe (Ok foodQuery)) ->
            executeFoodQuery request db (toFoodResults request foodQuery) foodQuery

        Just (Route.FoodPostRecipe (Err error)) ->
            encodeValidationErrors request error
                |> respondWith 400

        Just (Route.GenericPostSimulator genericSector (Ok query)) ->
            query |> executeGenericQuery (GenericRequirements config db genericSector) request

        Just (Route.GenericPostSimulator _ (Err error)) ->
            encodeValidationErrors request error
                |> respondWith 400

        Just (Route.TextilePostSimulator (Ok textileQuery)) ->
            textileQuery
                |> executeTextileQuery request db config (toAllImpactsSimple request db.textile.wellKnown)

        Just (Route.TextilePostSimulator (Err error)) ->
            encodeValidationErrors request error
                |> respondWith 400

        Just (Route.TextilePostSimulatorDetailed (Ok textileQuery)) ->
            textileQuery
                |> executeTextileQuery request
                    db
                    config
                    (\simulator ->
                        simulator |> Simulator.encode (toDetailedTextileWebUrl request simulator |> Just)
                    )

        Just (Route.TextilePostSimulatorDetailed (Err error)) ->
            encodeValidationErrors request error
                |> respondWith 400

        Just (Route.TextilePostSimulatorSingle (Ok textileQuery) trigram) ->
            textileQuery
                |> executeTextileQuery request db config (toSingleImpactSimple request db.textile.wellKnown trigram)

        Just (Route.TextilePostSimulatorSingle (Err error) _) ->
            encodeValidationErrors request error
                |> respondWith 400

        Nothing ->
            "Endpoint doesn't exist"
                |> Validation.fromErrorString
                |> encodeValidationErrors request
                |> respondWith 404


invalidServerConfigurationError : String -> Encode.Value
invalidServerConfigurationError error =
    Encode.string <| "Invalid server configuration: " ++ error


{-| Retrieve an already cached database for a given processes list (detailed or public).
-}
findCachedDb : String -> Model -> Maybe CachedDb
findCachedDb processes =
    LE.find (.processes >> (==) processes)


{-| Load the database from the static files and cache it in the model. Database is cached
in the model to avoid loading it from the static files every time we receive a request.
-}
loadAndCacheDb : (String -> Result String Db) -> String -> Model -> Request -> ( Model, Cmd Msg )
loadAndCacheDb dbFromProcesses componentConfigJson model request =
    case dbFromProcesses request.processes of
        Err error ->
            ( model
            , error
                |> Validation.fromErrorString
                |> encodeValidationErrors request
                |> sendResponse 503 request
            )

        Ok db ->
            case Generic.parseConfig db componentConfigJson of
                Err error ->
                    ( model
                    , invalidServerConfigurationError error |> sendResponse 500 request
                    )

                Ok config ->
                    let
                        cached =
                            { config = config
                            , db = db
                            , processes = request.processes
                            }
                    in
                    ( cached :: model, cmdRequest cached request )


update : (String -> Result String Db) -> String -> Msg -> Model -> ( Model, Cmd Msg )
update dbFromProcesses componentConfigJson msg model =
    case msg of
        Received request ->
            case findCachedDb request.processes model of
                Just cached ->
                    ( model, cmdRequest cached request )

                Nothing ->
                    loadAndCacheDb dbFromProcesses componentConfigJson model request


{-| A server worker. Requires a JSON database resolver and a component config JSON string to initialize.
-}
worker : (String -> Result String Db) -> String -> Program () Model Msg
worker dbFromProcesses componentConfigJson =
    Platform.worker
        { init = always ( [], Cmd.none )
        , subscriptions = always (input Received)
        , update = update dbFromProcesses componentConfigJson
        }


port input : (Request -> msg) -> Sub msg


port output : Encode.Value -> Cmd msg
