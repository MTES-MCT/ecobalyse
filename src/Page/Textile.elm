module Page.Textile exposing
    ( Model
    , Msg
    , init
    , initFromExample
    , refreshResults
    , shouldTrackUsage
    , subscriptions
    , update
    , view
    )

import App exposing (PageUpdate)
import Array
import Autocomplete exposing (Autocomplete)
import Browser.Events
import Browser.Navigation as Navigation
import Data.AutocompleteSelector as AutocompleteSelector
import Data.Bookmark as Bookmark exposing (Bookmark)
import Data.Country.Code as CountryCode
import Data.Dataset as Dataset
import Data.Example as Example
import Data.Format as DataFormat
import Data.Generic.Item as Item exposing (Index)
import Data.Generic.LifeCycle as GenericLifeCycle
import Data.Generic.Query as GenericQuery
import Data.Gitbook as Gitbook
import Data.Impact.Definition as Definition exposing (Definition)
import Data.ImpactSet as ImpactSet
import Data.Key as Key
import Data.Plausible as Plausible
import Data.Sector as Sector
import Data.Session as Session exposing (Session)
import Data.Split exposing (Split)
import Data.Textile.Db as TextileDb
import Data.Textile.Dyeing as Dyeing
import Data.Textile.Economics as Economics
import Data.Textile.Fabric exposing (Fabric)
import Data.Textile.Inputs as Inputs
import Data.Textile.LifeCycle as LifeCycle
import Data.Textile.MakingComplexity exposing (MakingComplexity)
import Data.Textile.Material as Material exposing (Material)
import Data.Textile.Material.Origin as Origin
import Data.Textile.Material.Spinning exposing (Spinning)
import Data.Textile.Printing exposing (Printing)
import Data.Textile.Product as Product exposing (Product)
import Data.Textile.Query as Query exposing (MaterialQuery, Query)
import Data.Textile.Simulator as Simulator exposing (Simulator)
import Data.Textile.Stage.Label exposing (Label)
import Data.Unit as Unit
import Data.Uuid exposing (Uuid)
import Html exposing (..)
import Html.Attributes as Attr exposing (..)
import Html.Events exposing (..)
import List.Extra as LE
import Mass
import Page.Explore as Explore
import Ports
import Route
import Task
import Time exposing (Posix)
import Views.Alert as Alert
import Views.AutocompleteSelector as AutocompleteSelector
import Views.Bookmark as BookmarkView
import Views.Button as Button
import Views.CardTabs as CardTabs
import Views.Comparator as ComparatorView
import Views.Container as Container
import Views.DownArrow as DownArrow
import Views.Example as ExampleView
import Views.Format as RichFormat
import Views.Generic as GenericView
import Views.Generic.Context as Context
import Views.Icon as Icon
import Views.ImpactTabs as ImpactTabs
import Views.Markdown as Markdown
import Views.Modal as ModalView
import Views.RangeSlider as RangeSlider
import Views.Sidebar as SidebarView
import Views.Textile.Stage as StageView


type alias Model =
    { activeImpactsTab : ImpactTabs.Tab
    , activeTab : Tab
    , bookmarkBeingDragged : Maybe Bookmark
    , bookmarkBeingOvered : Maybe Bookmark
    , bookmarkBeingRenamed : Maybe Bookmark
    , bookmarkName : String
    , bookmarkTab : BookmarkView.ActiveTab
    , comparisonType : ComparatorView.ComparisonType
    , initialQuery : Query
    , impact : Definition
    , modal : Modal
    , simulator : Result String Simulator
    }


type Modal
    = AddMaterialModal (Maybe Inputs.MaterialInput) (Autocomplete Material)
    | AddTrimModal (Autocomplete Item.ProductionItem)
    | ComparatorModal
    | ConfirmSwitchToRegulatoryModal
    | ExplorerDetailsTab Material
    | NoModal
    | SelectExampleModal (Autocomplete Query)
    | SelectProductModal (Autocomplete Product)


type Tab
    = ExploratoryTab
    | RegulatoryTab


type Msg
    = ConfirmSwitchToRegulatory
    | CopyToClipBoard String
    | DeleteBookmark Bookmark
    | ExportBookmarks
    | ImportBookmarks
    | NoOp
    | OnAutocompleteExample (Autocomplete.Msg Query)
    | OnAutocompleteMaterial (Autocomplete.Msg Material)
    | OnAutocompleteProduct (Autocomplete.Msg Product)
    | OnAutocompleteSelect
    | OnAutocompleteTrim (Autocomplete.Msg Item.ProductionItem)
    | OnDragLeaveBookmark
    | OnDragOverBookmark Bookmark
    | OnDragStartBookmark Bookmark
    | OnDropBookmark Bookmark
    | OnStageClick String
    | OpenComparator
    | RemoveMaterial Material.Id
    | RemoveTrim Index
    | RenameBookmark
    | Reset
    | SaveBookmark
    | SaveBookmarkWithTime String Bookmark.Query Posix
    | SelectAllBookmarks
    | SelectNoBookmarks
    | SetModal Modal
    | SwitchBookmarksTab BookmarkView.ActiveTab
    | SwitchComparisonType ComparatorView.ComparisonType
    | SwitchImpact (Result String Definition.Trigram)
    | SwitchImpactsTab ImpactTabs.Tab
    | SwitchTab Tab
    | ToggleComparedSimulation Bookmark Bool
    | ToggleFading Bool
    | ToggleStage Label
    | UpdateAirTransportRatio (Maybe Split)
    | UpdateBookmarkName String
    | UpdateBusiness (Result String Economics.Business)
    | UpdateDyeingProcessType Dyeing.ProcessType
    | UpdateFabricProcess Fabric
    | UpdateMakingComplexity MakingComplexity
    | UpdateMakingDeadStock (Maybe Split)
    | UpdateMakingWaste (Maybe Split)
    | UpdateMassInput String
    | UpdateMaterial MaterialQuery MaterialQuery
    | UpdateMaterialSpinning Material Spinning
    | UpdateNumberOfReferences (Maybe Int)
    | UpdatePhysicalDurability (Maybe Unit.PhysicalDurability)
    | UpdatePrice (Maybe Economics.Price)
    | UpdatePrinting (Maybe Printing)
    | UpdateRenamedBookmarkName Bookmark String
    | UpdateStageCountry Label CountryCode.Code
    | UpdateSurfaceMass (Maybe Unit.SurfaceMass)
    | UpdateTrimQuantity Index Item.Quantity
    | UpdateUpcycled Bool
    | UpdateYarnSize (Maybe Unit.YarnSize)


