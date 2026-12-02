module Views.Generic.CompositionModal exposing (view)

import Autocomplete exposing (Autocomplete)
import Data.AutocompleteSelector as AutocompleteSelector
import Data.Complement as Complement
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Generic.Amount exposing (Amount)
import Data.Generic.Component as Component
    exposing
        ( ExpandedElement
        , ExpandedLocalizedProcess
        )
import Data.Generic.Item as Item
    exposing
        ( ExpandedItem
        , Index
        , TargetElement
        , TargetItem
        )
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Query as Query exposing (Query)
import Data.Generic.Requirements exposing (DataContainer, Requirements)
import Data.Generic.Results as Results exposing (Results)
import Data.Impact.Definition exposing (Definition)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category exposing (Category)
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split
import Data.Unit as Unit
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (..)
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Views.Alert as Alert
import Views.FloatInput as FloatInput
import Views.Format as RichFormat
import Views.Generic.AmountInput as AmountInput
import Views.Generic.ProcessRow as ProcessRow exposing (emptyProcessRow)
import Views.Generic.RegionSelector as RegionSelector
import Views.Icon as Icon


{-| Config required by the composition modal.
-}
type alias Config db msg =
    { floatInputState : Maybe FloatInput.State
    , impact : Definition
    , labels :
        { addElement : String
        , elementNoun : String
        , elementNounPlural : String
        , itemLabelCaption : String
        , itemName : String
        }
    , lifeCycle : LifeCycle
    , noOp : msg
    , openSelectProcessModal : Category -> TargetItem -> Maybe Index -> Autocomplete Process -> msg
    , query : Query
    , removeElement : TargetElement -> msg
    , removeElementTransform : TargetElement -> Index -> msg
    , requirements : Requirements db
    , updateElementAmount : TargetElement -> FloatInput.State -> msg
    , updateElementMaterialCountry : TargetElement -> Maybe CountryCode.Code -> msg
    , updateElementTransformCountry : TargetElement -> Index -> Maybe CountryCode.Code -> msg
    , updateItemName : TargetItem -> String -> msg
    }


addElementButton : Config db msg -> TargetItem -> Html msg
addElementButton config targetItem =
    button
        [ type_ "button"
        , class "btn btn-primary"
        , class "d-flex justify-content-center align-items-center gap-1"
        , createElementMaterialAutocomplete config.requirements.db config.requirements.sector
            |> config.openSelectProcessModal Category.Material targetItem Nothing
            |> onClick
        ]
        [ Icon.plus
        , text config.labels.addElement
        ]


addElementTransformButton : Config db msg -> Process -> TargetElement -> Html msg
addElementTransformButton { openSelectProcessModal, query, requirements } material ( targetItem, elementIndex ) =
    let
        availableTransformProcesses =
            requirements.db.processes
                |> List.filter .visible
                |> Sector.anyOf [ requirements.sector ]
                |> Process.listAvailableMaterialTransforms material
                |> List.sortBy Process.getDisplayName
                |> Process.available (Item.elementTransforms ( targetItem, elementIndex ) query.items)

        autocompleteState =
            availableTransformProcesses
                |> AutocompleteSelector.init Process.getDisplayName
    in
    button
        [ type_ "button"
        , class "btn btn-sm btn-outline-primary text-nowrap"
        , class "d-flex align-items-center gap-1"
        , disabled <| List.isEmpty availableTransformProcesses
        , autocompleteState
            |> openSelectProcessModal Category.Transform targetItem (Just elementIndex)
            |> onClick
        ]
        [ Icon.plus
        , text "Ajouter une transformation"
        ]


assemblyLossProcessRows : Mass -> List Process -> List (Html msg)
assemblyLossProcessRows enteringMass operations =
    case operations of
        [] ->
            []

        operation :: nextOperations ->
            ProcessRow.view [ class "fs-7" ]
                { emptyProcessRow
                    | amount = RichFormat.kilograms enteringMass
                    , label = text ("Assemblage\u{00A0}: " ++ Process.getDisplayName operation)
                    , waste = RichFormat.qtyVariationRatioAsWastePercent operation.qtyVariationRatio
                }
                :: assemblyLossProcessRows
                    (enteringMass |> Unit.applyQtyVariationRatio operation.qtyVariationRatio)
                    nextOperations


