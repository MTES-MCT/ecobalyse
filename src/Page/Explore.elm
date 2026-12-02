module Page.Explore exposing
    ( Model
    , Msg
    , foodIngredientDetails
    , init
    , subscriptions
    , textileMaterialDetails
    , update
    , view
    )

import App exposing (Msg, PageUpdate)
import Browser.Events
import Browser.Navigation as Nav
import Csv.Encode as EncodeCsv exposing (Csv)
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Dataset as Dataset exposing (Dataset)
import Data.Db exposing (Db)
import Data.Example as Example exposing (Example)
import Data.Food.Ingredient as Ingredient exposing (Ingredient)
import Data.Food.Query as FoodQuery
import Data.Food.Recipe as Recipe
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.ProductCategory as ProductCategory exposing (ProductCategory)
import Data.Generic.Query as Query
import Data.Generic.Simulator as GenericSimulator
import Data.Impact as Impact
import Data.Impact.Definition as Definition exposing (Definition, Definitions)
import Data.ImpactSet as ImpactSet
import Data.Key as Key
import Data.Process as Process exposing (Process)
import Data.Sector as Sector exposing (Sector)
import Data.Session exposing (Session)
import Data.Textile.Material as Material exposing (Material)
import Data.Textile.Product as Product exposing (Product)
import Data.Textile.Query as TextileQuery
import Data.Textile.Simulator as Simulator
import Data.Uuid exposing (Uuid)
import Dict
import File.Download as Download
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (..)
import Page.Explore.Components as Components
import Page.Explore.Countries as ExploreCountries
import Page.Explore.FoodExamples as FoodExamples
import Page.Explore.FoodIngredients as FoodIngredients
import Page.Explore.GenericExamples as GenericExamples
import Page.Explore.Impacts as ExploreImpacts
import Page.Explore.Processes as Processes
import Page.Explore.ProductCategories as ProductCategories
import Page.Explore.Table as Table
import Page.Explore.TextileExamples as TextileExamples
import Page.Explore.TextileMaterials as TextileMaterials
import Page.Explore.TextileProducts as TextileProducts
import Ports
import Route
import Table as SortableTable exposing (defaultCustomizations)
import Views.Alert as Alert
import Views.Container as Container
import Views.Modal as ModalView


type alias Model =
    { dataset : Dataset
    , facetValues : Table.Facets
    , sector : Sector
    , search : String
    , tableState : SortableTable.State
    }


type Msg
    = CloseModal
    | DownloadCsv String Csv
    | OpenDetail String
    | SectorChange Sector
    | SetTableState SortableTable.State
    | ToggleFacetValue String String Bool
    | UpdateSearch String


init : Sector -> Dataset -> Session -> PageUpdate Model Msg
init sector dataset session =
    let
        initialSort =
            case dataset of
                Dataset.Components _ _ ->
                    "Nom"

                Dataset.Countries _ ->
                    "Nom"

                Dataset.FoodExamples _ ->
                    "Coût Environnemental"

                Dataset.FoodIngredients _ ->
                    "Identifiant"

                Dataset.GenericExamples _ _ ->
                    "Coût Environnemental"

                Dataset.Impacts _ ->
                    "Code"

                Dataset.Processes _ _ ->
                    "Nom"

                Dataset.ProductCategory _ _ ->
                    "Catégorie de produit"

                Dataset.TextileExamples _ ->
                    "Coût Environnemental"

                Dataset.TextileMaterials _ ->
                    "Identifiant"

                Dataset.TextileProducts _ ->
                    "Identifiant"
    in
    createPageUpdate session
        { dataset = dataset
        , facetValues = Dict.empty
        , sector = sector
        , search = ""
        , tableState = SortableTable.initialSort initialSort
        }