init : Definition.Trigram -> Maybe Query -> Session -> PageUpdate Model Msg
init trigram maybeUrlQuery session =
    let
        initialQuery =
            -- If we received a serialized query from the URL, use it
            -- Otherwise, fallback to use session query
            maybeUrlQuery
                |> Maybe.withDefault session.queries.textile

        simulator =
            initialQuery
                |> Simulator.compute session.db session.componentConfig
    in
    { activeTab =
        if Query.isAdvancedQuery initialQuery then
            ExploratoryTab

        else
            RegulatoryTab
    , activeImpactsTab = ImpactTabs.StagesImpactsTab
    , bookmarkBeingDragged = Nothing
    , bookmarkBeingOvered = Nothing
    , bookmarkBeingRenamed = Nothing
    , bookmarkName = initialQuery |> suggestBookmarkName session
    , bookmarkTab = BookmarkView.SaveTab
    , comparisonType =
        if Session.isAuthenticated session then
            ComparatorView.Subscores

        else
            ComparatorView.Stages
    , initialQuery = initialQuery
    , impact = Definition.get trigram session.db.definitions
    , modal = NoModal
    , simulator = simulator
    }
        |> createPageUpdate (session |> Session.updateTextileQuery initialQuery)
        |> App.withCmds
            [ case maybeUrlQuery of
                -- If we do have an URL query, we either come from a bookmark, a saved simulation click or
                -- we're tweaking params for the current simulation: we shouldn't reposition the viewport.
                Just _ ->
                    Cmd.none

                -- If we don't have an URL query, we may be coming from another app page, so we should
                -- reposition the viewport at the top.
                Nothing ->
                    Ports.scrollTo { x = 0, y = 0 }
            ]


initFromExample : Session -> Uuid -> PageUpdate Model Msg
initFromExample session uuid =
    let
        example =
            session.db.textile.examples
                |> Example.findByUuid uuid

        exampleQuery =
            example
                |> Result.map .query
                |> Result.withDefault session.queries.textile

        simulator =
            exampleQuery
                |> Simulator.compute session.db session.componentConfig
    in
    { activeTab =
        if Query.isAdvancedQuery exampleQuery then
            ExploratoryTab

        else
            RegulatoryTab
    , activeImpactsTab = ImpactTabs.StagesImpactsTab
    , bookmarkBeingDragged = Nothing
    , bookmarkBeingOvered = Nothing
    , bookmarkBeingRenamed = Nothing
    , bookmarkName = exampleQuery |> suggestBookmarkName session
    , bookmarkTab = BookmarkView.SaveTab
    , comparisonType = ComparatorView.Subscores
    , initialQuery = exampleQuery
    , impact = Definition.get Definition.Ecs session.db.definitions
    , modal = NoModal
    , simulator = simulator
    }
        |> createPageUpdate (session |> Session.updateTextileQuery exampleQuery)
        |> App.withCmds [ Ports.scrollTo { x = 0, y = 0 } ]


{-| Recomputes results after detailed processes have been loaded and session updated
-}
refreshResults : Session -> Model -> Model
refreshResults session model =
    { model
        | simulator =
            session.queries.textile
                |> Simulator.compute session.db session.componentConfig
    }


suggestBookmarkName : Session -> Query -> String
suggestBookmarkName { db, store } query =
    let
        -- Existing user bookmark?
        userBookmark =
            store.bookmarks
                |> Bookmark.findByTextileQuery query

        -- Matching product example name?
        exampleName =
            db.textile.examples
                |> Example.findByQuery query
                |> Result.toMaybe
    in
    case ( userBookmark, exampleName ) of
        ( Just { name }, _ ) ->
            name

        ( _, Just { name } ) ->
            name

        _ ->
            query
                |> Inputs.fromQuery db
                |> Result.map (Inputs.toString db.textile.wellKnown)
                |> Result.withDefault ""


updateQuery : Query -> PageUpdate Model Msg -> PageUpdate Model Msg
updateQuery query ({ model, session } as pageUpdate) =
    { pageUpdate
        | model =
            { model
                | simulator = query |> Simulator.compute session.db session.componentConfig
                , bookmarkName = query |> suggestBookmarkName session
            }
        , session = session |> Session.updateTextileQuery query
    }


