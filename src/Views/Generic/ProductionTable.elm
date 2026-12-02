module Views.Generic.ProductionTable exposing (view)

import Autocomplete exposing (Autocomplete)
import Data.AutocompleteSelector as AutocompleteSelector
import Data.Format as DataFormat
import Data.Generic.Amount as Amount
import Data.Generic.Component as Component
    exposing
        ( Component
        , ExpandedElement
        )
import Data.Generic.Item as Item
    exposing
        ( ExpandedItem
        , Index
        , ProductionItem(..)
        , Quantity
        , TargetItem
        )
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Query exposing (Query)
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results exposing (Results)
import Data.Impact.Definition exposing (Definition)
import Data.Process as Process
import Data.Process.Category as Category
import Html exposing (..)
import Html.Attributes as Attr exposing (..)
import Html.Events exposing (..)
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Route exposing (Route)
import Views.Alert as Alert
import Views.Button as Button
import Views.FloatInput as FloatInput
import Views.Format as RichFormat
import Views.Generic.AmountInput as AmountInput
import Views.Generic.Context as Context exposing (Context)
import Views.Generic.ItemRow as ItemRow exposing (emptyItemRow)
import Views.Icon as Icon
import Views.Link as Link


type alias Config db msg =
    { context : Context
    , detailed : List Index
    , docsUrl : Maybe String
    , documentationLink : Html msg
    , explorerRoute : Maybe Route
    , finishedMass : Mass
    , floatInputState : Maybe FloatInput.State
    , impact : Definition
    , labels :
        { add : String
        , empty : String
        , itemName : String
        , productionHeading : String
        }
    , noOp : msg
    , openItemEditModal : TargetItem -> msg
    , openSelectProductionItem : Autocomplete ProductionItem -> msg
    , productWeight : Maybe Mass
    , query : Query
    , removeItem : Index -> msg
    , requirements : Requirements db
    , setDetailed : List Index -> msg
    , unitMassLocked : Bool
    , updateItemQuantity : Index -> Quantity -> msg
    , updateItemUnitMass : Index -> FloatInput.State -> msg
    }


addProductionItemButton : Config db msg -> Html msg
addProductionItemButton ({ requirements } as config) =
    let
        availableComponents =
            requirements.db.components
                |> List.filter (not << Component.isEmpty)
                |> List.filter (.sectors >> List.member requirements.sector)
                |> List.map ComponentItem

        availableMaterials =
            case config.context of
                Context.Generic ->
                    requirements.db.processes
                        |> Process.listAvailableByCategory requirements.sector Category.Material
                        -- Exclude packaging materials as they're available in a dedicated section
                        |> List.filter (\{ categories } -> not <| List.member Category.Packaging categories)
                        |> List.map MaterialItem

                Context.TextileTrims ->
                    []

        availableProductionItems =
            availableComponents ++ availableMaterials

        autocompleteState =
            availableProductionItems
                |> List.sortBy Item.productionItemToLabel
                |> AutocompleteSelector.init Item.productionItemToLabel
    in
    button
        [ type_ "button"
        , class "btn btn-outline-primary w-100"
        , class "d-flex justify-content-center align-items-center"
        , class "gap-1 w-100"
        , disabled <| List.isEmpty availableProductionItems
        , onClick <| config.openSelectProductionItem autocompleteState
        ]
        [ Icon.plus
        , text config.labels.add
        ]