update : Session -> Msg -> Model -> PageUpdate Model Msg
update session msg model =
    case msg of
        CloseModal ->
            createPageUpdate session { model | dataset = model.dataset |> Dataset.reset }

        DownloadCsv filename csv ->
            createPageUpdate session model
                |> App.withCmds [ Download.string filename "text/csv" (csv |> EncodeCsv.toString) ]

        OpenDetail id ->
            createPageUpdate session { model | dataset = model.dataset |> Dataset.setIdFromString id }

        SectorChange sector ->
            { model | facetValues = Dict.empty, sector = sector }
                |> createPageUpdate session
                |> App.withCmds
                    [ (case model.dataset of
                        -- Try selecting the most appropriate tab when switching sector.
                        Dataset.Countries _ ->
                            Dataset.Countries Nothing

                        Dataset.Impacts _ ->
                            Dataset.Impacts Nothing

                        Dataset.Processes _ _ ->
                            Dataset.Processes sector Nothing

                        Dataset.ProductCategory _ _ ->
                            case Sector.toGenericSector sector of
                                Just newGenericSector ->
                                    Dataset.ProductCategory newGenericSector Nothing

                                Nothing ->
                                    Dataset.defaultDatasetFor sector

                        _ ->
                            Dataset.defaultDatasetFor sector
                      )
                        |> Route.Explore sector
                        |> Route.toString
                        |> Nav.pushUrl session.navKey
                    ]

        SetTableState tableState ->
            createPageUpdate session { model | tableState = tableState }

        ToggleFacetValue key value checked ->
            { model | facetValues = model.facetValues |> Table.updateFacets key value checked }
                |> createPageUpdate session
                |> App.withCmds
                    [ if checked then
                        -- scroll the facet card DOM element to top when it is checked
                        """[data-scroll-id="{key}"] label:first-child"""
                            |> String.replace "{key}" key
                            |> Ports.scrollIntoView

                      else
                        Cmd.none
                    ]

        UpdateSearch search ->
            createPageUpdate session { model | search = search }


{-| Create a page update preventing the body to be scrollable when one or more modals are opened.
-}
createPageUpdate : Session -> Model -> PageUpdate Model Msg
createPageUpdate session model =
    App.createUpdate session model
        |> App.withCmds
            [ if Dataset.isDetailed model.dataset then
                Ports.addBodyClass "prevent-scrolling"

              else
                Ports.removeBodyClass "prevent-scrolling"
            ]


datasetsMenuView : Model -> Html Msg
datasetsMenuView { sector, dataset } =
    Dataset.datasets sector
        |> List.map
            (\ds ->
                a
                    [ class "TabsTab nav-link"
                    , classList [ ( "active", Dataset.same ds dataset ) ]
                    , Route.href (Route.Explore sector ds)
                    ]
                    [ text (Dataset.label ds) ]
            )
        |> nav
            [ class "Tabs nav nav-tabs d-flex justify-content-end align-items-center gap-0 gap-sm-2"
            ]


sectorsMenuView : Session -> Model -> Html Msg
sectorsMenuView { enabledSections } model =
    div [ class "d-flex align-items-center gap-3" ]
        [ label [ class "fw-bold d-none d-sm-block", for "sector-selector" ]
            [ text "Secteur" ]
        , [ ( Sector.Food, enabledSections.food )
          , ( Sector.Generic Sector.Food2, enabledSections.food2 )
          , ( Sector.Generic Sector.Object, enabledSections.objects )
          , ( Sector.Textile, True )
          , ( Sector.Generic Sector.Veli, enabledSections.veli )
          , ( Sector.Generic Sector.Apparel, enabledSections.apparel )
          , ( Sector.Generic Sector.Furniture, enabledSections.furniture )
          ]
            |> List.filter Tuple.second
            |> List.map
                (\( sector, _ ) ->
                    option
                        [ selected <| model.sector == sector
                        , value <| Sector.toString sector
                        ]
                        [ text <| Sector.toLabel sector ]
                )
            |> select
                [ class "form-select"
                , id "sector-selector"
                , onInput
                    (Sector.fromString
                        >> Result.toMaybe
                        >> Maybe.withDefault Sector.Textile
                        >> SectorChange
                    )
                ]
        ]


detailsModal : Html Msg -> Html Msg
detailsModal content =
    ModalView.view
        { size = ModalView.Large
        , close = CloseModal
        , title = "Détail de l'enregistrement"
        , subTitle = Nothing
        , formAction = Nothing
        , content = [ content ]
        , footer = []
        }


alert : String -> Html Msg
alert error =
    div [ class "p-3 pb-0" ]
        [ Alert.simple
            { attributes = []
            , level = Alert.Danger
            , content = [ text error ]
            , title = Just "Erreur"
            , close = Nothing
            }
        ]


countriesExplorer :
    Db
    -> Table.Config Country Msg
    -> SortableTable.State
    -> Sector
    -> Maybe CountryCode.Code
    -> List (Html Msg)