assemblyLossRows : Config db msg -> Mass -> List (Html msg)
assemblyLossRows config elementMass =
    case
        config.query
            |> Query.getAssemblyOperations config.requirements
            |> Query.expandAssembly config.requirements.db.processes
    of
        Err error ->
            [ ("Erreur de récupération des opérations d’assemblage\u{00A0}: " ++ error)
                |> Alert.simpleError (Just "Erreur")
            ]

        Ok operations ->
            let
                deadstocks =
                    config.query
                        |> Query.getDeadstocks config.requirements

                postAssemblyMass =
                    operations
                        |> List.foldl
                            (\operation mass ->
                                mass |> Unit.applyQtyVariationRatio operation.qtyVariationRatio
                            )
                            elementMass

                deadstockRows =
                    if deadstocks == Split.zero then
                        []

                    else
                        [ ProcessRow.view [ class "fs-7" ]
                            { emptyProcessRow
                                | amount = RichFormat.kilograms postAssemblyMass
                                , label = text "Stocks dormants"
                                , waste =
                                    deadstocks
                                        |> Unit.wasteToQtyVariation
                                        |> RichFormat.qtyVariationRatioAsWastePercent
                            }
                        ]
            in
            if List.isEmpty operations && deadstocks == Split.zero then
                []

            else
                compositionSectionHeading "Autres pertes" Nothing
                    :: assemblyLossProcessRows elementMass operations
                    ++ deadstockRows


createElementMaterialAutocomplete : DataContainer db -> Sector -> Autocomplete Process
createElementMaterialAutocomplete db sector =
    db.processes
        |> Process.listAvailableByCategory sector Category.Material
        -- Exclude packaging materials as they're available in a dedicated section
        |> List.filter (\{ categories } -> not <| List.member Category.Packaging categories)
        |> AutocompleteSelector.init Process.getDisplayName


compositionSectionHeading : String -> Maybe (Html msg) -> Html msg
compositionSectionHeading title maybeAction =
    -- Note: heading rows span the table because they're not data. Process rows keep defining
    -- the shared columns, so amounts and impacts stay aligned across all elements
    tr [ class "composition-section" ]
        [ td [ class "p-3 pb-2", colspan 6 ]
            [ div [ class "d-flex justify-content-between align-items-center gap-2" ]
                [ span [ class "fw-bold" ] [ text title ]
                , maybeAction |> Maybe.withDefault (text "")
                ]
            ]
        ]


deleteElementButton : Config db msg -> TargetElement -> Html msg
deleteElementButton config targetElement =
    button
        [ type_ "button"
        , class "btn btn-sm btn-outline-secondary text-nowrap"
        , class "d-flex align-items-center gap-1"
        , attribute "aria-label" "Supprimer l’élément"
        , onClick (config.removeElement targetElement)
        ]
        [ Icon.trash
        , text "Supprimer"
        ]


elementAmountInput : Config db msg -> TargetElement -> Process -> Amount -> Html msg
elementAmountInput config (( ( _, itemIndex ), elementIndex ) as targetElement) process amount =
    if config.requirements.sector == Sector.Textile then
        RichFormat.amount process amount

    else
        amount
            |> AmountInput.view
                { id = "element-" ++ String.fromInt itemIndex ++ "-" ++ String.fromInt elementIndex
                , label = "Quantité"
                , noOp = config.noOp
                , onInput = config.updateElementAmount targetElement
                , state = config.floatInputState
                , unit = process.unit
                , writeAccess = FloatInput.Writeable
                }