update : Session -> Msg -> Model -> PageUpdate Model Msg
update ({ db, queries, navKey } as session) msg model =
    let
        query =
            queries.textile
    in
    case msg of
        ConfirmSwitchToRegulatory ->
            { model | activeTab = RegulatoryTab }
                |> createPageUpdate session
                |> App.apply update (SetModal NoModal)
                |> updateQuery (Query.regulatory query)

        CopyToClipBoard shareableLink ->
            createPageUpdate session model
                |> App.withCmds [ Ports.copyToClipboard shareableLink ]

        DeleteBookmark bookmark ->
            createPageUpdate (session |> Session.deleteBookmark bookmark) model

        ExportBookmarks ->
            createPageUpdate session model
                |> App.withCmds [ Ports.exportBookmarks () ]

        ImportBookmarks ->
            createPageUpdate session model
                |> App.withCmds [ Ports.importBookmarks () ]

        NoOp ->
            createPageUpdate session model

        OnAutocompleteExample autocompleteMsg ->
            case model.modal of
                SelectExampleModal autocompleteState ->
                    let
                        ( newAutocompleteState, autoCompleteCmd ) =
                            Autocomplete.update autocompleteMsg autocompleteState
                    in
                    { model | modal = SelectExampleModal newAutocompleteState }
                        |> createPageUpdate session
                        |> App.withCmds [ Cmd.map OnAutocompleteExample autoCompleteCmd ]

                _ ->
                    createPageUpdate session model

        OnAutocompleteMaterial autocompleteMsg ->
            case model.modal of
                AddMaterialModal maybeOldMaterial autocompleteState ->
                    let
                        ( newAutocompleteState, autoCompleteCmd ) =
                            Autocomplete.update autocompleteMsg autocompleteState
                    in
                    { model | modal = AddMaterialModal maybeOldMaterial newAutocompleteState }
                        |> createPageUpdate session
                        |> App.withCmds [ Cmd.map OnAutocompleteMaterial autoCompleteCmd ]

                _ ->
                    createPageUpdate session model

        OnAutocompleteProduct autocompleteMsg ->
            case model.modal of
                SelectProductModal autocompleteState ->
                    let
                        ( newAutocompleteState, autoCompleteCmd ) =
                            Autocomplete.update autocompleteMsg autocompleteState
                    in
                    { model | modal = SelectProductModal newAutocompleteState }
                        |> createPageUpdate session
                        |> App.withCmds [ Cmd.map OnAutocompleteProduct autoCompleteCmd ]

                _ ->
                    createPageUpdate session model

        OnAutocompleteSelect ->
            case model.modal of
                AddMaterialModal maybeOldMaterial autocompleteState ->
                    createPageUpdate session model
                        |> updateMaterial query maybeOldMaterial autocompleteState

                AddTrimModal autocompleteState ->
                    createPageUpdate session model
                        |> selectTrim autocompleteState

                SelectExampleModal autocompleteState ->
                    createPageUpdate session model
                        |> selectExample autocompleteState

                SelectProductModal autocompleteState ->
                    createPageUpdate session model
                        |> selectProduct autocompleteState

                _ ->
                    createPageUpdate session model

        OnAutocompleteTrim autocompleteMsg ->
            case model.modal of
                AddTrimModal autocompleteState ->
                    let
                        ( newAutocompleteState, autoCompleteCmd ) =
                            Autocomplete.update autocompleteMsg autocompleteState
                    in
                    { model | modal = AddTrimModal newAutocompleteState }
                        |> createPageUpdate session
                        |> App.withCmds [ Cmd.map OnAutocompleteTrim autoCompleteCmd ]

                _ ->
                    createPageUpdate session model

        OnDragLeaveBookmark ->
            { model | bookmarkBeingOvered = Nothing }
                |> createPageUpdate session

        OnDragOverBookmark bookmarkBeingOvered ->
            { model | bookmarkBeingOvered = Just bookmarkBeingOvered }
                |> createPageUpdate session

        OnDragStartBookmark bookmark ->
            { model | bookmarkBeingDragged = Just bookmark }
                |> createPageUpdate session

        OnDropBookmark target ->
            case model.bookmarkBeingDragged of
                Just dragged ->
                    { model | bookmarkBeingDragged = Nothing, bookmarkBeingOvered = Nothing }
                        |> createPageUpdate
                            (session
                                |> Session.moveBookmark dragged target
                            )

                Nothing ->
                    createPageUpdate session model

        OnStageClick stageId ->
            createPageUpdate session model
                |> App.withCmds [ Ports.scrollIntoView <| "#" ++ stageId ]

        OpenComparator ->
            { model | modal = ComparatorModal }
                |> createPageUpdate (session |> Session.checkComparedSimulations)
                |> App.withCmds
                    [ Plausible.send session <| Plausible.ComparatorOpened Sector.Textile
                    , Ports.loadCharts ()
                    ]

        RemoveMaterial materialId ->
            createPageUpdate session model
                |> updateQuery (Query.removeMaterial materialId query)

        RemoveTrim itemIndex ->
            createPageUpdate session model
                |> updateQuery (query |> Query.updateTrims db.textile.products (LE.removeAt itemIndex))

        RenameBookmark ->
            case model.bookmarkBeingRenamed of
                Just bookmark ->
                    { model | bookmarkBeingRenamed = Nothing }
                        |> createPageUpdate
                            (session
                                |> Session.replaceBookmark bookmark
                            )

                Nothing ->
                    createPageUpdate session model

        Reset ->
            createPageUpdate session model
                |> updateQuery model.initialQuery

        SaveBookmark ->
            createPageUpdate session model
                |> App.withCmds
                    [ Time.now
                        |> Task.perform
                            (SaveBookmarkWithTime model.bookmarkName
                                (Bookmark.Textile query)
                            )
                    , Plausible.send session <| Plausible.BookmarkSaved Sector.Textile
                    ]

        SaveBookmarkWithTime name foodQuery now ->
            createPageUpdate
                (session
                    |> Session.saveBookmark
                        { name = String.trim name
                        , query = foodQuery
                        , created = now
                        , genericSector = Nothing
                        }
                )
                model

        SelectAllBookmarks ->
            createPageUpdate (Session.selectAllBookmarks session) model

        SelectNoBookmarks ->
            createPageUpdate (Session.selectNoBookmarks session) model

        SetModal modal ->
            createPageUpdate session { model | modal = modal }
                |> App.withCmdIf (isAutocompleteModal modal) (AutocompleteSelector.focusInput NoOp)

        SwitchBookmarksTab bookmarkTab ->
            { model | bookmarkTab = bookmarkTab }
                |> createPageUpdate session
                |> App.withCmds
                    [ Plausible.TabSelected Sector.Textile "Partager"
                        |> Plausible.sendIf session (bookmarkTab == BookmarkView.ShareTab)
                    ]

        SwitchComparisonType displayChoice ->
            { model | comparisonType = displayChoice }
                |> createPageUpdate session
                |> App.withCmds
                    [ ComparatorView.comparisonTypeToString displayChoice
                        |> Plausible.ComparisonTypeSelected Sector.Textile
                        |> Plausible.send session
                    ]

        SwitchImpact (Err error) ->
            createPageUpdate session model
                |> App.notifyError "Erreur de sélection d'impact: " error

        SwitchImpact (Ok trigram) ->
            createPageUpdate session model
                |> App.withCmds
                    [ Just query
                        |> Route.TextileSimulator trigram
                        |> Route.toString
                        |> Navigation.pushUrl navKey
                    , Plausible.send session <| Plausible.ImpactSelected Sector.Textile trigram
                    ]

        SwitchImpactsTab impactsTab ->
            { model | activeImpactsTab = impactsTab }
                |> createPageUpdate session
                |> App.withCmds
                    [ ImpactTabs.tabToString impactsTab
                        |> Plausible.TabSelected Sector.Textile
                        |> Plausible.send session
                    ]

        SwitchTab ExploratoryTab ->
            { model | activeTab = ExploratoryTab }
                |> createPageUpdate session
                |> App.withCmds [ Plausible.send session <| Plausible.TabSelected Sector.Textile "Exploratory" ]

        SwitchTab RegulatoryTab ->
            createPageUpdate session
                (if Query.isAdvancedQuery query then
                    { model | modal = ConfirmSwitchToRegulatoryModal }

                 else
                    { model | activeTab = RegulatoryTab }
                )
                |> App.withCmds [ Plausible.send session <| Plausible.TabSelected Sector.Textile "Regulatory" ]

        ToggleComparedSimulation bookmark checked ->
            model
                |> createPageUpdate (session |> Session.toggleComparedSimulation bookmark checked)

        ToggleFading fading ->
            createPageUpdate session model
                |> updateQuery { query | fading = Just fading }

        ToggleStage label ->
            createPageUpdate session model
                |> updateQuery (Query.toggleStage label query)

        UpdateAirTransportRatio airTransportRatio ->
            createPageUpdate session model
                |> updateQuery { query | airTransportRatio = airTransportRatio }

        UpdateBookmarkName newName ->
            { model | bookmarkName = newName }
                |> createPageUpdate session

        UpdateBusiness (Err error) ->
            createPageUpdate session model
                |> App.notifyError "Erreur de type d'entreprise" error

        UpdateBusiness (Ok business) ->
            createPageUpdate session model
                |> updateQuery { query | business = Just business }

        UpdateDyeingProcessType dyeingProcessType ->
            createPageUpdate session model
                |> updateQuery { query | dyeingProcessType = Just dyeingProcessType }

        UpdateFabricProcess fabricProcess ->
            createPageUpdate session model
                |> updateQuery { query | fabricProcess = Just fabricProcess }

        UpdateMakingComplexity makingComplexity ->
            createPageUpdate session model
                |> updateQuery { query | makingComplexity = Just makingComplexity }

        UpdateMakingDeadStock makingDeadStock ->
            createPageUpdate session model
                |> updateQuery { query | makingDeadStock = makingDeadStock }

        UpdateMakingWaste makingWaste ->
            createPageUpdate session model
                |> updateQuery { query | makingWaste = makingWaste }

        UpdateMassInput massInput ->
            createPageUpdate session model
                |> (case massInput |> String.toFloat |> Maybe.map Mass.grams of
                        Just mass ->
                            updateQuery { query | mass = mass }

                        Nothing ->
                            identity
                   )

        UpdateMaterial oldMaterial newMaterial ->
            createPageUpdate session model
                |> updateQuery (Query.updateMaterial oldMaterial.id newMaterial query)

        UpdateMaterialSpinning material spinning ->
            createPageUpdate session model
                |> updateQuery (Query.updateMaterialSpinning material spinning query)

        UpdateNumberOfReferences numberOfReferences ->
            createPageUpdate session model
                |> updateQuery { query | numberOfReferences = numberOfReferences }

        UpdatePhysicalDurability physicalDurability ->
            createPageUpdate session model
                |> updateQuery { query | physicalDurability = physicalDurability }

        UpdatePrice price ->
            createPageUpdate session model
                |> updateQuery { query | price = price }

        UpdatePrinting printing ->
            createPageUpdate session model
                |> updateQuery { query | printing = printing }

        UpdateRenamedBookmarkName bookmark name ->
            { model | bookmarkBeingRenamed = Just { bookmark | name = name } }
                |> createPageUpdate session

        UpdateStageCountry label code ->
            createPageUpdate session model
                |> updateQuery (Query.updateStageCountry label code query)

        UpdateSurfaceMass surfaceMass ->
            createPageUpdate session model
                |> updateQuery { query | surfaceMass = surfaceMass }

        UpdateTrimQuantity trimIndex quantity ->
            createPageUpdate session model
                |> updateQuery
                    (query
                        |> Query.updateTrims db.textile.products
                            (Item.updateItem trimIndex (\item -> { item | quantity = quantity }))
                    )

        UpdateUpcycled upcycled ->
            createPageUpdate session model
                |> updateQuery { query | upcycled = upcycled }

        UpdateYarnSize yarnSize ->
            createPageUpdate session model
                |> updateQuery { query | yarnSize = yarnSize }