countriesExplorer { distances, countries } tableConfig tableState sector maybeCode =
    [ countries
        |> List.filter (.sectors >> List.member sector)
        |> Table.viewList (.code >> CountryCode.toString >> OpenDetail)
            tableConfig
            tableState
            sector
            (ExploreCountries.table distances countries)
    , case maybeCode of
        Just code ->
            detailsModal
                (case Country.findByCode code countries of
                    Err error ->
                        alert error

                    Ok country ->
                        country
                            |> Table.viewDetails sector (ExploreCountries.table distances countries)
                )

        Nothing ->
            text ""
    ]


impactsExplorer :
    Definitions
    -> Table.Config Definition Msg
    -> SortableTable.State
    -> Sector
    -> Maybe Definition.Trigram
    -> List (Html Msg)
impactsExplorer definitions tableConfig tableState sector maybeTrigram =
    [ Definition.toList definitions
        |> List.sortBy (.trigram >> Definition.toString)
        |> Table.viewList (.trigram >> Definition.toString >> OpenDetail)
            tableConfig
            tableState
            sector
            ExploreImpacts.table
    , maybeTrigram
        |> Maybe.map (\trigram -> Definition.get trigram definitions)
        |> Maybe.map (Table.viewDetails sector ExploreImpacts.table)
        |> Maybe.map detailsModal
        |> Maybe.withDefault (text "")
    ]


foodExamplesExplorer :
    Db
    -> Table.Config ( Example FoodQuery.Query, { score : Float, per100g : Float } ) Msg
    -> SortableTable.State
    -> Maybe Uuid
    -> List (Html Msg)
foodExamplesExplorer db tableConfig tableState maybeId =
    let
        scoredExamples =
            db.food.examples
                |> List.map
                    (\example ->
                        ( example
                        , { score = getFoodScore db example
                          , per100g = getFoodScorePer100g db example
                          }
                        )
                    )
                |> List.sortBy (Tuple.first >> .name)

        max =
            { maxScore =
                scoredExamples
                    |> List.map (Tuple.second >> .score)
                    |> List.maximum
                    |> Maybe.withDefault 0
            , maxPer100g =
                scoredExamples
                    |> List.map (Tuple.second >> .per100g)
                    |> List.maximum
                    |> Maybe.withDefault 0
            }
    in
    [ scoredExamples
        |> List.filter (Tuple.first >> .query >> (/=) FoodQuery.empty)
        |> List.sortBy (Tuple.first >> .name)
        |> Table.viewList (Tuple.first >> .id >> Data.Uuid.toString >> OpenDetail)
            tableConfig
            tableState
            Sector.Food
            (FoodExamples.table max)
    , case maybeId of
        Just id ->
            detailsModal
                (case Example.findByUuid id db.food.examples of
                    Err error ->
                        alert error

                    Ok example ->
                        Table.viewDetails Sector.Food
                            (FoodExamples.table max)
                            ( example
                            , { score = getFoodScore db example
                              , per100g = getFoodScorePer100g db example
                              }
                            )
                )

        Nothing ->
            text ""
    ]


foodIngredientsExplorer :
    Db
    -> Table.Config Ingredient Msg
    -> SortableTable.State
    -> Maybe Ingredient.Id
    -> List (Html Msg)
foodIngredientsExplorer { food } tableConfig tableState maybeId =
    [ food.ingredients
        |> List.sortBy .name
        |> Table.viewList (.id >> Ingredient.idToString >> OpenDetail)
            tableConfig
            tableState
            Sector.Food
            FoodIngredients.table
    , case maybeId of
        Just id ->
            detailsModal
                (case Ingredient.findById id food.ingredients of
                    Err error ->
                        alert error

                    Ok ingredient ->
                        foodIngredientDetails ingredient
                )

        Nothing ->
            text ""
    ]


foodIngredientDetails : Ingredient -> Html msg
foodIngredientDetails =
    Table.viewDetails Sector.Food FoodIngredients.table


processesExplorer :
    Session
    -> Sector
    -> Table.Config Process Msg
    -> SortableTable.State
    -> Maybe Process.Id
    -> List (Html Msg)