{-| Renders a single item element's composition rows (header, summary, raw material, transforms, transport, assembly losses)
-}
elementCompositionRows : Config db msg -> TargetElement -> ExpandedElement -> Results -> Results -> List (Html msg)
elementCompositionRows config targetElement expandedElement itemResults elementResults =
    let
        ( ( component, itemIndex ), _ ) =
            targetElement

        { amount, material, transforms } =
            expandedElement

        finalAmount =
            case config.query.items |> LE.getAt itemIndex of
                Just item ->
                    amount
                        |> Item.finalElementAmount config.requirements.db component item
                        |> Result.withDefault amount

                Nothing ->
                    amount

        elementCooling =
            Process.isTransportedCooled material.process

        stageItems =
            Results.extractItems elementResults

        materialResults =
            stageItems
                |> LE.find (Results.extractStage >> (==) (Just Results.MaterialStage))
                |> Maybe.withDefault Results.empty

        transformsResults =
            stageItems
                |> List.filter (Results.extractStage >> (==) (Just Results.TransformStage))

        elementMass =
            Results.extractMass elementResults

        assembledElementMass =
            elementMass
                |> LifeCycle.assembledMass config.requirements config.query

        share =
            Results.extractUnitMass itemResults
                |> Component.elementMassShare elementMass

        transportImpacts =
            stageItems
                |> List.filter (Results.extractStage >> (==) (Just Results.TransportStage))
                |> List.map Results.extractImpacts
                |> ImpactSet.sumImpacts

        totalImpact =
            impactPill config <| Results.getTotalImpacts elementResults

        elementSummary =
            ProcessRow.view [ class "fs-7" ]
                { emptyProcessRow
                    | amount =
                        finalAmount
                            |> elementAmountInput config targetElement material.process
                    , impact =
                        if transportImpacts == ImpactSet.empty then
                            totalImpact

                        else
                            span []
                                [ totalImpact
                                , span [ class "text-muted fw-normal" ]
                                    [ text " (dont transport "
                                    , transportImpacts |> RichFormat.impact config.impact
                                    , text ")"
                                    ]
                                ]
                    , label =
                        span [ class "text-muted" ]
                            [ text <| "Poids du " ++ String.toLower config.labels.elementNoun ++ "\u{00A0}: "
                            , span [ class "fw-bold" ] [ RichFormat.kilograms assembledElementMass ]
                            , text " ("
                            , share |> RichFormat.splitAsPercentage 0
                            , text ")"
                            ]
                }

        transformRows =
            if List.isEmpty transforms then
                [ ProcessRow.view [ class "fs-7 text-muted" ]
                    { emptyProcessRow | label = text "Aucune transformation" }
                ]

            else
                ProcessRow.columnHeaders
                    { amount = "Quantité"
                    , country = "Origine"
                    , label = "Intitulé"
                    , waste = "Pertes"
                    }
                    :: transformProcessRows config
                        elementCooling
                        targetElement
                        transformsResults
                        transforms
                    ++ (LE.last transformsResults
                            |> Maybe.map Results.extractMass
                            |> Maybe.withDefault (Results.extractMass materialResults)
                            |> finalElementTransportView config elementCooling (Component.getFinalElementCountry expandedElement)
                       )
    in
    elementHeader config targetElement
        :: elementSummary
        :: compositionSectionHeading "Matière première" Nothing
        :: materialCompositionRows config targetElement materialResults material
        ++ materialTransportView config elementCooling materialResults material transforms
        ++ (compositionSectionHeading "Étape de transformation"
                (Just <| addElementTransformButton config material.process targetElement)
                :: transformRows
           )
        ++ assemblyLossRows config elementMass


elementHeader : Config db msg -> TargetElement -> Html msg
elementHeader config (( ( component, _ ), elementIndex ) as targetElement) =
    tr []
        [ td [ class "py-2 px-3", colspan 6 ]
            [ div [ class "d-flex justify-content-between align-items-center gap-2" ]
                [ span [ class "fw-bold" ]
                    [ text <| config.labels.elementNoun ++ " " ++ String.fromInt (elementIndex + 1) ]
                , if List.length component.elements > 1 then
                    deleteElementButton config targetElement

                  else
                    text ""
                ]
            ]
        ]