{-| Renders elements summary when an item is expanded
-}
elementSummaryRow : Config db msg -> Results -> ExpandedElement -> Results -> Html msg
elementSummaryRow config itemResults { material, transforms } elementResults =
    let
        elementMass =
            Results.extractMass elementResults

        materialLabel { country, process } =
            String.join " "
                [ Process.getDisplayName process
                , "(" ++ (country |> Maybe.map .name |> Maybe.withDefault "Inconnu") ++ ")"
                ]

        outputAmount =
            Results.extractAmount elementResults

        amountInfo =
            span [ class "d-flex text-muted fs-8" ]
                [ if material.process.unit /= Process.Kilogram then
                    span [] [ text "(", RichFormat.amount material.process outputAmount, text ")\u{00A0}" ]

                  else
                    text ""
                , elementMass
                    |> LifeCycle.assembledMass config.requirements config.query
                    |> RichFormat.kilograms
                ]
    in
    ItemRow.view [ class "fs-7 border-top" ]
        { emptyItemRow
            | impacts =
                Results.getTotalImpacts elementResults
                    |> RichFormat.impact config.impact
            , label =
                div [ class "d-flex flex-column" ]
                    [ div [ title <| materialLabel material ]
                        [ text <| materialLabel material
                        ]
                    , div
                        [ class "d-flex align-items-center gap-1 text-muted"
                        , title <| Component.transformListToString transforms
                        ]
                        [ if List.isEmpty transforms then
                            text "Aucune transformation"

                          else
                            text <| Component.transformListToString transforms
                        ]
                    ]
            , unitMass =
                div [ class "d-flex flex-column align-items-end" ]
                    [ Results.extractUnitMass itemResults
                        |> Component.elementMassShare elementMass
                        |> RichFormat.splitAsPercentage 1
                    , amountInfo
                    ]
        }


expandToggler : Config db msg -> Index -> Bool -> Html msg
expandToggler config itemIndex collapsed =
    let
        label =
            if collapsed then
                "Déplier les détails"

            else
                "Replier les détails"
    in
    button
        [ type_ "button"
        , class "btn btn-link text-muted text-decoration-none font-monospace fs-6 p-0 m-0"
        , title label
        , attribute "aria-label" label
        , attribute "aria-expanded"
            (if collapsed then
                "false"

             else
                "true"
            )
        , attribute "aria-controls" <| itemDetailsId itemIndex
        , onClick <|
            config.setDetailed <|
                if collapsed then
                    LE.unique <| itemIndex :: config.detailed

                else
                    List.filter ((/=) itemIndex) config.detailed
        ]
        [ if collapsed then
            text "▶"

          else
            text "▼"
        ]


itemActions : Config db msg -> Index -> Component -> Html msg
itemActions config itemIndex component =
    let
        deleteButton =
            button
                [ type_ "button"
                , class "btn btn-sm btn-outline-secondary"
                , attribute "aria-label" "Supprimer"
                , onClick (config.removeItem itemIndex)
                ]
                [ Icon.trash ]

        editButton =
            button
                [ type_ "button"
                , class "btn btn-sm btn-outline-secondary"
                , attribute "aria-label" "Modifier la composition"
                , onClick (config.openItemEditModal ( component, itemIndex ))
                ]
                [ Icon.pencil ]
    in
    div [ class "btn-group" ]
        (if config.context /= Context.TextileTrims then
            [ editButton, deleteButton ]

         else
            [ deleteButton ]
        )


itemDetailedRows : Config db msg -> List ExpandedElement -> Results -> List (Html msg)
itemDetailedRows config elements itemResults =
    if List.isEmpty elements then
        List.singleton <|
            ItemRow.view [ class "bg-light border-bottom" ]
                { emptyItemRow | label = text "Aucun élément" }

    else
        List.map2
            (elementSummaryRow config itemResults)
            elements
            (Results.extractItems itemResults)


itemDetailsId : Index -> String
itemDetailsId itemIndex =
    "item-table-" ++ String.fromInt itemIndex