processesExplorer session sector tableConfig tableState maybeId =
    let
        sectoredProcesses =
            session.db.processes
                |> Sector.anyOf [ sector ]
    in
    [ sectoredProcesses
        |> List.sortBy Process.getDisplayName
        |> Table.viewList (.id >> Process.idToString >> OpenDetail)
            tableConfig
            tableState
            sector
            (Processes.table session)
    , case maybeId of
        Just id ->
            detailsModal
                (case Process.findById id sectoredProcesses of
                    Err error ->
                        alert error

                    Ok process ->
                        process
                            |> Table.viewDetails sector (Processes.table session)
                )

        Nothing ->
            text ""
    ]


componentsExplorer :
    Session
    -> Sector
    -> Table.Config Component Msg
    -> SortableTable.State
    -> Maybe Component.Id
    -> List (Html Msg)
componentsExplorer session sector tableConfig tableState maybeId =
    let
        sectoredComponents =
            session.db.components |> List.filter (.sectors >> List.member sector)
    in
    [ sectoredComponents
        |> List.sortBy .name
        |> Table.viewList
            -- @FIXME: the need for a Maybe.withDefault here looks bad
            (.id >> Maybe.map Component.idToString >> Maybe.withDefault "" >> OpenDetail)
            tableConfig
            tableState
            sector
            (Components.table session)
    , case maybeId of
        Just id ->
            detailsModal
                (case Component.findById id sectoredComponents of
                    Err error ->
                        alert error

                    Ok component ->
                        component
                            |> Table.viewDetails sector (Components.table session)
                )

        Nothing ->
            text ""
    ]


genericExamplesExplorer :
    Session
    -> Table.Config ( Example Query.Query, { score : Float, per100g : Float } ) Msg
    -> SortableTable.State
    -> Sector.GenericSector
    -> Maybe Uuid
    -> List (Html Msg)
genericExamplesExplorer session tableConfig tableState genericSector maybeId =
    let
        sector =
            Sector.Generic genericSector

        scoredExamples =
            session.db.generic.examples
                |> List.filter (\example -> example.sector == sector)
                |> List.map
                    (\example ->
                        ( example
                        , { score = getGenericScore session sector example
                          , per100g = getGenericScorePer100g session sector example
                          }
                        )
                    )
                |> List.sortBy (Tuple.first >> .name)

        max =
            { maxScore =
                scoredExamples
                    |> List.map (Tuple.second >> .score)
                    |> List.maximum
                    |> Maybe.withDefault 0
            , maxPer100g =
                scoredExamples
                    |> List.map (Tuple.second >> .per100g)
                    |> List.maximum
                    |> Maybe.withDefault 0
            }
    in
    [ scoredExamples
        |> List.filter (Tuple.first >> .query >> (/=) Query.empty)
        |> List.sortBy (Tuple.first >> .name)
        |> Table.viewList (Tuple.first >> .id >> Data.Uuid.toString >> OpenDetail)
            tableConfig
            tableState
            sector
            (GenericExamples.table max genericSector)
    , case maybeId of
        Just id ->
            detailsModal
                (case Example.findByUuid id session.db.generic.examples of
                    Err error ->
                        alert error

                    Ok example ->
                        ( example
                        , { score = getGenericScore session sector example
                          , per100g = getGenericScorePer100g session sector example
                          }
                        )
                            |> Table.viewDetails sector (GenericExamples.table max genericSector)
                )

        Nothing ->
            text ""
    ]


textileExamplesExplorer :
    Session
    -> Table.Config ( Example TextileQuery.Query, { score : Float, per100g : Float } ) Msg
    -> SortableTable.State
    -> Maybe Uuid
    -> List (Html Msg)
textileExamplesExplorer session tableConfig tableState maybeId =
    let
        scoredExamples =
            session.db.textile.examples
                |> List.map
                    (\example ->
                        ( example
                        , { score = getTextileScore session example
                          , per100g = getTextileScorePer100g session example
                          }
                        )
                    )
                |> List.sortBy (Tuple.first >> .name)

        max =
            { maxScore =
                scoredExamples
                    |> List.map (Tuple.second >> .score)
                    |> List.maximum
                    |> Maybe.withDefault 0
            , maxPer100g =
                scoredExamples
                    |> List.map (Tuple.second >> .per100g)
                    |> List.maximum
                    |> Maybe.withDefault 0
            }
    in
    [ scoredExamples
        |> List.sortBy (Tuple.first >> .name)
        |> Table.viewList (Tuple.first >> .id >> Data.Uuid.toString >> OpenDetail)
            tableConfig
            tableState
            Sector.Textile
            (TextileExamples.table session max)
    , case maybeId of
        Just id ->
            detailsModal
                (case Example.findByUuid id session.db.textile.examples of
                    Err error ->
                        alert error

                    Ok example ->
                        Table.viewDetails Sector.Textile
                            (TextileExamples.table session max)
                            ( example
                            , { score = getTextileScore session example
                              , per100g = getTextileScorePer100g session example
                              }
                            )
                )

        Nothing ->
            text ""
    ]