elementTransportView : Config db msg -> List (Attribute msg) -> Bool -> Mass -> Maybe Country -> Maybe Country -> Html msg
elementTransportView ({ query } as config) attributes cooling transportedMass maybeFrom maybeTo =
    let
        { transportOptions } =
            query

        displayElementTransport =
            transportedMass
                |> LifeCycle.computeTransportedMassImpacts config.requirements
                    -- Notes:
                    --   - air transport is always disabled before assembly (see Generic.computeTransports)
                    --   - cooling before assembly is driven by the material process, not the transport option
                    { transportOptions | byAir = Split.zero, cooling = Just cooling }
                    maybeFrom
                    maybeTo
    in
    case displayElementTransport of
        Err error ->
            ProcessRow.view attributes
                { emptyProcessRow
                    | label = error |> Alert.simpleError (Just "Erreur de calcul de distance")
                }

        Ok transport ->
            let
                renderCountry maybeCountry =
                    case maybeCountry of
                        Just { code, name } ->
                            abbr [ title name ] [ text <| CountryCode.toString code ]

                        Nothing ->
                            text "Région inconnue"

                renderModeIfAny icon distance =
                    if distance |> Quantity.greaterThan Quantity.zero then
                        [ icon, RichFormat.km distance ]

                    else
                        []
            in
            ProcessRow.view (class "fs-7 text-muted" :: attributes)
                { emptyProcessRow
                    | country =
                        div [ class "d-flex flex-wrap justify-content-end align-items-center gap-2" ] <|
                            -- Note: it's supposed for now that a plane can transport either cooled or non-cooled stuff
                            renderModeIfAny Icon.plane transport.air
                                ++ renderModeIfAny Icon.boat transport.sea
                                ++ renderModeIfAny Icon.boatCooled transport.seaCooled
                                ++ renderModeIfAny Icon.bus transport.road
                                ++ renderModeIfAny Icon.busCooled transport.roadCooled
                                ++ [ Icon.package
                                   , RichFormat.kilograms transportedMass
                                   ]
                    , impact =
                        transport.impacts
                            |> RichFormat.impact config.impact
                    , label =
                        div [ class "d-flex align-items-center gap-1 text-nowrap text-muted" ]
                            [ text "Transport\u{00A0}"
                            , renderCountry maybeFrom
                            , text " → "
                            , renderCountry maybeTo
                            ]
                }


{-| Render transports from the last transform step of an element to the assembly or distribution stage
-}
finalElementTransportView : Config db msg -> Bool -> Maybe Country -> Mass -> List (Html msg)
finalElementTransportView ({ query, requirements } as config) cooling elementCountry mass =
    requirements.db.countries
        |> Sector.anyOf [ requirements.sector ]
        |> Country.resolveMaybe query.assembly.country
        |> Result.map (elementTransportView config [ class "subdued" ] cooling mass elementCountry)
        |> Result.map List.singleton
        |> Result.withDefault []


impactPill : Config db msg -> Impacts -> Html msg
impactPill config impacts =
    span [ class "ImpactPill bg-info-subtle" ]
        [ impacts |> RichFormat.impact config.impact
        ]


itemCompositionModalBody : Config db msg -> TargetItem -> ExpandedItem -> Results -> Html msg
itemCompositionModalBody config targetItem { component, elements } itemResults =
    let
        elementCount =
            List.length elements

        compositionStat : String -> List (Html msg) -> Html msg
        compositionStat caption value =
            div [ class "d-flex flex-column" ]
                [ dt [ class "fs-8 text-muted order-2 mb-0" ] [ text caption ]
                , dd [ class "fw-bold text-secondary order-1 mb-0 ps-0" ] value
                ]
    in
    div [ class "d-flex flex-column gap-3 p-3" ]
        [ div [ class "d-flex flex-row align-items-center gap-2" ]
            [ label [ class "text-nowrap", for "item-label" ] [ text config.labels.itemLabelCaption ]
            , input
                [ type_ "text"
                , class "form-control"
                , id "item-label"
                , placeholder config.labels.itemName
                , value component.name
                , onInput (config.updateItemName targetItem)
                ]
                []
            ]

        -- FIXME: responsive gap
        , div
            [ class "d-flex flex-wrap gap-4 align-items-center bg-info-subtle border rounded row-gap-1 column-gap-2 column-gap-lg-5 p-3"
            , attribute "aria-live" "polite"
            ]
            [ span [ class "d-flex align-items-center gap-2" ]
                [ span [ class "fs-4 mt-1 text-secondary opacity-75", attribute "aria-hidden" "true" ] [ Icon.info ]
                , span [ class "fw-bold text-secondary" ] [ text "Détails de la composition" ]
                ]
            , compositionStat
                (String.toLower <|
                    if elementCount == 1 then
                        config.labels.elementNoun

                    else
                        config.labels.elementNounPlural
                )
                [ text <| String.fromInt elementCount ]
            , compositionStat "masse unitaire"
                [ Results.extractUnitMass itemResults
                    |> LifeCycle.assembledMass config.requirements config.query
                    |> RichFormat.kilograms
                ]
            , compositionStat "impact total"
                [ Results.getTotalImpacts itemResults
                    |> RichFormat.impact config.impact
                ]
            ]
        , div [ class "d-flex justify-content-between align-items-center gap-2" ]
            [ h3 [ class "h5 mb-0" ]
                [ text <| "Liste des " ++ String.toLower config.labels.elementNounPlural ++ " et leurs étapes de transformation" ]
            , addElementButton config targetItem
            ]
        , div [ class "table-responsive" ]
            [ table [ class "CompositionElements table table-sm table-borderless mb-0 w-100" ]
                (caption [ class "visually-hidden" ]
                    [ text <| "Composition des " ++ String.toLower config.labels.elementNounPlural ]
                    :: (if List.isEmpty elements then
                            [ tbody []
                                [ ProcessRow.view [] { emptyProcessRow | label = text "Aucun élément" }
                                ]
                            ]

                        else
                            List.map3
                                (\elementIndex expandedElement elementResults ->
                                    tbody [ class "composition-element" ] <|
                                        elementCompositionRows config
                                            ( targetItem, elementIndex )
                                            expandedElement
                                            itemResults
                                            elementResults
                                )
                                (List.range 0 (elementCount - 1))
                                elements
                                (Results.extractItems itemResults)
                                |> List.intersperse
                                    -- use an empty table row to separate elements
                                    (tbody [ class "composition-element-gap" ]
                                        [ tr [ attribute "aria-hidden" "true" ]
                                            [ td [ colspan 6 ] [] ]
                                        ]
                                    )
                       )
                )
            ]
        ]


