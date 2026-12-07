module Data.Bookmark exposing
    ( Bookmark
    , Query(..)
    , decodeJsonList
    , encodeJsonList
    , findByFoodQuery
    , findByGenericQuery
    , findByTextileQuery
    , isFood
    , isGeneric
    , isTextile
    , replace
    , sort
    , toId
    , toQueryDescription
    )

import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Db exposing (Db)
import Data.Food.Query as FoodQuery
import Data.Food.Recipe as Recipe
import Data.Generic.Item as Item
import Data.Generic.Query as GenericQuery
import Data.Sector as Sector exposing (GenericSector, Sector)
import Data.Textile.Inputs as Inputs
import Data.Textile.Query as TextileQuery
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Pipeline as JDP
import Json.Encode as Encode
import List.Extra as LE
import Time exposing (Posix)


type alias Bookmark =
    { created : Posix
    , genericSector : Maybe GenericSector
    , name : String
    , query : Query
    }


type Query
    = Food FoodQuery.Query
    | Generic GenericSector GenericQuery.Query
    | Textile TextileQuery.Query


decode : Decoder Bookmark
decode =
    Decode.succeed Bookmark
        |> JDP.required "created" (Decode.map Time.millisToPosix Decode.int)
        |> DU.strictOptionalWithDefault "subScope" (Decode.maybe Sector.decodeGeneric) Nothing
        |> JDP.required "name" Decode.string
        |> JDP.required "query" decodeQuery
        |> Decode.map
            (\bookmark ->
                case ( bookmark.query, bookmark.genericSector ) of
                    ( Generic _ query, Just genericSector ) ->
                        { bookmark | query = Generic genericSector query }

                    _ ->
                        bookmark
            )


decodeJsonList : Decoder (List Bookmark)
decodeJsonList =
    Decode.list
        (Decode.oneOf
            [ -- raw json string
              decodeJsonBookmark

            -- well formed and valid bookmark object
            , Decode.map Just decode

            -- invalid json data structure
            , Decode.succeed Nothing
            ]
        )
        |> Decode.map (List.filterMap identity)


decodeJsonBookmark : Decoder (Maybe Bookmark)
decodeJsonBookmark =
    Decode.string
        |> Decode.map (Decode.decodeString decode >> Result.toMaybe)


decodeQuery : Decoder Query
decodeQuery =
    Decode.oneOf
        [ Decode.map Food FoodQuery.decode
        , Decode.map (Generic Sector.Object) (GenericQuery.decode [])
        , Decode.map Textile TextileQuery.decode
        ]


encode : Bookmark -> Encode.Value
encode v =
    EU.optionalPropertiesObject
        [ ( "created", v.created |> Time.posixToMillis |> Encode.int |> Just )
        , ( "name", Encode.string v.name |> Just )
        , ( "query", encodeQuery v.query |> Just )
        , ( "subScope", encodeGenericSector v.query )
        ]


encodeGenericSector : Query -> Maybe Encode.Value
encodeGenericSector query =
    case query of
        Generic genericSector _ ->
            Just (Sector.encodeGeneric genericSector)

        _ ->
            Nothing


encodeJsonList : List Bookmark -> Encode.Value
encodeJsonList =
    Encode.list (encode >> Encode.encode 0 >> Encode.string)


encodeQuery : Query -> Encode.Value
encodeQuery v =
    case v of
        Food query ->
            FoodQuery.encode query

        -- Note: generic sector is encoded at the parent bookmark record level
        Generic _ query ->
            GenericQuery.encode query

        Textile query ->
            TextileQuery.encode query


isFood : Bookmark -> Bool
isFood { query } =
    case query of
        Food _ ->
            True

        _ ->
            False


isGeneric : GenericSector -> Bookmark -> Bool
isGeneric genericSector { query } =
    case query of
        Generic bookmarkSector _ ->
            bookmarkSector == genericSector

        _ ->
            False


isTextile : Bookmark -> Bool
isTextile { query } =
    case query of
        Textile _ ->
            True

        _ ->
            False


findByQuery : Query -> List Bookmark -> Maybe Bookmark
findByQuery query =
    LE.find (.query >> (==) query)


findByFoodQuery : FoodQuery.Query -> List Bookmark -> Maybe Bookmark
findByFoodQuery foodQuery =
    findByQuery (Food foodQuery)


findByGenericQuery : GenericSector -> GenericQuery.Query -> List Bookmark -> Maybe Bookmark
findByGenericQuery genericSector =
    Generic genericSector >> findByQuery


findByTextileQuery : TextileQuery.Query -> List Bookmark -> Maybe Bookmark
findByTextileQuery textileQuery =
    findByQuery (Textile textileQuery)


replace : Bookmark -> List Bookmark -> List Bookmark
replace bookmark =
    LE.updateIf
        (.query >> (==) bookmark.query)
        (always bookmark)


sector : Bookmark -> Sector
sector bookmark =
    case bookmark.query of
        Food _ ->
            Sector.Food

        Generic genericSector _ ->
            Sector.Generic genericSector

        Textile _ ->
            Sector.Textile


sort : List Bookmark -> List Bookmark
sort =
    List.sortBy (.created >> Time.posixToMillis) >> List.reverse


toId : Bookmark -> String
toId bookmark =
    Sector.toString (sector bookmark) ++ ":" ++ bookmark.name


toQueryDescription : Db -> Bookmark -> String
toQueryDescription db bookmark =
    case bookmark.query of
        Food foodQuery ->
            foodQuery
                |> Recipe.fromQuery db
                |> Result.map Recipe.toString
                |> Result.withDefault bookmark.name

        Generic _ { items } ->
            items
                |> Item.itemsToString db
                |> Result.withDefault "N/A"

        Textile textileQuery ->
            textileQuery
                |> Inputs.fromQuery db
                |> Result.map (Inputs.toString db.textile.wellKnown)
                |> Result.withDefault bookmark.name