textileProductsExplorer :
    Session
    -> Table.Config Product Msg
    -> SortableTable.State
    -> Maybe Product.Id
    -> List (Html Msg)
textileProductsExplorer session tableConfig tableState maybeId =
    [ session.db.textile.products
        |> Table.viewList (.id >> Product.idToString >> OpenDetail)
            tableConfig
            tableState
            Sector.Textile
            (TextileProducts.table session)
    , case maybeId of
        Just id ->
            detailsModal
                (case Product.findById id session.db.textile.products of
                    Err error ->
                        alert error

                    Ok product ->
                        Table.viewDetails Sector.Textile (TextileProducts.table session) product
                )

        Nothing ->
            text ""
    ]


productCategoriesExplorer :
    Session
    -> Sector.GenericSector
    -> Table.Config ProductCategory Msg
    -> SortableTable.State
    -> Maybe ProductCategory.Id
    -> List (Html Msg)
productCategoriesExplorer session genericSector tableConfig tableState maybeId =
    let
        sector =
            Sector.Generic genericSector
    in
    [ session.db.products
        |> ProductCategory.findBySector genericSector
        |> Table.viewList (.id >> ProductCategory.idToString >> OpenDetail)
            tableConfig
            tableState
            sector
            (ProductCategories.table session genericSector)
    , case maybeId of
        Just id ->
            detailsModal
                (case ProductCategory.findById id session.db.products of
                    Err error ->
                        alert error

                    Ok product ->
                        Table.viewDetails sector (ProductCategories.table session genericSector) product
                )

        Nothing ->
            text ""
    ]


textileMaterialsExplorer :
    Db
    -> Table.Config Material Msg
    -> SortableTable.State
    -> Maybe Material.Id
    -> List (Html Msg)
textileMaterialsExplorer db tableConfig tableState maybeId =
    [ db.textile.materials
        |> Table.viewList (.id >> Material.idToString >> OpenDetail) tableConfig tableState Sector.Textile (TextileMaterials.table db)
    , case maybeId of
        Just id ->
            detailsModal
                (case Material.findById id db.textile.materials of
                    Err error ->
                        alert error

                    Ok material ->
                        textileMaterialDetails db material
                )

        Nothing ->
            text ""
    ]


textileMaterialDetails : Db -> Material -> Html msg
textileMaterialDetails db =
    Table.viewDetails Sector.Textile (TextileMaterials.table db)


getFoodScore : Db -> Example FoodQuery.Query -> Float
getFoodScore db =
    .query
        >> Recipe.compute db
        >> Result.map
            (Tuple.second
                >> .total
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.toFloat
            )
        >> Result.withDefault 0


getFoodScorePer100g : Db -> Example FoodQuery.Query -> Float
getFoodScorePer100g db =
    .query
        >> Recipe.compute db
        >> Result.map
            (Tuple.second
                >> .perKg
                >> ImpactSet.getImpact Definition.Ecs
                >> (\x -> Impact.toFloat x / 10)
            )
        >> Result.withDefault 0


getGenericScore : Session -> Sector -> Example Query.Query -> Float
getGenericScore { componentConfig, db } sector { query } =
    query
        |> GenericSimulator.compute { config = componentConfig, db = db, sector = sector }
        |> Result.map
            (LifeCycle.sumLifeCycleImpacts
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.toFloat
            )
        |> Result.withDefault 0


getGenericScorePer100g : Session -> Sector -> Example Query.Query -> Float
getGenericScorePer100g { componentConfig, db } sector { query } =
    query
        |> GenericSimulator.compute { config = componentConfig, db = db, sector = sector }
        |> Result.map
            (\lifeCycle ->
                lifeCycle
                    |> LifeCycle.sumLifeCycleImpacts
                    |> ImpactSet.per100grams lifeCycle.productMass
                    |> ImpactSet.getImpact Definition.Ecs
                    |> Impact.toFloat
            )
        |> Result.withDefault 0