{-| Transport that _leaves_ an element's raw material step:

  - with a transform, it's the transport toward the first transformation step
  - without any transforms, trabnsport is toward assembly directly

-}
materialTransportView : Config db msg -> Bool -> Results -> ExpandedLocalizedProcess -> List ExpandedLocalizedProcess -> List (Html msg)
materialTransportView config cooling materialResults material transforms =
    case transforms of
        firstTransform :: _ ->
            [ firstTransform.country
                |> elementTransportView config
                    []
                    cooling
                    (Results.extractMass materialResults)
                    material.country
            ]

        [] ->
            Results.extractMass materialResults
                |> finalElementTransportView config cooling material.country


materialCompositionRows :
    Config db msg
    -> TargetElement
    -> Results
    -> ExpandedLocalizedProcess
    -> List (Html msg)
materialCompositionRows config targetElement materialResults material =
    let
        complementsImpacts =
            Results.extractComplementsImpacts materialResults

        materialRow =
            ProcessRow.view [ class "fs-7" ]
                { emptyProcessRow
                    | actions = modifyMaterialButton config targetElement
                    , amount =
                        Results.extractAmount materialResults
                            |> RichFormat.amount material.process
                    , country =
                        RegionSelector.view
                            { attrs = []
                            , classes = "RegionSelector form-select-sm w-100"
                            , countries = config.requirements.db.countries
                            , disabled = False
                            , domId = "material-country-" ++ Item.targetElementToString targetElement
                            , emptyLabel = "---"
                            , hideLabel = True
                            , label = Just "Région"
                            , sector = config.requirements.sector
                            , select = config.updateElementMaterialCountry targetElement
                            , selected = material.country |> Maybe.map .code
                            , showCode = True
                            }
                    , impact =
                        impactPill config <| Results.getTotalImpacts materialResults
                    , label =
                        span [ class "fw-bold", title <| Process.getDisplayName material.process ]
                            [ text <| Process.getDisplayName material.process
                            ]
                }

        complementsRow =
            if complementsImpacts /= Complement.emptyComplementsResultsImpacts then
                [ ProcessRow.view [ class "fs-7 text-muted" ]
                    { emptyProcessRow
                        | impact =
                            complementsImpacts
                                |> Complement.mergeComplementsResultsImpacts
                                |> RichFormat.impact config.impact
                        , label =
                            span
                                [ class "cursor-help fs-8"
                                , title (Complement.formatComplementsResultsImpacts config.impact complementsImpacts)
                                ]
                                [ span [ class "ComponentElementIcon" ] [ Icon.calculator ]
                                , text "Dont compléments"
                                ]
                    }
                ]

            else
                []
    in
    materialRow :: complementsRow