{-| Create a page update preventing the body to be scrollable when one or more modals are opened.
-}
createPageUpdate : Session -> Model -> PageUpdate Model Msg
createPageUpdate session model =
    App.createUpdate session model
        |> App.withCmds
            [ case model.modal of
                NoModal ->
                    Ports.removeBodyClass "prevent-scrolling"

                _ ->
                    Ports.addBodyClass "prevent-scrolling"
            ]


isAutocompleteModal : Modal -> Bool
isAutocompleteModal modal =
    case modal of
        AddMaterialModal _ _ ->
            True

        AddTrimModal _ ->
            True

        ComparatorModal ->
            False

        ConfirmSwitchToRegulatoryModal ->
            False

        ExplorerDetailsTab _ ->
            False

        NoModal ->
            False

        SelectExampleModal _ ->
            True

        SelectProductModal _ ->
            True


updateExistingMaterial : Query -> PageUpdate Model Msg -> Inputs.MaterialInput -> Material -> PageUpdate Model Msg
updateExistingMaterial query pageUpdate oldMaterial newMaterial =
    let
        materialQuery : MaterialQuery
        materialQuery =
            { id = newMaterial.id
            , share = oldMaterial.share
            , spinning = Nothing
            , country = Nothing
            }
    in
    pageUpdate
        |> App.apply update (SetModal NoModal)
        |> updateQuery (Query.updateMaterial oldMaterial.material.id materialQuery query)


updateMaterial : Query -> Maybe Inputs.MaterialInput -> Autocomplete Material -> PageUpdate Model Msg -> PageUpdate Model Msg
updateMaterial query maybeOldMaterial autocompleteState pageUpdate =
    let
        maybeSelectedValue =
            Autocomplete.selectedValue autocompleteState
    in
    case
        Maybe.map2
            (updateExistingMaterial query pageUpdate)
            maybeOldMaterial
            maybeSelectedValue
    of
        Just newPageUpdate ->
            newPageUpdate

        Nothing ->
            -- Add a new Material
            pageUpdate
                |> App.apply update (SetModal NoModal)
                |> selectMaterial autocompleteState


selectExample : Autocomplete Query -> PageUpdate Model Msg -> PageUpdate Model Msg
selectExample autocompleteState { model, session } =
    let
        example =
            Autocomplete.selectedValue autocompleteState
                |> Maybe.withDefault Query.default
    in
    { model | initialQuery = example }
        |> createPageUpdate (Session.updateTextileQuery example session)
        |> App.apply update (SetModal NoModal)
        |> updateQuery example
        |> App.withCmds [ Plausible.send session <| Plausible.ExampleSelected Sector.Textile ]


selectTrim : Autocomplete Item.ProductionItem -> PageUpdate Model Msg -> PageUpdate Model Msg
selectTrim autocompleteState ({ session } as pageUpdate) =
    case Autocomplete.selectedValue autocompleteState of
        Just (Item.ComponentItem trim) ->
            pageUpdate
                |> App.apply update (SetModal NoModal)
                |> updateQuery
                    (session.queries.textile
                        |> Query.updateTrims session.db.textile.products (Item.addItem trim.id)
                    )

        -- Note: raw materials are not offered in the Textile trims context, so
        -- only components are selectable here.
        Just (Item.MaterialItem _) ->
            pageUpdate |> App.notifyError "Erreur" "Un matériau brut ne peut pas être ajouté comme accessoire"

        Nothing ->
            pageUpdate |> App.notifyError "Erreur" "Aucun accessoire sélectionné"


