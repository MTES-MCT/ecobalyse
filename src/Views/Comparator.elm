module Views.Comparator exposing
    ( ChartEntry
    , ComparisonType(..)
    , chartSeries
    , comparisonTypeToString
    , view
    )

import Data.Bookmark as Bookmark exposing (Bookmark)
import Data.Complement as Complement
import Data.Db exposing (Db)
import Data.Food.Recipe as Recipe
import Data.Generic.Config as GenericConfig
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Results as Results
import Data.Generic.Simulator as GenericSimulator
import Data.Impact as Impact
import Data.Impact.Definition as Definition exposing (Definition, Definitions)
import Data.ImpactSet as ImpactSet
import Data.Sector as Sector
import Data.Session as Session exposing (Session)
import Data.Textile.Simulator as TextileSimulator
import Dict
import Html exposing (..)
import Html.Attributes as Attr exposing (..)
import Html.Events exposing (..)
import Json.Encode as Encode
import Result.Extra as RE
import Set
import Views.Alert as Alert
import Views.Container as Container
import Views.Events as Events


type alias Config msg =
    { bookmarkBeingOvered : Maybe Bookmark
    , comparisonType : ComparisonType
    , impact : Definition
    , onDragLeaveBookmark : msg
    , onDragOverBookmark : Bookmark -> msg
    , onDragStartBookmark : Bookmark -> msg
    , onDropBookmark : Bookmark -> msg
    , selectAll : msg
    , selectNone : msg
    , session : Session
    , switchComparisonType : ComparisonType -> msg
    , toggle : Bookmark -> (Bool -> msg)
    }


type ComparisonType
    = IndividualImpacts
    | Stages
    | Subscores
    | Total


type alias ChartsData =
    { complementsImpact : Complement.ComplementsImpacts
    , impacts : ImpactSet.Impacts
    , label : String
    , stagesImpacts : ImpactSet.StagesImpacts
    }


type alias ChartEntry =
    { color : String
    , name : String
    , value : Float
    }


type alias Requirements =
    { componentConfig : GenericConfig.Config
    , db : Db
    }


view : Config msg -> Html msg
view config =
    Container.fluid []
        [ div [ class "row" ]
            [ sidebarView config
                |> div [ class "col-lg-4 border-end fs-7 p-0" ]
            , comparatorView config
                |> div [ class "col-lg-8 px-4 py-2 overflow-auto", style "min-height" "500px" ]
            ]
        ]


sidebarView : Config msg -> List (Html msg)
sidebarView config =
    [ div [ class "p-2 ps-3 mb-0 text-muted" ]
        [ text "Sélectionnez des simulations pour les comparer"
        ]
    , div [ class "text-center" ]
        [ button [ class "btn btn-sm btn-link pt-0", onClick config.selectAll ] [ text "tout sélectionner" ]
        , button [ class "btn btn-sm btn-link pt-0", onClick config.selectNone ] [ text "tout désélectionner" ]
        ]
    , config.session.store.bookmarks
        |> List.map
            (\bookmark ->
                let
                    ( description, isCompared ) =
                        ( bookmark
                            |> Bookmark.toQueryDescription config.session.db
                        , config.session.store.comparedSimulations
                            |> Set.member (Bookmark.toId bookmark)
                        )
                in
                label
                    [ class "form-check-label list-group-item text-nowrap ps-3 ms-1"
                    , classList [ ( "over", config.bookmarkBeingOvered == Just bookmark ) ]
                    , title description
                    , draggable "true"
                    , Events.onDragStart (config.onDragStartBookmark bookmark)
                    , Events.onDragLeave config.onDragLeaveBookmark
                    , Events.onDragOver (config.onDragOverBookmark bookmark)
                    , Events.onDrop (config.onDropBookmark bookmark)
                    ]
                    [ input
                        [ type_ "checkbox"
                        , class "form-check-input"
                        , onCheck (config.toggle bookmark)
                        , checked isCompared
                        ]
                        []
                    , span [ class "d-inline-flex align-middle gap-2 ps-2" ]
                        [ span [ class "me-2 fw-500" ] [ text bookmark.name ]
                        , if description /= bookmark.name then
                            span [ class "text-muted fs-7" ] [ text description ]

                          else
                            text ""
                        ]
                    ]
            )
        |> div [ class "list-group list-group-flush overflow-x-hidden ComparatorList" ]
    ]