modifyMaterialButton : Config db msg -> TargetElement -> Html msg
modifyMaterialButton config ( targetItem, elementIndex ) =
    button
        [ type_ "button"
        , class "btn btn-sm btn-outline-primary text-nowrap"
        , attribute "aria-label" "Changer de matière première"
        , config.requirements.db.processes
            |> Process.listAvailableByCategory config.requirements.sector Category.Material
            |> AutocompleteSelector.init Process.getDisplayName
            |> config.openSelectProcessModal Category.Material targetItem (Just elementIndex)
            |> onClick
        ]
        [ Icon.pencil ]


transformProcessRows :
    Config db msg
    -> Bool
    -> TargetElement
    -> List Results
    -> List ExpandedLocalizedProcess
    -> List (Html msg)
transformProcessRows config cooling targetElement transformsResults transforms =
    transforms
        |> List.indexedMap
            (\transformIndex transform ->
                let
                    transformResult =
                        transformsResults
                            |> LE.getAt transformIndex
                            |> Maybe.withDefault Results.empty

                    -- note: outbound transport from the raw material step is rendered in the material section
                    inboundTransport =
                        case transformIndex of
                            0 ->
                                []

                            index ->
                                let
                                    previousMass =
                                        transformsResults
                                            |> LE.getAt (index - 1)
                                            |> Maybe.withDefault Results.empty
                                            |> Results.extractMass

                                    previousCountry =
                                        transforms
                                            |> LE.getAt (index - 1)
                                            |> Maybe.andThen .country
                                in
                                [ transform.country
                                    |> elementTransportView config [] cooling previousMass previousCountry
                                ]

                    tooltipText =
                        "Procédé\u{00A0}: "
                            ++ Process.getDisplayName transform.process
                            ++ (transform.country
                                    |> LifeCycle.loadEnergyMixes config.requirements.config
                                    |> Result.map
                                        (\{ elec, heat } ->
                                            "\nÉlectricité\u{00A0}: "
                                                ++ Process.getDisplayName elec
                                                ++ "\nChaleur\u{00A0}: "
                                                ++ Process.getDisplayName heat
                                        )
                                    |> Result.withDefault ""
                               )
                in
                inboundTransport
                    ++ [ ProcessRow.view [ class "fs-7 border-top" ]
                            { emptyProcessRow
                                | actions =
                                    button
                                        [ type_ "button"
                                        , class "btn btn-sm btn-outline-secondary"
                                        , attribute "aria-label" "Supprimer la transformation"
                                        , transformIndex
                                            |> config.removeElementTransform targetElement
                                            |> onClick
                                        ]
                                        [ Icon.trash ]
                                , amount =
                                    Results.extractAmount transformResult
                                        |> RichFormat.amount transform.process
                                , country =
                                    RegionSelector.view
                                        { attrs = []
                                        , classes = "RegionSelector form-select-sm w-100"
                                        , countries = config.requirements.db.countries
                                        , disabled = False
                                        , domId =
                                            "transform-country-"
                                                ++ Item.targetElementToString targetElement
                                                ++ "-"
                                                ++ String.fromInt transformIndex
                                        , emptyLabel = "---"
                                        , hideLabel = True
                                        , label = Just "Région"
                                        , sector = config.requirements.sector
                                        , select = config.updateElementTransformCountry targetElement transformIndex
                                        , selected = transform.country |> Maybe.map .code
                                        , showCode = True
                                        }
                                , impact =
                                    impactPill config <| Results.extractImpacts transformResult
                                , label =
                                    span [ class "fw-bold cursor-help", title tooltipText ]
                                        [ text <| Process.getDisplayName transform.process
                                        ]
                                , waste =
                                    RichFormat.qtyVariationRatioAsWastePercent transform.process.qtyVariationRatio
                            }
                       ]
            )
        |> List.concat


{-| Production item composition editor modal body.
-}
view : Config db msg -> TargetItem -> Html msg
view ({ lifeCycle, query } as config) ( _, itemIndex ) =
    case Item.expandItems config.requirements.db query.items of
        Err error ->
            Alert.simpleError (Just "Erreur") error

        Ok expandedItems ->
            case LE.getAt itemIndex expandedItems of
                Just expandedItem ->
                    Results.extractItems lifeCycle.production
                        |> LE.getAt itemIndex
                        |> Maybe.withDefault Results.empty
                        |> itemCompositionModalBody config ( expandedItem.component, itemIndex ) expandedItem

                Nothing ->
                    Alert.simpleError (Just "Erreur") "Composant introuvable"