selectProduct : Autocomplete Product -> PageUpdate Model Msg -> PageUpdate Model Msg
selectProduct autocompleteState ({ session } as pageUpdate) =
    case Autocomplete.selectedValue autocompleteState of
        Just product ->
            pageUpdate
                |> App.apply update (SetModal NoModal)
                |> updateQuery
                    (session.queries.textile
                        |> Query.updateProduct product
                    )

        Nothing ->
            pageUpdate |> App.notifyError "Erreur" "Aucun produit sélectionné"


selectMaterial : Autocomplete Material -> PageUpdate Model Msg -> PageUpdate Model Msg
selectMaterial autocompleteState ({ session } as pageUpdate) =
    case Autocomplete.selectedValue autocompleteState of
        Just material ->
            pageUpdate
                |> App.apply update (SetModal NoModal)
                |> updateQuery
                    (session.queries.textile
                        |> Query.addMaterial material
                    )

        Nothing ->
            pageUpdate |> App.notifyError "Erreur" "Aucun matériau sélectionné"


productCategoryField : TextileDb.Db -> Query -> Html Msg
productCategoryField { products } query =
    let
        autocompleteState =
            products
                |> List.sortBy .name
                |> AutocompleteSelector.init .name
    in
    div [ class "d-flex flex-column" ]
        [ div [ class "d-flex justify-content-between align-items-center" ]
            [ label [ for "selector-product", class "form-label text-truncate" ]
                [ text "Catégorie de produit" ]
            , Button.smallPillLink
                [ class "text-primary"
                , Route.href <| Route.Explore Sector.Textile (Dataset.TextileProducts Nothing)
                , title "Explorer les catégories de produit"
                , target "_blank"
                ]
                [ Icon.question ]
            ]
        , button
            [ id "selector-product"
            , class "form-select ElementSelector text-start w-auto"
            , onClick (SetModal (SelectProductModal autocompleteState))
            ]
            [ products
                |> Product.findById query.product
                |> Result.map .name
                |> Result.withDefault ""
                |> text
            ]
        ]


numberOfReferencesField : Int -> Html Msg
numberOfReferencesField numberOfReferences =
    input
        [ type_ "number"
        , id "number-of-references"
        , class "form-control"

        -- WARNING: be careful when reordering attributes: for obscure reasons,
        -- the `value` one MUST be set AFTER the `step` one.
        , Attr.min <| String.fromInt <| Economics.minNumberOfReferences
        , Attr.max <| String.fromInt <| Economics.maxNumberOfReferences
        , step "1"
        , value (String.fromInt numberOfReferences)
        , onInput (String.toInt >> UpdateNumberOfReferences)
        ]
        []


productPriceField : Economics.Price -> Html Msg
productPriceField productPrice =
    div [ class "input-group" ]
        [ input
            [ type_ "number"
            , id "product-price"
            , class "form-control"
            , Attr.min <| String.fromFloat <| Economics.priceToFloat <| Economics.minPrice
            , Attr.max <| String.fromFloat <| Economics.priceToFloat <| Economics.maxPrice
            , productPrice |> Economics.priceToFloat |> String.fromFloat |> value
            , onInput (String.toFloat >> Maybe.map Economics.priceFromFloat >> UpdatePrice)
            ]
            []
        , span [ class "input-group-text" ] [ text "€" ]
        ]


physicalDurabilityField : Unit.PhysicalDurability -> Html Msg
physicalDurabilityField durability =
    div [ class "input-group" ]
        [ RangeSlider.physicalDurability
            { id = "physicalDurability"
            , update = UpdatePhysicalDurability
            , value = durability
            , toString = Unit.physicalDurabilityToFloat >> String.fromFloat
            , disabled = False
            }
        ]


businessField : Economics.Business -> Html Msg
businessField business =
    [ Economics.SmallBusiness
    , Economics.LargeBusinessWithoutServices
    , Economics.LargeBusinessWithServices
    ]
        |> List.map
            (\b ->
                option [ value (Economics.businessToString b), selected (business == b) ]
                    [ text (Economics.businessToLabel b) ]
            )
        |> select
            [ id "business"
            , class "form-select"
            , onInput (Economics.businessFromString >> UpdateBusiness)
            ]


massField : String -> Html Msg
massField massInput =
    div [ class "d-flex flex-column" ]
        [ label [ for "mass", class "form-label text-truncate" ]
            [ text "Masse du produit fini" ]
        , div
            [ class "input-group", title "Masse du produit fini, en grammes" ]
            [ input
                [ type_ "number"
                , class "form-control text-end"
                , id "mass"
                , Attr.min "1"
                , step "1"
                , value <| massInput
                , onInput UpdateMassInput
                ]
                []
            , span [ class "input-group-text" ] [ text "g" ]
            ]
        ]


lifeCycleStagesView : Session -> Model -> Simulator -> Html Msg
lifeCycleStagesView session { activeTab, impact } simulator =
    simulator.lifeCycle
        |> Array.indexedMap
            (\index current ->
                StageView.view
                    { db = session.db
                    , componentConfig = session.componentConfig
                    , current = current
                    , daysOfWear = simulator.daysOfWear
                    , useNbCycles = simulator.useNbCycles
                    , index = index
                    , inputs = simulator.inputs
                    , next = LifeCycle.getNextEnabledStage current.label simulator.lifeCycle
                    , selectedImpact = impact
                    , showAdvancedFields = activeTab == ExploratoryTab

                    -- Events
                    , addMaterialModal = AddMaterialModal
                    , deleteMaterial = .id >> RemoveMaterial
                    , openExplorerDetails = ExplorerDetailsTab >> SetModal
                    , setModal = SetModal
                    , toggleFading = ToggleFading
                    , toggleStage = ToggleStage
                    , updateCountry = UpdateStageCountry
                    , updateAirTransportRatio = UpdateAirTransportRatio
                    , updateDyeingProcessType = UpdateDyeingProcessType
                    , updateMaterial = UpdateMaterial
                    , updateMaterialSpinning = UpdateMaterialSpinning
                    , updateFabricProcess = UpdateFabricProcess
                    , updatePrinting = UpdatePrinting
                    , updateMakingComplexity = UpdateMakingComplexity
                    , updateMakingWaste = UpdateMakingWaste
                    , updateMakingDeadStock = UpdateMakingDeadStock
                    , updateSurfaceMass = UpdateSurfaceMass
                    , updateYarnSize = UpdateYarnSize
                    }
            )
        |> Array.toList
        |> List.concatMap
            (\{ stage, transport } ->
                [ stage
                , DownArrow.view [] [ transport ]
                ]
            )
        -- Drop the very last item, which is the last arrow showing the mass out of the end of life stage
        -- which doesn't really make sense
        |> List.reverse
        |> List.drop 1
        |> List.reverse
        |> div [ class "pt-1", attribute "data-testid" "life-cycle-stages" ]


