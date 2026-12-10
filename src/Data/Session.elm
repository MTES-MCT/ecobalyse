module Data.Session exposing
    ( Auth
    , EnabledSections
    , Notification(..)
    , Session
    , Store
    , checkComparedSimulations
    , clearNotifications
    , closeNotification
    , decodeRawStore
    , defaultExplorerSector
    , defaultStore
    , deleteBookmark
    , explorerSectors
    , genericQuery
    , getAccessToken
    , getAuth
    , hasAccessToDetailedImpacts
    , isAuthenticated
    , isSuperuser
    , logout
    , moveBookmark
    , moveListElement
    , notifyBackendError
    , replaceBookmark
    , saveBookmark
    , selectAllBookmarks
    , selectNoBookmarks
    , serializeStore
    , setAuth
    , toggleComparedSimulation
    , updateAuth
    , updateDbProcesses
    , updateFoodQuery
    , updateGenericQuery
    , updateStore
    , updateTextileQuery
    )

import Browser.Navigation as Nav
import Data.Bookmark as Bookmark exposing (Bookmark)
import Data.Common.DecodeUtils as DU
import Data.Db as Db exposing (Db)
import Data.Food.Query as FoodQuery
import Data.Generic.Config as Config exposing (Config)
import Data.Generic.Query as GenericQuery
import Data.Sector as Sector exposing (GenericSector)
import Data.Textile.Query as TextileQuery
import Data.User as User
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Pipeline as JDP
import Json.Encode as Encode
import List.Extra as LE
import Request.BackendHttp.Error as BackendError
import Request.Version exposing (Version)
import Set exposing (Set)


type alias Queries =
    { apparel : GenericQuery.Query
    , food : FoodQuery.Query
    , food2 : GenericQuery.Query
    , furniture : GenericQuery.Query
    , object : GenericQuery.Query
    , textile : TextileQuery.Query
    , veli : GenericQuery.Query
    }


type alias RawData =
    { config : String
    , db : Maybe Db.RawJsonStrings
    }


type alias Session =
    { clientUrl : String
    , componentConfig : Config
    , currentVersion : Version

    -- FIXME: db and detailedImpacts may be desynced; we should rather use a type
    --        to distinguish a detailed db from non-detailed one
    , db : Db
    , detailedImpacts : Bool
    , enabledSections : EnabledSections
    , matomo : { host : String, siteId : String }
    , navKey : Nav.Key
    , notifications : List Notification
    , plausible : { host : Maybe String }
    , queries : Queries
    , rawData : RawData
    , scalingoAppName : Maybe String
    , store : Store
    , versionPollSeconds : Int
    }


type alias EnabledSections =
    { apparel : Bool
    , food : Bool
    , food2 : Bool
    , furniture : Bool
    , objects : Bool
    , textile : Bool
    , veli : Bool
    }



-- Notifications


type Notification
    = BackendError BackendError.Error
    | GenericError String String
    | StoreDecodingError Decode.Error


clearNotifications : Session -> Session
clearNotifications session =
    { session | notifications = [] }


closeNotification : Notification -> Session -> Session
closeNotification notification ({ notifications } as session) =
    { session | notifications = notifications |> List.filter ((/=) notification) }


notifyBackendError : BackendError.Error -> Session -> Session
notifyBackendError backendError ({ notifications } as session) =
    { session | notifications = notifications ++ [ BackendError backendError ] }


notifyError : String -> String -> Session -> Session
notifyError title error ({ notifications } as session) =
    { session | notifications = notifications ++ [ GenericError title error ] }


notifyStoreDecodingError : Decode.Error -> Session -> Session
notifyStoreDecodingError error ({ notifications } as session) =
    { session | notifications = notifications ++ [ StoreDecodingError error ] }



-- Boomarks


deleteBookmark : Bookmark -> Session -> Session
deleteBookmark bookmark =
    updateStore
        (\store ->
            { store
                | bookmarks =
                    List.filter ((/=) bookmark) store.bookmarks
            }
        )


insertAt : Int -> a -> List a -> List a
insertAt index value list =
    List.concat [ List.take index list, [ value ], List.drop index list ]


moveListElement : a -> a -> List a -> List a
moveListElement from to list =
    case LE.elemIndex to list of
        Just toIndex ->
            list |> LE.remove from |> insertAt toIndex from

        Nothing ->
            list


moveBookmark : Bookmark -> Bookmark -> Session -> Session
moveBookmark dragged target =
    updateStore
        (\store ->
            { store
                | bookmarks =
                    store.bookmarks |> moveListElement dragged target
            }
        )