itemTableHeader : Config db msg -> Html msg
itemTableHeader config =
    -- Note: header cells use <th scope="col"> so thead semantics stay valid for AT
    tr [ class "fs-8 fw-normal text-muted border-bottom" ]
        [ th [ class "ps-2 py-2 align-middle", scope "col" ]
            [ span [ class "visually-hidden" ] [ text "Détails" ] ]
        , th [ class "py-2 text-end align-middle text-nowrap", scope "col" ]
            [ text "Masse unitaire" ]
        , th [ class "py-2 align-middle text-truncate w-100", style "max-width" "0", scope "col" ]
            [ text config.labels.itemName ]
        , th [ class "py-2 align-middle text-center", scope "col" ]
            [ text "Quantité" ]
        , th [ class "py-2 text-end align-middle text-nowrap", scope "col" ]
            [ text "Masse totale" ]
        , th [ class "py-2 text-end align-middle text-nowrap", style "min-width" "80px", scope "col" ]
            [ text "Impacts" ]
        , th [ class "py-2 pe-3 text-end align-middle text-nowrap", scope "col" ]
            [ span [ class "visually-hidden" ] [ text "Actions" ] ]
        ]


itemView : Config db msg -> Index -> ExpandedItem -> Results -> List (Html msg)
itemView config itemIndex { component, elements, quantity } itemResults =
    let
        collapsed =
            config.detailed
                |> List.member itemIndex
                |> not
    in
    [ tbody
        (if itemIndex > 0 then
            -- Better visually separate components items when they're stacked and opened
            [ style "border-top" "1px solid #777" ]

         else
            []
        )
        [ ItemRow.view [ class "border-bottom", classList [ ( "table-info", not collapsed ) ] ]
            { actions = itemActions config itemIndex component
            , expander =
                if config.context == Context.TextileTrims then
                    text ""

                else
                    expandToggler config itemIndex collapsed
            , impacts =
                Results.getTotalImpacts itemResults
                    |> RichFormat.impact config.impact
            , label = span [ title component.name ] [ text component.name ]
            , quantity = quantity |> quantityInput config itemIndex
            , totalMass =
                Results.extractMass itemResults
                    |> LifeCycle.assembledMass config.requirements config.query
                    |> RichFormat.kilograms
            , unitMass =
                if config.context == Context.TextileTrims then
                    Results.extractUnitMass itemResults
                        |> LifeCycle.assembledMass config.requirements config.query
                        |> RichFormat.kilograms

                else
                    itemResults
                        |> unitMassInput config itemIndex elements
            }
        ]
    , itemDetailedRows config elements itemResults
        |> tbody [ class "table-light", id <| itemDetailsId itemIndex, hidden collapsed ]
    ]


unitMassInput : Config db msg -> Index -> List Component.ExpandedElement -> Results -> Html msg
unitMassInput config itemIndex elements itemResults =
    let
        mass =
            config.query.items
                |> LE.getAt itemIndex
                |> Maybe.andThen .unitMass
                |> Maybe.withDefault
                    (Results.extractUnitMass itemResults
                        |> LifeCycle.assembledMass config.requirements config.query
                    )

        writeAccess =
            -- An element whose material process has no known mass per unit makes the item unit mass uneditable.
            if elements |> List.any (.material >> .process >> Process.hasValidMassPerUnit >> not) then
                FloatInput.ReadOnly "La masse par unité du procédé mobilisé n’est pas connue à ce jour"

            else if mass == Quantity.zero then
                FloatInput.ReadOnly "La masse des éléments du composant est nulle, édition impossible"

            else if config.unitMassLocked then
                FloatInput.ReadOnly "La masse unitaire n’est pas modifiable tant que la modale d’édition du composant est ouverte"

            else
                FloatInput.Writeable
    in
    Mass.inKilograms mass
        |> Amount.fromFloat
        |> AmountInput.view
            { id = "unit-mass-" ++ String.fromInt itemIndex
            , label = "Masse unitaire"
            , noOp = config.noOp
            , onInput = config.updateItemUnitMass itemIndex
            , state = config.floatInputState
            , unit = Process.Kilogram
            , writeAccess = writeAccess
            }


quantityInput : Config db msg -> Index -> Quantity -> Html msg
quantityInput config itemIndex quantity =
    div [ class "input-group", style "width" "70px" ]
        [ input
            [ type_ "number"
            , class "form-control form-control-sm text-end"
            , quantity |> Item.quantityToInt |> String.fromInt |> value
            , step "1"
            , Attr.min "1"
            , onInput <|
                \str ->
                    String.toInt str
                        |> Maybe.andThen
                            (\int ->
                                if int > 0 then
                                    Just int

                                else
                                    Nothing
                            )
                        |> Maybe.map (Item.quantityFromInt >> config.updateItemQuantity itemIndex)
                        |> Maybe.withDefault config.noOp
            ]
            []
        ]