simulatorFormView : Session -> Model -> Simulator -> List (Html Msg)
simulatorFormView session model ({ inputs } as simulator) =
    [ div [ class "row align-items-start flex-md-columns g-2" ]
        [ div [ class "col-md-6" ]
            [ inputs
                |> Inputs.toQuery
                |> productCategoryField session.db.textile
            ]
        , div [ class "col-md-3" ]
            [ inputs.mass
                |> Mass.inGrams
                |> round
                |> String.fromInt
                |> massField
            ]
        , div [ class "col-md-3 d-flex align-items-end flex-row" ]
            [ div [ class "d-flex flex-column" ]
                [ label [ class "form-label d-none d-md-block", attribute "aria-hidden" "true" ] [ text "\u{00A0}" ]
                , div [ class "UpcycledCheck form-check text-truncate ms-1" ]
                    [ input
                        [ type_ "checkbox"
                        , class "form-check-input"
                        , id "upcycled"
                        , checked <| inputs.upcycled
                        , onCheck UpdateUpcycled
                        ]
                        []
                    , label
                        [ for "upcycled"
                        , class "form-check-label text-truncate"
                        , title "Le vêtement est-il upcyclé\u{00A0}?"
                        ]
                        [ text "Remanufacturé" ]
                    ]
                ]
            ]
        ]
    , GenericView.editorView
        { componentConfig = session.componentConfig
        , context = Context.TextileTrims
        , db = session.db
        , debug = False
        , detailed = []
        , docsUrl = Just <| Gitbook.publicUrlFromPath Gitbook.TextileTrims
        , explorerRoute = Just (Route.Explore Sector.Textile (Dataset.Components Sector.Textile Nothing))
        , floatInputState = Nothing
        , impact = model.impact
        , labels = GenericView.sectorLabels Context.TextileTrims Sector.Textile
        , lifeCycle =
            GenericQuery.empty
                |> GenericQuery.setItems inputs.trims
                |> GenericLifeCycle.compute
                    { config = session.componentConfig
                    , db = session.db
                    , sector = Sector.Textile
                    }
        , noOp = NoOp
        , openItemEditModal = \_ -> NoOp
        , openSelectAssemblyOperationModal = \_ -> NoOp
        , openSelectConsumptionModal = \_ -> NoOp
        , openSelectPackagingModal = \_ -> NoOp
        , openSelectProcessModal = \_ _ _ _ -> SetModal NoModal
        , openSelectProductionItem = AddTrimModal >> SetModal
        , productWeight = Nothing
        , query = GenericQuery.empty |> GenericQuery.setItems inputs.trims
        , removeAssemblyOperation = \_ -> NoOp
        , removeConsumption = \_ -> NoOp
        , removePackaging = \_ -> NoOp
        , removeElement = \_ -> NoOp
        , removeElementTransform = \_ _ -> NoOp
        , removeItem = RemoveTrim
        , sector = Sector.Textile
        , setDetailed = \_ -> NoOp
        , toggleTransportByAir = \_ -> NoOp
        , unitMassLocked = False
        , toggleTransportCooling = \_ -> NoOp
        , updateAssemblyCountry = \_ -> NoOp
        , updateConsumptionAmount = \_ _ -> NoOp
        , updateDistribution = \_ -> NoOp
        , updateElementAmount = \_ _ -> NoOp
        , updateElementMaterialCountry = \_ _ -> NoOp
        , updateElementTransformCountry = \_ _ _ -> NoOp
        , updateItemName = \_ _ -> NoOp
        , updateItemQuantity = UpdateTrimQuantity
        , updateItemUnitMass = \_ _ -> NoOp
        , updatePackagingAmount = \_ _ -> NoOp
        , updateRecyclable = \_ -> NoOp
        }
    , div [ class "card shadow-sm pb-2" ]
        [ div [ class "card-header d-flex justify-content-between align-items-center" ]
            [ h2 [ class "h5 mb-1 text-truncate" ] [ text "Durabilité" ]
            , div [ class "d-flex align-items-center gap-2" ]
                [ span [ class "d-none d-sm-flex text-truncate" ] [ text "Coefficient de durabilité\u{00A0}:" ]
                , simulator.durability
                    |> Unit.floatDurabilityFromHolistic
                    |> DataFormat.float 2
                    |> text
                , Button.docsPillLink
                    [ class "bg-secondary"
                    , style "height" "24px"
                    , href (Gitbook.publicUrlFromPath Gitbook.TextileDurability)
                    , title "Documentation"
                    , target "_blank"
                    ]
                    [ Icon.question ]
                ]
            ]
        , div [ class "card-body pt-3 py-2 row g-3 align-items-start flex-md-columns" ]
            [ div [ class "col-md-2" ]
                [ label
                    [ for "product-price"
                    , class "col-form-label text-truncate"
                    ]
                    [ text "Prix neuf" ]
                ]
            , div [ class "col-md-3" ]
                [ inputs.price
                    |> Maybe.withDefault inputs.product.economics.price
                    |> productPriceField
                ]
            , div [ class "col-md-4" ]
                [ label
                    [ for "number-of-references"
                    , class "col-form-label text-truncate"
                    ]
                    [ text "Nombre de références" ]
                ]
            , div [ class "col-md-3" ]
                [ inputs.numberOfReferences
                    |> Maybe.withDefault inputs.product.economics.numberOfReferences
                    |> numberOfReferencesField
                ]
            ]
        , div [ class "card-body py-2 row g-3 align-items-start flex-md-columns" ]
            [ div [ class "col-md-2" ]
                [ label
                    [ for "business"
                    , class "col-form-label text-truncate"
                    ]
                    [ text "Entreprise" ]
                ]
            , div [ class "col-md-10" ]
                [ inputs.business
                    |> Maybe.withDefault inputs.product.economics.business
                    |> businessField
                ]
            ]
        , if model.activeTab == ExploratoryTab then
            div []
                [ div [ class "card-body py-2 row g-3 align-items-start flex-md-columns" ]
                    [ div [ class "col-md-4" ] [ text "Durabilité non physique" ]
                    , div [ class "col-md-8" ]
                        [ simulator.durability.nonPhysical
                            |> Unit.nonPhysicalDurabilityToFloat
                            |> String.fromFloat
                            |> text
                        ]
                    ]
                , div [ class "card-body py-2 row g-3 align-items-start flex-md-columns" ]
                    [ div [ class "col-md-4" ] [ text "Durabilité physique" ]
                    , div [ class "col-md-8" ] [ physicalDurabilityField simulator.durability.physical ]
                    ]
                ]

          else
            text ""
        ]
    , div []
        [ lifeCycleStagesView session model simulator
        , div [ class "d-flex align-items-center justify-content-between mt-3" ]
            [ a [ Route.href Route.Home ]
                [ text "« Retour à l'accueil" ]
            , button
                [ class "btn btn-secondary"
                , onClick Reset
                , disabled (session.queries.textile == model.initialQuery)
                ]
                [ text "Réinitialiser le produit" ]
            ]
        ]
    ]