replaceBookmark : Bookmark -> Session -> Session
replaceBookmark bookmark =
    updateStore
        (\store ->
            { store
                | bookmarks = Bookmark.replace bookmark store.bookmarks
            }
        )


saveBookmark : Bookmark -> Session -> Session
saveBookmark bookmark =
    updateStore
        (\store ->
            { store
                | bookmarks =
                    bookmark :: store.bookmarks
            }
        )



-- Db
-- Queries


genericQuery : GenericSector -> Session -> GenericQuery.Query
genericQuery genericSector session =
    case genericSector of
        Sector.Apparel ->
            session.queries.apparel

        Sector.Food2 ->
            session.queries.food2

        Sector.Furniture ->
            session.queries.furniture

        Sector.Object ->
            session.queries.object

        Sector.Veli ->
            session.queries.veli


updateFoodQuery : FoodQuery.Query -> Session -> Session
updateFoodQuery foodQuery ({ queries } as session) =
    { session | queries = { queries | food = foodQuery } }


updateGenericQuery : GenericSector -> GenericQuery.Query -> Session -> Session
updateGenericQuery genericSector query ({ queries } as session) =
    case genericSector of
        Sector.Apparel ->
            { session | queries = { queries | apparel = query } }

        Sector.Food2 ->
            { session | queries = { queries | food2 = query } }

        Sector.Furniture ->
            { session | queries = { queries | furniture = query } }

        Sector.Object ->
            { session | queries = { queries | object = query } }

        Sector.Veli ->
            { session | queries = { queries | veli = query } }


updateTextileQuery : TextileQuery.Query -> Session -> Session
updateTextileQuery textileQuery ({ queries } as session) =
    { session | queries = { queries | textile = textileQuery } }



-- Comparator


checkComparedSimulations : Session -> Session
checkComparedSimulations =
    updateStore
        (\({ bookmarks, comparedSimulations } as store) ->
            { store
                | comparedSimulations =
                    if Set.isEmpty comparedSimulations then
                        -- Add max bookmarks to compared sims
                        bookmarks
                            |> Bookmark.sort
                            |> List.map Bookmark.toId
                            |> Set.fromList

                    else
                        -- Purge deleted bookmarks from compared sims
                        comparedSimulations
                            |> Set.filter
                                (\id ->
                                    bookmarks
                                        |> List.map Bookmark.toId
                                        |> List.member id
                                )
            }
        )


toggleComparedSimulation : Bookmark -> Bool -> Session -> Session
toggleComparedSimulation bookmark checked =
    updateStore
        (\store ->
            { store
                | comparedSimulations =
                    if checked then
                        Set.insert (Bookmark.toId bookmark) store.comparedSimulations

                    else
                        Set.remove (Bookmark.toId bookmark) store.comparedSimulations
            }
        )


selectAllBookmarks : Session -> Session
selectAllBookmarks =
    updateStore
        (\store ->
            { store
                | comparedSimulations =
                    store.bookmarks |> List.map Bookmark.toId |> Set.fromList
            }
        )


selectNoBookmarks : Session -> Session
selectNoBookmarks =
    updateStore (\store -> { store | comparedSimulations = Set.empty })



--
-- Auth
--


type alias Auth =
    { accessTokenData : User.AccessTokenData
    , user : User.User
    }


decodeAuth : Decoder Auth
decodeAuth =
    Decode.succeed Auth
        |> JDP.required "accessTokenData" User.decodeAccessTokenData
        |> JDP.required "user" User.decodeUser


encodeAuth : Auth -> Encode.Value
encodeAuth auth =
    Encode.object
        [ ( "accessTokenData", User.encodeAccessTokenData auth.accessTokenData )
        , ( "user", User.encodeUser auth.user )
        ]


getAccessToken : Session -> Maybe String
getAccessToken { store } =
    store.auth
        |> Maybe.map (.accessTokenData >> .accessToken)


getAuth : Session -> Maybe Auth
getAuth { store } =
    store.auth


isAuthenticated : Session -> Bool
isAuthenticated { store } =
    case store.auth of
        Just _ ->
            True

        Nothing ->
            False


hasAccessToDetailedImpacts : Session -> Bool
hasAccessToDetailedImpacts { store } =
    case store.auth of
        Just auth ->
            auth.user.profile.termsAccepted

        Nothing ->
            False


isSuperuser : Session -> Bool
isSuperuser =
    getAuth
        >> Maybe.map (.user >> .isSuperuser)
        >> Maybe.withDefault False


logout : Session -> Session
logout =
    setAuth Nothing