addToComparison : Requirements -> Bookmark -> Result String ChartsData
addToComparison { componentConfig, db } { name, query } =
    case query of
        Bookmark.Food foodQuery ->
            foodQuery
                |> Recipe.compute db
                |> Result.map
                    (\( _, { recipe, total } as results ) ->
                        { complementsImpact = recipe.totalComplementsImpact
                        , impacts = total
                        , label = name
                        , stagesImpacts =
                            results
                                |> Recipe.toStagesImpacts Definition.Ecs
                        }
                    )

        Bookmark.Generic genericSector genericQuery ->
            genericQuery
                |> GenericSimulator.compute
                    { config = componentConfig
                    , db = db
                    , sector = Sector.Generic genericSector
                    }
                |> Result.map
                    (\lifeCycle ->
                        { complementsImpact =
                            lifeCycle.production
                                |> Results.extractComplementsImpacts
                                |> Complement.mapComplements (Maybe.map (ImpactSet.getImpact Definition.Ecs))
                        , impacts = LifeCycle.sumLifeCycleImpacts lifeCycle
                        , label = name
                        , stagesImpacts =
                            lifeCycle
                                |> GenericSimulator.toStagesImpacts Definition.Ecs
                        }
                    )

        Bookmark.Textile textileQuery ->
            textileQuery
                |> TextileSimulator.compute db componentConfig
                |> Result.map
                    (\simulator ->
                        { complementsImpact = simulator.complementsImpacts
                        , impacts = simulator.impacts
                        , label = name
                        , stagesImpacts =
                            simulator
                                |> TextileSimulator.toStagesImpacts Definition.Ecs
                        }
                    )


chartSeries : Requirements -> ComparisonType -> Bookmark -> Result String (List ChartEntry)
chartSeries ({ db } as reqs) comparisonType =
    addToComparison reqs
        >> Result.map (entriesFor comparisonType db.definitions)


comparatorView : Config msg -> List (Html msg)
comparatorView ({ session } as config) =
    let
        charts =
            session.store.bookmarks
                |> List.filterMap
                    (\bookmark ->
                        if Set.member (Bookmark.toId bookmark) session.store.comparedSimulations then
                            bookmark
                                |> addToComparison (toRequirements session)
                                |> Just

                        else
                            Nothing
                    )
                |> RE.combine
    in
    [ ((if Session.isAuthenticated session then
            [ ( "Sous-scores", Subscores )
            , ( "Impacts", IndividualImpacts )
            ]

        else
            []
       )
        ++ [ ( "Étapes", Stages )
           , ( "Total", Total )
           ]
      )
        |> List.map
            (\( label, toComparisonType ) ->
                li [ class "TabsTab nav-item", classList [ ( "active", config.comparisonType == toComparisonType ) ] ]
                    [ button
                        [ class "nav-link no-outline border-top-0 py-1"
                        , classList [ ( "active", config.comparisonType == toComparisonType ) ]
                        , onClick (config.switchComparisonType toComparisonType)
                        ]
                        [ text label ]
                    ]
            )
        |> ul [ class "Tabs nav nav-tabs nav-fill justify-content-end gap-3 mt-2 px-2" ]
    , case charts of
        Err error ->
            Alert.simple
                { attributes = []
                , close = Nothing
                , content = [ text error ]
                , level = Alert.Danger
                , title = Just "Erreur"
                }

        Ok [] ->
            p [ class "d-flex h-100 justify-content-center align-items-center pb-5" ]
                [ text "Sélectionnez une ou plusieurs simulations pour les comparer" ]

        Ok chartsData ->
            div [ Attr.class <| "h-100 " ++ comparisonTypeToClass config.comparisonType ]
                [ node "ecobalyse-comparator"
                    [ chartsData
                        |> encodeChartSeries (entriesFor config.comparisonType session.db.definitions)
                        |> attribute "data"
                    ]
                    []
                ]
    ]


encodeChartSeries : (ChartsData -> List ChartEntry) -> List ChartsData -> String
encodeChartSeries toEntries =
    Encode.list
        (\chartEntry ->
            Encode.object
                [ ( "label", Encode.string chartEntry.label )
                , ( "data"
                  , toEntries chartEntry
                        |> Encode.list encodeAggregatedScoreChartEntry
                  )
                ]
        )
        >> Encode.encode 0