simulatorView : Session -> Model -> Simulator -> Html Msg
simulatorView session model ({ inputs, impacts } as simulator) =
    let
        tabLabel help name =
            span [ class "d-flex justify-content-between align-items-center gap-1" ]
                [ span [ class "d-flex flex-fill justify-content-center" ] [ text name ]
                , span [ class "text-muted fs-8 cursor-help opacity-50", title help ] [ Icon.question ]
                ]
    in
    div [ class "row" ]
        [ div [ class "col-lg-8 bg-white min-w-0" ]
            [ h1 [ class "mb-3" ] [ text <| Sector.toLabel Sector.Textile ]
            , div [ class "sticky-md-top bg-white pb-3" ]
                [ ExampleView.view
                    { currentQuery = session.queries.textile
                    , emptyQuery = Query.default
                    , examples = session.db.textile.examples
                    , helpUrl = Just Gitbook.TextileExamples
                    , onOpen = SelectExampleModal >> SetModal
                    , routes =
                        { explore = Route.Explore Sector.Textile (Dataset.TextileExamples Nothing)
                        , load = Route.TextileSimulatorExample
                        , sectorHome = Route.TextileSimulatorHome
                        }
                    }
                ]
            , div [ class "d-flex flex-column bg-white" ]
                [ CardTabs.view
                    { attrs = [ class "sticky-md-top", style "top" "50px" ]
                    , tabs =
                        [ { label =
                                "Mode règlementaire"
                                    |> tabLabel "N’affiche que les champs proposés dans le projet de cadre réglementaire"
                          , active = model.activeTab == RegulatoryTab
                          , onTabClick = SwitchTab RegulatoryTab
                          }
                        , { label =
                                "Mode exploratoire"
                                    |> tabLabel "Affiche des champs supplémentaires, hors cadre réglementaire"
                          , active = model.activeTab == ExploratoryTab
                          , onTabClick = SwitchTab ExploratoryTab
                          }
                        ]
                    , content =
                        [ simulator
                            |> simulatorFormView session model
                            |> div [ class "card-body p-2 d-flex flex-column gap-3" ]
                        ]
                    }
                ]
            ]
        , div [ class "col-lg-4 bg-white" ]
            [ SidebarView.view
                { noOp = NoOp
                , session = session
                , sector = Sector.Textile

                -- Impact selector
                , selectedImpact = model.impact
                , switchImpact = SwitchImpact

                -- Score
                , customScoreInfo =
                    Just
                        (div [ class "fs-8" ]
                            [ text "Pour 100g\u{00A0}:\u{00A0}"
                            , impacts
                                |> ImpactSet.per100grams inputs.mass
                                |> RichFormat.impact model.impact
                            ]
                        )
                , productMass = inputs.mass
                , totalImpacts = impacts
                , totalImpactsWithoutDurability = Just <| Simulator.getTotalImpactsWithoutDurability simulator

                -- Impacts tabs
                , impactTabsConfig =
                    SwitchImpactsTab
                        |> ImpactTabs.createConfig session model.impact model.activeImpactsTab OnStageClick
                        |> ImpactTabs.forTextile session.db.definitions simulator
                        |> Just

                -- Bookmarks
                , activeBookmarkTab = model.bookmarkTab
                , bookmarkBeingRenamed = model.bookmarkBeingRenamed
                , bookmarkName = model.bookmarkName
                , copyToClipBoard = CopyToClipBoard
                , compareBookmarks = OpenComparator
                , deleteBookmark = DeleteBookmark
                , exportBookmarks = ExportBookmarks
                , importBookmarks = ImportBookmarks
                , renameBookmark = RenameBookmark
                , saveBookmark = SaveBookmark
                , updateBookmarkName = UpdateBookmarkName
                , updateRenamedBookmarkName = UpdateRenamedBookmarkName
                , switchBookmarkTab = SwitchBookmarksTab

                -- Contribution
                , contribName = ""
                , contribDescription = ""
                , contribRequestPending = False
                , createExampleContrib = NoOp
                , updateContribName = always NoOp
                , updateContribDescription = always NoOp
                }
            ]
        ]


{-| Simulator actions that count as usage.
-}
shouldTrackUsage : Msg -> Bool
shouldTrackUsage msg =
    case msg of
        ConfirmSwitchToRegulatory ->
            False

        CopyToClipBoard _ ->
            False

        DeleteBookmark _ ->
            False

        ExportBookmarks ->
            False

        ImportBookmarks ->
            False

        NoOp ->
            False

        OnAutocompleteExample _ ->
            False

        OnAutocompleteMaterial _ ->
            False

        OnAutocompleteProduct _ ->
            False

        OnAutocompleteSelect ->
            True

        OnAutocompleteTrim _ ->
            False

        OnDragLeaveBookmark ->
            False

        OnDragOverBookmark _ ->
            False

        OnDragStartBookmark _ ->
            False

        OnDropBookmark _ ->
            False

        OnStageClick _ ->
            False

        OpenComparator ->
            False

        RemoveMaterial _ ->
            True

        RemoveTrim _ ->
            True

        RenameBookmark ->
            False

        Reset ->
            False

        SaveBookmark ->
            False

        SaveBookmarkWithTime _ _ _ ->
            False

        SelectAllBookmarks ->
            False

        SelectNoBookmarks ->
            False

        SetModal _ ->
            False

        SwitchBookmarksTab _ ->
            False

        SwitchComparisonType _ ->
            True

        SwitchImpact _ ->
            True

        SwitchImpactsTab _ ->
            True

        SwitchTab _ ->
            False

        ToggleComparedSimulation _ _ ->
            True

        ToggleFading _ ->
            True

        ToggleStage _ ->
            True

        UpdateAirTransportRatio _ ->
            False

        UpdateBookmarkName _ ->
            False

        UpdateBusiness _ ->
            True

        UpdateDyeingProcessType _ ->
            True

        UpdateFabricProcess _ ->
            True

        UpdateMakingComplexity _ ->
            True

        UpdateMakingDeadStock _ ->
            True

        UpdateMakingWaste _ ->
            True

        UpdateMassInput _ ->
            False

        UpdateMaterial _ _ ->
            True

        UpdateMaterialSpinning _ _ ->
            True

        UpdateNumberOfReferences _ ->
            True

        UpdatePhysicalDurability _ ->
            True

        UpdatePrice _ ->
            True

        UpdatePrinting _ ->
            True

        UpdateRenamedBookmarkName _ _ ->
            False

        UpdateStageCountry _ _ ->
            True

        UpdateSurfaceMass _ ->
            True

        UpdateTrimQuantity _ _ ->
            True

        UpdateUpcycled _ ->
            True

        UpdateYarnSize _ ->
            True