getTextileScore : Session -> Example TextileQuery.Query -> Float
getTextileScore { componentConfig, db } { query } =
    query
        |> Simulator.compute db componentConfig
        |> Result.map (.impacts >> ImpactSet.getImpact Definition.Ecs >> Impact.toFloat)
        |> Result.withDefault 0


getTextileScorePer100g : Session -> Example TextileQuery.Query -> Float
getTextileScorePer100g { componentConfig, db } { query } =
    query
        |> Simulator.compute db componentConfig
        |> Result.map
            (.impacts
                >> ImpactSet.per100grams query.mass
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.toFloat
            )
        |> Result.withDefault 0


exploreView : Session -> Model -> List (Html Msg)
exploreView ({ db } as session) { facetValues, sector, dataset, tableState, search } =
    let
        tableConfig =
            { toId = always "" -- Placeholder
            , toMsg = SetTableState
            , onFacetToggle = ToggleFacetValue
            , search = search
            , selectedFacets = facetValues
            , columns = []
            , customizations =
                { defaultCustomizations
                    | tableAttrs = [ class "table table-striped table-hover mb-0 view-list cursor-pointer" ]
                }
            , downloadCsv = DownloadCsv
            }
    in
    case dataset of
        Dataset.Components sector_ maybeId ->
            componentsExplorer session sector_ tableConfig tableState maybeId

        Dataset.Countries maybeCode ->
            countriesExplorer db tableConfig tableState sector maybeCode

        Dataset.FoodExamples maybeId ->
            foodExamplesExplorer db tableConfig tableState maybeId

        Dataset.FoodIngredients maybeId ->
            foodIngredientsExplorer db tableConfig tableState maybeId

        Dataset.GenericExamples genericSector maybeId ->
            genericExamplesExplorer session tableConfig tableState genericSector maybeId

        Dataset.Impacts maybeTrigram ->
            impactsExplorer db.definitions tableConfig tableState sector maybeTrigram

        Dataset.Processes sector_ maybeId ->
            processesExplorer session sector_ tableConfig tableState maybeId

        Dataset.ProductCategory genericSector maybeId ->
            productCategoriesExplorer session genericSector tableConfig tableState maybeId

        Dataset.TextileExamples maybeId ->
            textileExamplesExplorer session tableConfig tableState maybeId

        Dataset.TextileMaterials maybeId ->
            textileMaterialsExplorer db tableConfig tableState maybeId

        Dataset.TextileProducts maybeId ->
            textileProductsExplorer session tableConfig tableState maybeId


searchInputView : Model -> Html Msg
searchInputView { search } =
    div [ class "d-flex justify-content-start align-items-center gap-2" ]
        [ label [ for "search-field", class "visually-hidden" ] [ text "Rechercher" ]
        , input
            [ type_ "search"
            , class "form-control mb-1"
            , id "search-field"
            , placeholder "Rechercher"
            , value search
            , onInput UpdateSearch
            ]
            []
        ]


view : Session -> Model -> ( String, List (Html Msg) )
view session model =
    ( Dataset.label model.dataset ++ " | Explorer "
    , [ Container.centered [ class "pb-3" ]
            [ div [ class "row d-flex align-item-end" ]
                [ div [ class "col-sm-8 mb-1" ] [ h1 [] [ text "Explorateur" ] ]
                , div [ class "col-sm-4 mt-2" ] [ sectorsMenuView session model ]
                ]
            , div [ class "row d-flex align-items-end mt-1 mx-0 g-0" ]
                [ div [ class "col-12 col-xl-3 col-xxl-4 border-bottom" ]
                    [ searchInputView model ]
                , div [ class "col-12 col-xl-9 col-xxl-8 pe-0 me-0" ]
                    [ datasetsMenuView model ]
                ]
            , div [ class "mt-3" ] <|
                exploreView session model
            ]
      ]
    )


subscriptions : Model -> Sub Msg
subscriptions { dataset } =
    if Dataset.isDetailed dataset then
        Browser.Events.onKeyDown (Key.escape CloseModal)

    else
        Sub.none