massSharePill : Float -> Html msg
massSharePill share =
    let
        classes =
            if share > 100 then
                "bg-danger-subtle text-danger-emphasis"

            else if share == 100 then
                "bg-success-subtle text-success-emphasis"

            else
                "bg-warning-subtle text-warning-emphasis"

        hundredths =
            round (share * 100)

        remainder =
            remainderBy 100 hundredths

        whole =
            hundredths // 100
    in
    span [ class <| classes ++ " badge rounded-pill fw-bold flex-shrink-0 fs-6" ]
        [ text <|
            if remainder == 0 then
                String.fromInt whole ++ "%"

            else
                String.fromInt whole
                    ++ ","
                    ++ (remainder |> String.fromInt |> String.padLeft 2 '0')
                    ++ "%"
        ]


massShareSummary : Config db msg -> Html msg
massShareSummary config =
    case config.context of
        Context.Generic ->
            case config.productWeight of
                Just target ->
                    let
                        share =
                            DataFormat.roundedMassShare 2 config.finishedMass target
                    in
                    div [ class "px-3 pt-2 pb-1 d-flex flex-column gap-1" ]
                        [ div [ class "d-flex justify-content-between align-items-baseline gap-3" ]
                            [ span [] [ text "Somme des masses de matériaux\u{00A0}:" ]
                            , span [ class "fw-bold text-nowrap" ] [ RichFormat.kilograms config.finishedMass ]
                            ]
                        , div [ class "d-flex justify-content-between align-items-center gap-3" ]
                            [ span [ class "text-muted" ]
                                [ text "Masses des matériaux par rapport au poids du produit\u{00A0}:" ]
                            , massSharePill share
                            ]
                        ]

                Nothing ->
                    text ""

        Context.TextileTrims ->
            text ""


view : Config db msg -> Results -> Html msg
view ({ docsUrl, explorerRoute, query } as config) productionResults =
    div [ class "card shadow-sm" ]
        [ div [ class "card-header d-flex align-items-center justify-content-between gap-2" ]
            [ h2 [ class "h5 mb-0" ]
                [ text config.labels.productionHeading
                , case explorerRoute of
                    Just route ->
                        Link.smallPillExternal
                            [ Route.href route
                            , Attr.title "Explorer"
                            , attribute "aria-label" "Explorer"
                            ]
                            [ Icon.search ]

                    Nothing ->
                        text ""
                ]
            , div [ class "d-flex flex-fill justify-content-end align-items-center gap-2" ]
                [ span [ class "cursor-help", Attr.title "Hors transports" ]
                    [ productionResults
                        |> Results.getTotalImpacts
                        |> RichFormat.impact config.impact
                    ]
                , case docsUrl of
                    Just url ->
                        Button.docsPillLink
                            [ href url, target "_blank", style "height" "24px" ]
                            [ Icon.question ]

                    Nothing ->
                        text ""
                ]
            , config.documentationLink
            ]
        , massShareSummary config
        , if List.isEmpty query.items then
            div [ class "card-body" ]
                [ text config.labels.empty
                ]

          else
            case Item.expandItems config.requirements.db query.items of
                Err error ->
                    error |> Alert.simpleError (Just "Erreur")

                Ok expandedItems ->
                    div [ class "table-responsive" ]
                        [ table [ class "table table-sm table-borderless mb-0" ]
                            (thead []
                                [ itemTableHeader config ]
                                :: List.concat
                                    (List.map3 (itemView config)
                                        (List.range 0 (List.length query.items - 1))
                                        expandedItems
                                        (Results.extractItems productionResults)
                                    )
                            )
                        ]
        , addProductionItemButton config
        ]