{-| Rebuild a Db and a Config from public raw data.
-}
loadDb : Session -> { detailedImpacts : Bool } -> Db -> Result String Session
loadDb session { detailedImpacts } db =
    session.rawData.config
        |> Config.parse db
        |> Result.map
            (\componentConfig ->
                { session
                    | componentConfig = componentConfig
                    , db = db
                    , detailedImpacts = detailedImpacts
                }
            )


{-| Rebuild a Db and a Config from public raw data
-}
usePublicDb : Session -> Result String Session
usePublicDb session =
    session.rawData.db
        |> Result.fromMaybe "Aucune donnée brute disponible en session pour reconstruire la base de données"
        |> Result.andThen Db.build
        |> Result.andThen (loadDb session { detailedImpacts = False })


setAuth : Maybe Auth -> Session -> Session
setAuth auth session =
    syncDetailedDb session
        (updateStore (\store -> { store | auth = auth }) session)


updateAuth : (Auth -> Auth) -> Session -> Session
updateAuth fn session =
    syncDetailedDb session
        (updateStore (\store -> { store | auth = Maybe.map fn store.auth }) session)


{-| A serializable data structure holding session information you want to share
across browser restarts, typically in localStorage.
-}
type alias Store =
    { auth : Maybe Auth
    , bookmarks : List Bookmark
    , comparedSimulations : Set String
    , usageCount : Int
    }


defaultStore : Store
defaultStore =
    { auth = Nothing
    , bookmarks = []
    , comparedSimulations = Set.empty
    , usageCount = 0
    }


decodeStore : Decoder Store
decodeStore =
    Decode.succeed Store
        |> DU.strictOptional "auth" decodeAuth
        |> JDP.optional "bookmarks" Bookmark.decodeJsonList []
        |> JDP.optional "comparedSimulations" (Decode.map Set.fromList (Decode.list Decode.string)) Set.empty
        |> JDP.optional "usageCount" Decode.int 0


encodeStore : Store -> Encode.Value
encodeStore store =
    Encode.object
        [ ( "comparedSimulations", store.comparedSimulations |> Encode.set Encode.string )
        , ( "bookmarks", store.bookmarks |> Bookmark.encodeJsonList )
        , ( "auth", store.auth |> Maybe.map encodeAuth |> Maybe.withDefault Encode.null )
        , ( "usageCount", Encode.int store.usageCount )
        ]


decodeRawStore : String -> Session -> Session
decodeRawStore rawStore session =
    case Decode.decodeString decodeStore rawStore of
        Err error ->
            session |> notifyStoreDecodingError error

        Ok store ->
            syncDetailedDb session { session | store = store }


{-| Handle session auth status transition wrt detailed impacts data access
-}
syncDetailedDb : Session -> Session -> Session
syncDetailedDb previous next =
    if hasAccessToDetailedImpacts previous && not (hasAccessToDetailedImpacts next) then
        case usePublicDb next of
            Err error ->
                next |> notifyError "Impossible de recharger la base avec les données publiques" error

            Ok publicSession ->
                publicSession

    else
        next


serializeStore : Store -> String
serializeStore =
    encodeStore >> Encode.encode 0


updateDbProcesses : String -> Session -> Session
updateDbProcesses rawDetailedProcessesJson session =
    case
        session.rawData.db
            |> Result.fromMaybe "Aucune donnée brute disponible en session pour reconstruire la base de données"
            |> Result.andThen (\dbRawJson -> Db.build { dbRawJson | processes = Db.rawJsonString rawDetailedProcessesJson })
            |> Result.andThen (loadDb session { detailedImpacts = True })
    of
        Err err ->
            session |> notifyError "Impossible de recharger la db avec les nouveaux procédés" err

        Ok newSession ->
            newSession


updateStore : (Store -> Store) -> Session -> Session
updateStore update session =
    { session | store = update session.store }



-- Explorer sectors


defaultExplorerSector : EnabledSections -> Sector.Sector
defaultExplorerSector enabledSections =
    case explorerSectors enabledSections of
        [] ->
            -- Fallback to generic food when no sectors are enabled
            Sector.Generic Sector.Food2

        sector :: _ ->
            sector


explorerSectors : EnabledSections -> List Sector.Sector
explorerSectors enabledSections =
    [ ( Sector.Generic Sector.Food2, .food2 )
    , ( Sector.Generic Sector.Object, .objects )
    , ( Sector.Generic Sector.Veli, .veli )
    , ( Sector.Generic Sector.Apparel, .apparel )
    , ( Sector.Generic Sector.Furniture, .furniture )
    ]
        |> List.filterMap
            (\( sector, isEnabled ) ->
                if isEnabled enabledSections then
                    Just sector

                else
                    Nothing
            )