view : Session -> Model -> ( String, List (Html Msg) )
view session model =
    ( Sector.toLabel Sector.Textile
    , [ Container.centered [ class "Simulator pb-3" ]
            (case model.simulator of
                Err error ->
                    [ Alert.simple
                        { attributes = []
                        , level = Alert.Danger
                        , close = Nothing
                        , title = Just "Erreur"
                        , content = [ text error ]
                        }
                    ]

                Ok simulator ->
                    [ simulatorView session model simulator
                    , case model.modal of
                        AddMaterialModal _ autocompleteState ->
                            AutocompleteSelector.view
                                { autocompleteState = autocompleteState
                                , closeModal = SetModal NoModal
                                , footer = []
                                , onAutocomplete = OnAutocompleteMaterial
                                , onAutocompleteSelect = OnAutocompleteSelect
                                , placeholderText = "tapez ici le nom de la matière première pour la rechercher"
                                , title = "Sélectionnez une matière première"
                                , toLabel = .name
                                , toCategory = .origin >> Origin.toLabel
                                }

                        AddTrimModal autocompleteState ->
                            AutocompleteSelector.view
                                { autocompleteState = autocompleteState
                                , closeModal = SetModal NoModal
                                , footer = []
                                , onAutocomplete = OnAutocompleteTrim
                                , onAutocompleteSelect = OnAutocompleteSelect
                                , placeholderText = "tapez ici un nom d'accesoire pour le rechercher"
                                , title = "Sélectionnez un accessoire"
                                , toLabel = Item.productionItemToLabel
                                , toCategory = always ""
                                }

                        ComparatorModal ->
                            ModalView.view
                                { size = ModalView.ExtraLarge
                                , close = SetModal NoModal
                                , title = "Comparateur de simulations sauvegardées"
                                , subTitle = Just "Coût environnemental, par produit"
                                , formAction = Nothing
                                , content =
                                    [ ComparatorView.view
                                        { bookmarkBeingOvered = model.bookmarkBeingOvered
                                        , comparisonType = model.comparisonType
                                        , impact = model.impact
                                        , onDragLeaveBookmark = OnDragLeaveBookmark
                                        , onDragOverBookmark = OnDragOverBookmark
                                        , onDragStartBookmark = OnDragStartBookmark
                                        , onDropBookmark = OnDropBookmark
                                        , selectAll = SelectAllBookmarks
                                        , selectNone = SelectNoBookmarks
                                        , session = session
                                        , switchComparisonType = SwitchComparisonType
                                        , toggle = ToggleComparedSimulation
                                        }
                                    ]
                                , footer = []
                                }

                        ConfirmSwitchToRegulatoryModal ->
                            ModalView.view
                                { size = ModalView.Standard
                                , close = SetModal NoModal
                                , title = "Avertissement"
                                , subTitle = Nothing
                                , formAction = Nothing
                                , content =
                                    [ div [ class "p-3" ]
                                        [ """Basculer en mode règlementaire réinitialisera les valeurs renseignées
                                             pour les champs avancés du mode exploratoire."""
                                            |> Markdown.simple []
                                        , p
                                            [ class "d-flex justify-content-center align-items-center gap-1 mt-4" ]
                                            [ button
                                                [ class "btn btn-primary"
                                                , onClick ConfirmSwitchToRegulatory
                                                ]
                                                [ text "Confirmer" ]
                                            , text "ou"
                                            , button [ class "btn btn-link ps-0", onClick (SetModal NoModal) ]
                                                [ text "rester en mode exploratoire" ]
                                            ]
                                        ]
                                    ]
                                , footer = []
                                }

                        ExplorerDetailsTab material ->
                            ModalView.view
                                { size = ModalView.Large
                                , close = SetModal NoModal
                                , title = material.name
                                , subTitle = Nothing
                                , formAction = Nothing
                                , content = [ Explore.textileMaterialDetails session.db material ]
                                , footer = []
                                }

                        NoModal ->
                            text ""

                        SelectExampleModal autocompleteState ->
                            AutocompleteSelector.view
                                { autocompleteState = autocompleteState
                                , closeModal = SetModal NoModal
                                , footer = []
                                , onAutocomplete = OnAutocompleteExample
                                , onAutocompleteSelect = OnAutocompleteSelect
                                , placeholderText = "tapez ici le nom du produit pour le rechercher"
                                , title = "Sélectionnez un produit"
                                , toLabel = Example.toName session.db.textile.examples
                                , toCategory = Example.toCategory session.db.textile.examples
                                }

                        SelectProductModal autocompleteState ->
                            AutocompleteSelector.view
                                { autocompleteState = autocompleteState
                                , closeModal = SetModal NoModal
                                , footer =
                                    [ a
                                        [ class "d-flex justify-content-between gap-2 align-items-center btn btn-primary"
                                        , href "https://forms.gle/JY6QYMppqRTiCM6g8"
                                        , target "_blank"
                                        ]
                                        [ Icon.plus
                                        , text "Suggérer une nouvelle catégorie"
                                        ]
                                    ]
                                , onAutocomplete = OnAutocompleteProduct
                                , onAutocompleteSelect = OnAutocompleteSelect
                                , placeholderText = "tapez ici une catégorie pour la rechercher"
                                , title = "Sélectionnez une catégorie de produit"
                                , toLabel = .name
                                , toCategory = always ""
                                }
                    ]
            )
      ]
    )


subscriptions : Model -> Sub Msg
subscriptions { modal } =
    case modal of
        NoModal ->
            Sub.none

        _ ->
            Browser.Events.onKeyDown (Key.escape (SetModal NoModal))