encodeAggregatedScoreChartEntry : { color : String, name : String, value : Float } -> Encode.Value
encodeAggregatedScoreChartEntry entry =
    -- This is to be easily used with Highcharts.js in a Web Component
    Encode.object
        [ ( "name", Encode.string entry.name )
        , ( "y", Encode.float entry.value )
        , ( "color", Encode.string entry.color )
        ]


entriesFor : ComparisonType -> Definitions -> ChartsData -> List ChartEntry
entriesFor comparisonType definitions =
    case comparisonType of
        IndividualImpacts ->
            entriesForIndividualImpacts definitions

        Stages ->
            entriesForStages

        Subscores ->
            entriesForSubscores definitions

        Total ->
            entriesForTotal


entriesForIndividualImpacts : Definitions -> ChartsData -> List ChartEntry
entriesForIndividualImpacts definitions { complementsImpact, impacts } =
    let
        labelToOrder =
            [ "Changement climatique"
            , "Biodiversité locale"
            , "Acidification"
            , "Eutrophisation terrestre"
            , "Eutrophisation eaux douces"
            , "Eutrophisation marine"
            , "Écotoxicité de l'eau douce, corrigée"
            , "Utilisation des sols"
            , "Appauvrissement de la couche d'ozone"
            , "Radiations ionisantes"
            , "Formation d'ozone photochimique"
            , "Toxicité humaine - non-cancer, corrigée"
            , "Toxicité humaine - cancer, corrigée"
            , "Particules"
            , "Utilisation de ressources en eau"
            , "Utilisation de ressources fossiles"
            , "Utilisation de ressources minérales et métalliques"
            ]
                |> List.indexedMap (\index label -> ( label, index ))
                |> Dict.fromList

        labelComparison entry1 entry2 =
            let
                getOrder entry =
                    Dict.get entry.name labelToOrder

                label1Order =
                    getOrder entry1

                label2Order =
                    getOrder entry2
            in
            case ( label1Order, label2Order ) of
                ( Just index1, Just index2 ) ->
                    if index1 > index2 then
                        GT

                    else
                        LT

                _ ->
                    EQ
    in
    Complement.complementsImpactAsChartEntries complementsImpact
        ++ (impacts
                |> ImpactSet.getAggregatedScoreData definitions .ecoscoreData
                |> List.sortWith labelComparison
           )
        |> List.reverse


entriesForStages : ChartsData -> List ChartEntry
entriesForStages { stagesImpacts } =
    stagesImpacts
        |> ImpactSet.stagesImpactsAsChartEntries
        |> List.reverse


entriesForSubscores : Definitions -> ChartsData -> List ChartEntry
entriesForSubscores definitions { complementsImpact, impacts } =
    impacts
        |> ImpactSet.toProtectionAreas definitions
        |> (\{ biodiversity, climate, health, resources } ->
                List.reverse
                    [ Complement.totalComplementsImpactAsChartEntry complementsImpact
                    , { color = "#9025be", name = "Climat", value = Impact.toFloat climate }
                    , { color = "#00b050", name = "Biodiversité", value = Impact.toFloat biodiversity }
                    , { color = "#ffc000", name = "Santé environnementale", value = Impact.toFloat health }
                    , { color = "#0070c0", name = "Ressource", value = Impact.toFloat resources }
                    ]
           )


entriesForTotal : ChartsData -> List ChartEntry
entriesForTotal { impacts } =
    [ { color = "#333333"
      , name = "Impact total"
      , value =
            impacts
                |> ImpactSet.getImpact Definition.Ecs
                |> Impact.toFloat
      }
    ]


comparisonTypeToClass : ComparisonType -> String
comparisonTypeToClass comparisonType =
    case comparisonType of
        IndividualImpacts ->
            "individual-impacts"

        Stages ->
            "stages-impacts"

        Subscores ->
            "grouped-impacts"

        Total ->
            "total-impacts"


comparisonTypeToString : ComparisonType -> String
comparisonTypeToString comparisonType =
    case comparisonType of
        IndividualImpacts ->
            "Impacts"

        Stages ->
            "Étapes"

        Subscores ->
            "Sous-scores"

        Total ->
            "Total"


toRequirements : Session -> Requirements
toRequirements session =
    { componentConfig = session.componentConfig
    , db = session.db
    }
