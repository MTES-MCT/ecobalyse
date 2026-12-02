module Views.Component exposing
    ( Config
    , editorView
    , itemEditorView
    , productCategorySelectorView
    , sectorLabels
    )

import Autocomplete exposing (Autocomplete)
import Data.AutocompleteSelector as AutocompleteSelector
import Data.Component as Component
    exposing
        ( EndOfLifeMaterialImpacts
        , ExpandedQuantifiedProcess
        , Index
        , LifeCycle
        , ProductionItem
        , Quantity
        , Query
        , Requirements
        , TargetElement
        , TargetItem
        )
import Data.Component.Config as Config
import Data.Component.ProductCategory as ProductCategory exposing (ProductCategory)
import Data.Country.Code as CountryCode
import Data.Impact as Impact
import Data.Impact.Definition as Definition exposing (Definition)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category exposing (Category)
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Transport exposing (Transport)
import Dict.Any as AnyDict
import Html exposing (..)
import Html.Attributes as Attr exposing (..)
import Html.Events as Events exposing (..)
import Json.Encode as Encode
import List.Extra as LE
import Mass exposing (Mass)
import Route exposing (Route)
import Views.Alert as Alert
import Views.Button as Button
import Views.Component.AmountInput as AmountInput
import Views.Component.CompositionModal as CompositionModal
import Views.Component.Context as Context exposing (Context)
import Views.Component.DownArrow as DownArrow
import Views.Component.ProductionTable as ProductionTable
import Views.Component.RegionSelector as RegionSelector
import Views.FloatInput as FloatInput
import Views.Format as RichFormat
import Views.Icon as Icon
import Views.Transport as TransportView


type alias Config db msg =
    { componentConfig : Component.Config
    , context : Context
    , db : Component.DataContainer db
    , debug : Bool
    , detailed : List Index
    , docsUrl : Maybe String
    , explorerRoute : Maybe Route
    , floatInputState : Maybe FloatInput.State
    , impact : Definition
    , labels : Labels
    , lifeCycle : Result String LifeCycle
    , noOp : msg
    , openItemEditModal : TargetItem -> msg
    , openSelectAssemblyOperationModal : Autocomplete Process -> msg
    , openSelectConsumptionModal : Autocomplete Process -> msg
    , openSelectPackagingModal : Autocomplete Process -> msg
    , openSelectProcessModal : Category -> TargetItem -> Maybe Index -> Autocomplete Process -> msg
    , openSelectProductionItem : Autocomplete ProductionItem -> msg
    , productWeight : Maybe Mass
    , query : Query
    , removeAssemblyOperation : Index -> msg
    , removeConsumption : Index -> msg
    , removeElement : TargetElement -> msg
    , removeElementTransform : TargetElement -> Index -> msg
    , removeItem : Index -> msg
    , removePackaging : Index -> msg
    , sector : Sector
    , setDetailed : List Index -> msg
    , toggleTransportByAir : Split -> msg
    , toggleTransportCooling : Bool -> msg
    , unitMassLocked : Bool
    , updateAssemblyCountry : Maybe CountryCode.Code -> msg
    , updateConsumptionAmount : Index -> FloatInput.State -> msg
    , updateDistribution : Result String Process.Id -> msg
    , updateElementAmount : TargetElement -> FloatInput.State -> msg
    , updateElementMaterialCountry : TargetElement -> Maybe CountryCode.Code -> msg
    , updateElementTransformCountry : TargetElement -> Index -> Maybe CountryCode.Code -> msg
    , updateItemName : TargetItem -> String -> msg
    , updateItemQuantity : Index -> Quantity -> msg
    , updateItemUnitMass : Index -> FloatInput.State -> msg
    , updatePackagingAmount : Index -> FloatInput.State -> msg
    , updateRecyclable : Bool -> msg
    }


{-| Extract the requirements from the config

FIXME: maybe the config should use Requirements directly instead

-}
requirementsFromConfig : Config db msg -> Requirements db
requirementsFromConfig config =
    { config = config.componentConfig
    , db = config.db
    , sector = config.sector
    }


type alias Labels =
    { add : String
    , addElement : String
    , elementNoun : String
    , elementNounPlural : String
    , empty : String
    , itemLabelCaption : String
    , itemName : String
    , noun : String
    , nounPlural : String
    , productionHeading : String
    , search : String
    , select : String
    }


{-| Sectored label.

FIXME: we should make these configurable in components/config.json

-}
sectorLabels : Context -> Sector -> Labels
sectorLabels context sector =
    case context of
        Context.Generic ->
            case sector of
                Sector.Generic Sector.Apparel ->
                    { add = "Ajouter un composant"
                    , addElement = "Ajouter un matériau"
                    , elementNoun = "Matériau"
                    , elementNounPlural = "Matériaux"
                    , empty = "Aucun composant"
                    , itemLabelCaption = "Libellé du composant"
                    , itemName = "Nom du composant"
                    , noun = "Composant"
                    , nounPlural = "Composants"
                    , productionHeading = "Composition"
                    , search = "tapez ici le nom du composant pour le rechercher"
                    , select = "Sélectionnez un composant"
                    }

                Sector.Generic Sector.Food2 ->
                    { add = "Ajouter un ingrédient"
                    , addElement = "Ajouter un sous-ingrédient"
                    , elementNoun = "Sous-ingrédient"
                    , elementNounPlural = "Sous-ingrédients"
                    , empty = "Aucun ingrédient"
                    , itemLabelCaption = "Libellé de l'ingrédient"
                    , itemName = "Nom de l'ingrédient"
                    , noun = "Ingrédient"
                    , nounPlural = "Ingrédients"
                    , productionHeading = "Recette"
                    , search = "tapez ici le nom de l’ingrédient pour le rechercher"
                    , select = "Sélectionnez un ingrédient"
                    }

                Sector.Generic Sector.Furniture ->
                    { add = "Ajouter un matériau"
                    , addElement = "Ajouter un sous-matériau"
                    , elementNoun = "Sous-matériau"
                    , elementNounPlural = "Sous-matériaux"
                    , empty = "Aucun matériau"
                    , itemLabelCaption = "Libellé du matériau"
                    , itemName = "Nom du matériau"
                    , noun = "Matériau"
                    , nounPlural = "Matériaux"
                    , productionHeading = "Production des matériaux"
                    , search = "tapez ici le nom du matériau pour le rechercher"
                    , select = "Sélectionnez un matériau"
                    }

                _ ->
                    { add = "Ajouter un matériau"
                    , addElement = "Ajouter un sous-matériau"
                    , elementNoun = "Sous-matériau"
                    , elementNounPlural = "Sous-matériaux"
                    , empty = "Aucun matériau"
                    , itemLabelCaption = "Libellé du matériau"
                    , itemName = "Nom du matériau"
                    , noun = "Matériau"
                    , nounPlural = "Matériaux"
                    , productionHeading = "Production des matériaux"
                    , search = "tapez ici le nom du matériau pour le rechercher"
                    , select = "Sélectionnez un matériau"
                    }

        Context.TextileTrims ->
            -- Note: in Textile context, raw element handling is not available
            { add = "Ajouter un accessoire"
            , addElement = "Ajouter un élément"
            , elementNoun = "Élément"
            , elementNounPlural = "Éléments"
            , empty = "Aucun accessoire"
            , itemLabelCaption = "Libellé de l'accessoire"
            , itemName = "Nom de l'accessoire"
            , noun = "Accessoire"
            , nounPlural = "Accessoires"
            , productionHeading = "Accessoires"
            , search = "tapez ici le nom de l’accessoire pour le rechercher"
            , select = "Sélectionnez un accessoire"
            }


addPackagingButton : Config db msg -> Html msg
addPackagingButton ({ query } as config) =
    let
        availablePackagingProcesses =
            config.db.processes
                |> Process.listAvailableByCategory config.sector Category.Packaging
                |> List.filter
                    (\{ id } ->
                        query.packagings
                            |> List.map Component.getPackagingProcessId
                            |> List.member id
                            |> not
                    )

        autocompleteState =
            availablePackagingProcesses
                |> AutocompleteSelector.init Process.getDisplayName
    in
    button
        [ type_ "button"
        , class "btn btn-outline-primary w-100"
        , class "d-flex justify-content-center align-items-center"
        , class "gap-1 w-100"
        , onClick <| config.openSelectPackagingModal autocompleteState
        , disabled <| List.isEmpty availablePackagingProcesses
        ]
        [ Icon.plus
        , text "Ajouter un emballage"
        ]


viewDebug : Config db msg -> Query -> LifeCycle -> Html msg
viewDebug config query lifeCycle =
    div []
        [ details [ class "card-body py-2" ]
            [ summary [] [ text "Debug" ]
            , div [ class "row g-2" ]
                [ div [ class "col-6" ]
                    [ h5 [] [ text "Results" ]
                    , pre [ class "p-2 bg-light" ]
                        [ lifeCycle
                            |> Component.encodeLifeCycle (Just Definition.Ecs)
                            |> Encode.encode 2
                            |> text
                        ]
                    ]
                , div [ class "col-6" ]
                    [ h5 [] [ text "API response" ]
                    , pre [ class "p-2 bg-light" ]
                        [ lifeCycle
                            |> Component.encodeApiResponse config.db.definitions query
                            |> Encode.object
                            |> Encode.encode 2
                            |> text
                        ]
                    ]
                ]
            ]
        ]


editorView : Config db msg -> Html msg
editorView config =
    case config.lifeCycle of
        Err error ->
            error |> Alert.simpleError (Just "Erreur de chargement du calculateur")

        Ok lifeCycle ->
            lifeCycleView config lifeCycle


lifeCycleView : Config db msg -> LifeCycle -> Html msg
lifeCycleView ({ impact, query, sector } as config) lifeCycle =
    div [ class "d-flex flex-column" ]
        [ ProductionTable.view
            { context = config.context
            , detailed = config.detailed
            , docsUrl = config.docsUrl
            , documentationLink = documentationLink config "production"
            , explorerRoute = config.explorerRoute
            , finishedMass = lifeCycle.productMass
            , floatInputState = config.floatInputState
            , impact = config.impact
            , labels =
                { add = config.labels.add
                , empty = config.labels.empty
                , itemName = config.labels.itemName
                , productionHeading = config.labels.productionHeading
                }
            , noOp = config.noOp
            , openItemEditModal = config.openItemEditModal
            , openSelectProductionItem = config.openSelectProductionItem
            , productWeight = config.productWeight
            , query = config.query
            , removeItem = config.removeItem
            , requirements = requirementsFromConfig config
            , setDetailed = config.setDetailed
            , unitMassLocked = config.unitMassLocked
            , updateItemQuantity = config.updateItemQuantity
            , updateItemUnitMass = config.updateItemUnitMass
            }
            lifeCycle.production
        , if Sector.isGeneric sector && not (List.isEmpty query.items) then
            div []
                [ DownArrow.view
                    [ div [ class "d-flex justify-content-end align-items-center gap-1" ]
                        [ text "Transport", span [] [ Icon.package, Icon.forkWay, Icon.package ] ]
                    ]
                    [ div [ class "d-flex gap-2" ]
                        [ lifeCycle.transports.toAssembly.impacts
                            |> RichFormat.impact impact
                        , smallDocumentationLink config "transport"
                        ]
                    ]
                , assemblyView config lifeCycle
                ]

          else
            text ""
        , if config.context == Context.Generic && not (List.isEmpty query.items) then
            genericContextStagesView config lifeCycle

          else
            text ""
        , if config.debug then
            viewDebug config query lifeCycle

          else
            text ""
        ]


documentationLink : Config db msg -> String -> Html msg
documentationLink { componentConfig, sector } section =
    case Component.getDocLink componentConfig sector section of
        Just docUrl ->
            Button.docsPillLink
                [ class "bg-secondary"
                , style "height" "24px"
                , href docUrl
                , Attr.title "Documentation"
                , target "_blank"
                ]
                [ Icon.question ]

        Nothing ->
            text ""


smallDocumentationLink : Config db msg -> String -> Html msg
smallDocumentationLink { componentConfig, sector } section =
    case Component.getDocLink componentConfig sector section of
        Just docUrl ->
            Button.smallPillLink
                [ class "text-muted"
                , href docUrl
                , Attr.title "Documentation"
                , target "_blank"
                ]
                [ Icon.question ]

        Nothing ->
            text ""


packagingView : Config db msg -> LifeCycle -> Html msg
packagingView ({ query } as config) lifeCycle =
    div [ class "card shadow-sm" ]
        [ div [ class "card-header d-flex align-items-center justify-content-between gap-2" ]
            [ h2 [ class "h5 mb-0" ]
                [ text "Emballage" ]
            , div [ class "d-flex flex-fill justify-content-end align-items-center gap-2" ]
                [ lifeCycle.packaging
                    |> ImpactSet.sumImpacts
                    |> RichFormat.impact config.impact
                ]
            , documentationLink config "packaging"
            ]
        , query.packagings
            |> quantifiedProcessList config
                lifeCycle
                { deletionLabel = "Supprimer cet emballage"
                , emptyListLabel = "Aucun emballage"
                , expandFn = Component.expandPackagings
                , idPrefix = "packaging"
                , impactsList = lifeCycle.packaging
                , removeFn = config.removePackaging
                , updateAmount = config.updatePackagingAmount
                }
        , addPackagingButton config
        ]


{-| A generic view config to render a list of QuantifiedProcess, with update
and removal inputs, as well as detailed impacts.
-}
type alias QuantifiedProcessListConfig quantified msg =
    { deletionLabel : String
    , emptyListLabel : String
    , expandFn : List Process -> List quantified -> Result String (List ExpandedQuantifiedProcess)
    , idPrefix : String
    , impactsList : List Impacts
    , removeFn : Index -> msg
    , updateAmount : Index -> FloatInput.State -> msg
    }


quantifiedProcessList : Config db msg -> LifeCycle -> QuantifiedProcessListConfig quantified msg -> List quantified -> Html msg
quantifiedProcessList { db, floatInputState, impact, noOp } lifeCycle listConfig quantifiedProcesses =
    if List.isEmpty quantifiedProcesses then
        div [ class "card-body" ]
            [ text listConfig.emptyListLabel ]

    else
        div [ class "QuantifiedProcessList table-responsive table-scroll position-relative" ]
            [ table [ class "table table-hover mb-0" ]
                [ case quantifiedProcesses |> listConfig.expandFn db.processes of
                    Err error ->
                        Alert.simpleError Nothing error

                    Ok expanded ->
                        expanded
                            |> List.indexedMap
                                (\index { amount, process } ->
                                    tr []
                                        [ td [ class "ps-3 align-middle text-nowrap", style "min-width" "160px" ]
                                            [ amount
                                                |> Component.useProcessAmount lifeCycle process
                                                |> AmountInput.view
                                                    { id = listConfig.idPrefix ++ "-" ++ String.fromInt index
                                                    , label = "Quantité"
                                                    , noOp = noOp
                                                    , onInput = listConfig.updateAmount index
                                                    , state = floatInputState
                                                    , unit = process.unit
                                                    , writeAccess =
                                                        if List.member Category.ProductMassDependent process.categories then
                                                            FloatInput.ReadOnly "Cette quantité n’est pas modifiable"

                                                        else
                                                            FloatInput.Writeable
                                                    }
                                            ]
                                        , td
                                            [ class "align-middle text-truncate w-66 cursor-help "
                                            , style "max-width" "0"
                                            , [ Process.getDisplayName process
                                              , Process.getTechnicalName process
                                              ]
                                                |> String.join "\n"
                                                |> title
                                            ]
                                            [ text <| Process.getDisplayName process ]
                                        , td [ class "align-middle text-end text-nowrap" ]
                                            [ listConfig.impactsList
                                                |> LE.getAt index
                                                |> Maybe.withDefault ImpactSet.empty
                                                |> RichFormat.impact impact
                                            ]
                                        , td [ class "align-middle pe-3 pt-2" ]
                                            [ button
                                                [ type_ "button"
                                                , class "btn btn-sm btn-outline-secondary"
                                                , title listConfig.deletionLabel
                                                , onClick (listConfig.removeFn index)
                                                ]
                                                [ Icon.trash ]
                                            ]
                                        ]
                                )
                            |> tbody []
                ]
            ]


genericContextStagesView : Config db msg -> LifeCycle -> Html msg
genericContextStagesView config lifeCycle =
    div []
        [ noTransportView
        , packagingView config lifeCycle
        , lifeCycle.transports.toDistribution
            |> transportToDistributionView config lifeCycle.productMass
        , distributionView config lifeCycle
        , noTransportView
        , useStageView config lifeCycle
        , noTransportView
        , endOfLifeView config lifeCycle
        ]


transportToDistributionView : Config db msg -> Mass -> Transport -> Html msg
transportToDistributionView ({ componentConfig, impact, sector } as config) mass transport =
    let
        -- if no plane transport process is available in current sector, disable
        airTransportAvailable =
            componentConfig.transports.modeProcesses.plane.sectors
                |> List.member sector

        -- transport cooling is only available when both boat and lorry cooled transport
        -- processes are available in current sector
        transportCoolingAvailable =
            List.all (\{ sectors } -> List.member sector sectors)
                [ componentConfig.transports.modeProcesses.boatCooling
                , componentConfig.transports.modeProcesses.lorryCooling
                ]
    in
    DownArrow.view
        [ div [ class "d-flex justify-content-end align-items-center gap-2" ]
            [ text "Transport"
            , Icon.package
            , RichFormat.kilograms mass
            , if transportCoolingAvailable then
                cooledTransportToggler config

              else
                text ""
            , if airTransportAvailable then
                airTransportToggler config

              else
                text ""
            ]
        ]
        [ div [ class "d-flex align-items-center gap-2" ]
            [ transport
                |> TransportView.viewDetails
                    { airTransportLabel = Just "avion"
                    , fullWidth = True
                    , hideNoLength = True
                    , onlyIcons = False
                    , roadTransportLabel = Nothing
                    , seaTransportLabel = Nothing
                    }
                |> div [ class "d-flex gap-2" ]
            , transport.impacts
                |> RichFormat.impact impact
            , smallDocumentationLink config "transport"
            ]
        ]


togglerView : { checked : Bool, id : String, label : String, onCheck : Bool -> msg } -> Html msg
togglerView { checked, id, label, onCheck } =
    div [ class "d-flex justify-content-end align-items-center gap-2" ]
        [ input
            [ type_ "checkbox"
            , class "form-check-input"
            , Attr.id id
            , Attr.checked checked
            , Events.onCheck onCheck
            ]
            []
        , Html.label [ class "form-check-label", for id ]
            [ text label ]
        ]


airTransportToggler : Config db msg -> Html msg
airTransportToggler ({ query } as config) =
    togglerView
        { checked = query.transportOptions.byAir == Split.full
        , id = "transportByAirSwitch"
        , label = "par avion"
        , onCheck = Split.fromBool >> config.toggleTransportByAir
        }


cooledTransportToggler : Config db msg -> Html msg
cooledTransportToggler ({ query } as config) =
    togglerView
        { checked = query |> Component.getTransportCooling (requirementsFromConfig config)
        , id = "transportCoolingSwitch"
        , label = "réfrigéré"
        , onCheck = config.toggleTransportCooling
        }


noTransportView : Html msg
noTransportView =
    DownArrow.view [] []


itemEditorView : Config db msg -> TargetItem -> Html msg
itemEditorView config targetItem =
    case config.lifeCycle of
        Err error ->
            Alert.simpleError (Just "Erreur") error

        Ok lifeCycle ->
            CompositionModal.view
                { floatInputState = config.floatInputState
                , impact = config.impact
                , labels =
                    { addElement = config.labels.addElement
                    , elementNoun = config.labels.elementNoun
                    , elementNounPlural = config.labels.elementNounPlural
                    , itemLabelCaption = config.labels.itemLabelCaption
                    , itemName = config.labels.itemName
                    }
                , lifeCycle = lifeCycle
                , noOp = config.noOp
                , openSelectProcessModal = config.openSelectProcessModal
                , query = config.query
                , removeElement = config.removeElement
                , removeElementTransform = config.removeElementTransform
                , requirements = requirementsFromConfig config
                , updateElementAmount = config.updateElementAmount
                , updateElementMaterialCountry = config.updateElementMaterialCountry
                , updateElementTransformCountry = config.updateElementTransformCountry
                , updateItemName = config.updateItemName
                }
                targetItem


assemblyView : Config db msg -> LifeCycle -> Html msg
assemblyView ({ db, impact, query, sector } as config) lifeCycle =
    div [ class "card shadow-sm" ]
        [ div [ class "card-header d-flex align-items-center justify-content-between gap-2" ]
            [ h2 [ class "h5 mb-0" ]
                [ text "Assemblage" ]
            , div [ class "d-flex flex-fill justify-content-end align-items-center gap-2" ]
                [ lifeCycle.assembly
                    |> Component.extractImpacts
                    |> RichFormat.impact impact
                ]
            , documentationLink config "assembly"
            ]
        , div [ class "card-body d-flex flex-column gap-3 p-0" ]
            [ div [ class "d-flex align-items-center gap-2 px-3 pt-3" ]
                [ label [ for "assembly-country" ] [ text "Pays d’assemblage" ]
                , RegionSelector.view
                    { attrs = []
                    , classes = "w-33"
                    , countries = db.countries
                    , disabled = False
                    , domId = "assembly-country"
                    , emptyLabel = "Inconnu"
                    , hideLabel = True
                    , label = Nothing
                    , sector = sector
                    , select = config.updateAssemblyCountry
                    , selected = query.assembly.country
                    , showCode = False
                    }
                ]
            , case
                query
                    |> Component.getAssemblyOperations (requirementsFromConfig config)
                    |> Component.expandAssembly db.processes
              of
                Err error ->
                    div [ class "px-3 pb-3" ] [ error |> Alert.simpleError (Just "Erreur") ]

                Ok expandedOperations ->
                    if List.isEmpty expandedOperations then
                        div [ class "px-3 pb-3 text-muted" ] [ text "Aucun procédé d’assemblage" ]

                    else
                        table [ class "table table-sm mb-0 border-top" ]
                            [ thead []
                                [ tr [ class "fs-7 text-muted bg-light" ]
                                    [ th [ class "bg-light ps-3 align-middle", Attr.scope "col" ] [ text "Opération" ]
                                    , th [ class "bg-light align-middle text-end", Attr.scope "col" ]
                                        [ span
                                            [ class "d-inline-flex align-items-center gap-1 cursor-help"
                                            , title "Les pertes à l'assemblage sont incluses dans vos matériaux, hors accessoires."
                                            ]
                                            [ text "Pertes"
                                            , Icon.info
                                            ]
                                        ]
                                    , th [ class "bg-light align-middle text-end", Attr.scope "col" ] [ text "Masse" ]
                                    , th [ class "bg-light align-middle text-end", Attr.scope "col" ] [ text "Impact" ]
                                    , th [ class "bg-light align-middle", Attr.scope "col" ] []
                                    ]
                                ]
                            , tbody []
                                (expandedOperations
                                    |> List.indexedMap
                                        (\index process ->
                                            let
                                                operationResult =
                                                    lifeCycle.assembly
                                                        |> Component.extractItems
                                                        |> LE.getAt index
                                                        |> Maybe.withDefault Component.emptyResults
                                            in
                                            tr []
                                                [ td [ class "ps-3 align-middle w-100" ]
                                                    [ text <| Process.getDisplayName process ]
                                                , td [ class "align-middle text-end text-nowrap" ]
                                                    [ RichFormat.qtyVariationRatioAsWastePercent process.qtyVariationRatio
                                                    ]
                                                , td [ class "align-middle text-end text-nowrap" ]
                                                    [ operationResult
                                                        |> Component.extractMass
                                                        |> RichFormat.kilograms
                                                    ]
                                                , td [ class "align-middle text-end text-nowrap" ]
                                                    [ operationResult
                                                        |> Component.extractImpacts
                                                        |> RichFormat.impact impact
                                                    ]
                                                , td [ class "align-middle pe-3 text-end" ]
                                                    [ button
                                                        [ type_ "button"
                                                        , class "btn btn-sm btn-outline-secondary"
                                                        , title "Supprimer ce procédé d’assemblage"
                                                        , onClick (config.removeAssemblyOperation index)
                                                        ]
                                                        [ Icon.trash ]
                                                    ]
                                                ]
                                        )
                                )
                            ]
            , addAssemblyOperationButton config
            ]
        ]


addAssemblyOperationButton : Config db msg -> Html msg
addAssemblyOperationButton ({ openSelectAssemblyOperationModal, query } as config) =
    let
        availableProcesses =
            config.db.processes
                |> Process.listAvailableByCategory config.sector Category.Assembly
                |> List.filter
                    (\{ id } ->
                        -- prevent adding the same operation twice
                        query
                            |> Component.getAssemblyOperations (requirementsFromConfig config)
                            |> List.member id
                            |> not
                    )

        autocompleteState =
            availableProcesses
                |> AutocompleteSelector.init Process.getDisplayName
    in
    button
        [ type_ "button"
        , class "btn btn-outline-primary w-100 rounded-0 gap-1"
        , class "d-flex justify-content-center align-items-center"
        , disabled <| List.isEmpty availableProcesses
        , onClick <| openSelectAssemblyOperationModal autocompleteState
        ]
        [ Icon.plus
        , text "Ajouter un procédé d’assemblage"
        ]


distributionView : Config db msg -> LifeCycle -> Html msg
distributionView ({ componentConfig, db, impact, query, sector, updateDistribution } as config) lifeCycle =
    div [ class "card shadow-sm" ]
        [ div [ class "card-header d-flex align-items-center justify-content-between gap-2" ]
            [ h2 [ class "h5 mb-0" ]
                [ text "Distribution" ]
            , div [ class "d-flex flex-fill justify-content-end align-items-center gap-2" ]
                [ lifeCycle.distribution.impacts
                    |> RichFormat.impact impact
                ]
            , documentationLink config "distribution"
            ]
        , [ div [ class "d-flex align-items-center gap-1" ]
                [ Icon.lock, text "France" ]
                |> Just
          , div [ class "d-flex align-items-center w-33 justify-content-end gap-1" ]
                [ Icon.package
                , lifeCycle.distribution.volume
                    |> RichFormat.cubicMeters
                ]
                |> Just
          , -- only render distribution process selector if any is available
            case Component.getAvailableDistributionProcesses db sector of
                [] ->
                    Nothing

                distributionProcesses ->
                    let
                        distribution =
                            query
                                |> Component.getDistributionProcessId
                                    { config = componentConfig, db = db, sector = sector }
                    in
                    distributionProcesses
                        |> List.map
                            (\process ->
                                option
                                    [ value (Process.idToString process.id)
                                    , selected (distribution == Just process.id)
                                    ]
                                    [ text (Process.getDisplayName process) ]
                            )
                        |> select
                            [ class "form-select w-50"
                            , onInput (Process.idFromString >> updateDistribution)
                            ]
                        |> Just
          ]
            |> List.filterMap identity
            |> div [ class "card-body d-flex justify-content-between align-items-center gap-2" ]
        ]


useStageView : Config db msg -> LifeCycle -> Html msg
useStageView ({ impact, query } as config) lifeCycle =
    div [ class "card shadow-sm" ]
        [ div [ class "card-header d-flex align-items-center justify-content-between gap-2" ]
            [ h2 [ class "h5 mb-0" ]
                [ text "Utilisation" ]
            , div [ class "d-flex flex-fill justify-content-end align-items-center gap-2" ]
                [ lifeCycle.use
                    |> ImpactSet.sumImpacts
                    |> RichFormat.impact impact
                ]
            , documentationLink config "use"
            ]
        , div [ class "d-flex flex-column p-0" ]
            [ query
                |> Component.getConsumptions (requirementsFromConfig config)
                |> quantifiedProcessList config
                    lifeCycle
                    { deletionLabel = "Supprimer cette consommation"
                    , emptyListLabel = "Aucune consommation"
                    , expandFn = Component.expandConsumptions
                    , idPrefix = "consumption"
                    , impactsList = lifeCycle.use
                    , removeFn = config.removeConsumption
                    , updateAmount = config.updateConsumptionAmount
                    }
            , addConsumptionButton config
            ]
        ]


addConsumptionButton : Config db msg -> Html msg
addConsumptionButton ({ openSelectConsumptionModal, query } as config) =
    let
        availableProcesses =
            config.db.processes
                |> Process.listAvailableByCategory config.sector Category.Use
                |> List.filter
                    (\{ id } ->
                        query
                            |> Component.getConsumptions (requirementsFromConfig config)
                            |> List.map .processId
                            |> List.member id
                            |> not
                    )

        autocompleteState =
            availableProcesses
                |> AutocompleteSelector.init Process.getDisplayName
    in
    button
        [ type_ "button"
        , class "btn btn-outline-primary w-100"
        , class "d-flex justify-content-center align-items-center"
        , class "gap-1 w-100"
        , disabled <| List.isEmpty availableProcesses
        , onClick <| openSelectConsumptionModal autocompleteState
        ]
        [ Icon.plus
        , text "Ajouter une consommation"
        ]


endOfLifeView : Config db msg -> LifeCycle -> Html msg
endOfLifeView ({ componentConfig, query, sector, updateRecyclable } as config) lifeCycle =
    div [ class "card shadow-sm" ]
        [ div [ class "card-header d-flex align-items-center justify-content-between gap-2" ]
            [ div [ class "IngredientPlaneOrBoatSelector" ]
                [ div [ class "mb-0 d-flex" ]
                    [ div [ class "h5" ] [ text "Fin de vie" ]
                    ]
                ]
            , div [ class "d-flex flex-fill align-items-center justify-content-center" ]
                [ span [ class "pe-3" ] [ text "Ce produit est-il recyclable\u{00A0}?" ]
                , div [ class "form-check form-check-inline" ]
                    [ input
                        [ type_ "radio"
                        , class "form-check-input"
                        , name "recyclable"
                        , id "recyclable-yes"
                        , onClick <| updateRecyclable True
                        , checked query.recyclable
                        ]
                        []
                    , label [ class "form-check-label", for "recyclable-yes" ]
                        [ text "Oui" ]
                    ]
                , div [ class "form-check form-check-inline" ]
                    [ input
                        [ type_ "radio"
                        , class "form-check-input"
                        , name "recyclable"
                        , id "recyclable-no"
                        , onClick <| updateRecyclable False
                        , checked <| not query.recyclable
                        ]
                        []
                    , label [ class "form-check-label", for "recyclable-no" ]
                        [ text "Non" ]
                    ]
                ]
            , lifeCycle.endOfLife
                |> RichFormat.impact config.impact
            , documentationLink config "eol"
            ]
        , div [ class "card-body table-responsive p-0" ]
            [ if config.componentConfig.endOfLife |> Config.sectorEnabled sector then
                div []
                    [ table [ class "table mb-0 fs-7" ]
                        [ thead []
                            [ tr []
                                [ th [ class "text-end" ] [ text "Matière" ]
                                , th [ class "text-end" ] [ text "Masse" ]
                                , th [ class "text-end" ] [ text "Recyclage" ]
                                , th [ class "text-end" ] [ text "Incinération" ]
                                , th [ class "text-end" ] [ text "Enfouissement" ]
                                , th [ class "text-end pe-3" ] [ text "Impact" ]
                                ]
                            ]
                        , Component.getEndOfLifeDetailedImpacts
                            { config = componentConfig
                            , db = config.db
                            , sector = config.sector
                            }
                            query.recyclable
                            lifeCycle
                            |> AnyDict.toList
                            |> List.sortBy (Tuple.first >> Category.materialTypeToLabel)
                            |> List.concatMap (endOfLifeMaterialRow config)
                            |> tbody []
                        ]
                    ]

              else
                div [ class "card-body d-flex align-items-center justify-content-start gap-2" ]
                    [ Icon.info
                    , text <| "Fin de vie non disponible pour le périmètre " ++ Sector.toLabel config.sector
                    ]
            ]
        ]


endOfLifeMaterialRow : Config db msg -> ( Category.Material, EndOfLifeMaterialImpacts ) -> List (Html msg)
endOfLifeMaterialRow ({ componentConfig, query, sector } as config) ( materialType, { collected, nonCollected } ) =
    let
        collectionShare =
            sector |> Component.getEndOfLifeSectorCollectionRate componentConfig query.recyclable

        nonCollectionShare =
            Split.complement collectionShare

        formatShareImpacts isRecycling { impacts, process, split } =
            if split == Split.zero then
                text "-"

            else
                let
                    impact =
                        impacts |> ImpactSet.getImpact config.impact.trigram

                    formatted =
                        impacts |> RichFormat.impact config.impact
                in
                div []
                    [ if isRecycling && Impact.toFloat impact == 0 then
                        span [ class "cursor-help", title "Le recyclage est ici considéré sans impact" ]
                            [ formatted, text "*" ]

                      else
                        case process of
                            Just process_ ->
                                span [ class "cursor-help", title <| Process.getTechnicalName process_ ]
                                    [ formatted ]

                            Nothing ->
                                formatted
                    , small []
                        [ text "\u{00A0}(", split |> RichFormat.splitAsPercentage 0, text ")" ]
                    ]
    in
    [ tr [ class "table-active" ]
        [ th [ class "text-end" ] [ text <| Category.materialTypeToLabel materialType ]
        , td [ class "text-end", colspan 4 ] []
        , td [ class "text-end pe-3 fw-bold" ]
            [ [ collected |> Tuple.second |> .recycling |> .impacts
              , collected |> Tuple.second |> .incinerating |> .impacts
              , collected |> Tuple.second |> .landfilling |> .impacts
              , nonCollected |> Tuple.second |> .recycling |> .impacts
              , nonCollected |> Tuple.second |> .incinerating |> .impacts
              , nonCollected |> Tuple.second |> .landfilling |> .impacts
              ]
                |> ImpactSet.sumImpacts
                |> RichFormat.impact config.impact
            ]
        ]
    , tr []
        [ td [ class "text-end" ] [ text "Collecté à ", RichFormat.splitAsPercentage 0 collectionShare ]
        , td [ class "text-end" ] [ collected |> Tuple.first |> RichFormat.kilograms ]
        , td [ class "text-end" ] [ collected |> Tuple.second |> .recycling |> formatShareImpacts True ]
        , td [ class "text-end" ] [ collected |> Tuple.second |> .incinerating |> formatShareImpacts False ]
        , td [ class "text-end" ] [ collected |> Tuple.second |> .landfilling |> formatShareImpacts False ]
        , td [ class "text-end pe-3" ]
            [ [ collected |> Tuple.second |> .recycling |> .impacts
              , collected |> Tuple.second |> .incinerating |> .impacts
              , collected |> Tuple.second |> .landfilling |> .impacts
              ]
                |> ImpactSet.sumImpacts
                |> RichFormat.impact config.impact
            ]
        ]
    , tr []
        [ td [ class "text-end" ] [ text "Non-collecté à ", RichFormat.splitAsPercentage 0 nonCollectionShare ]
        , td [ class "text-end" ] [ nonCollected |> Tuple.first |> RichFormat.kilograms ]
        , td [ class "text-end" ] [ nonCollected |> Tuple.second |> .recycling |> formatShareImpacts True ]
        , td [ class "text-end" ] [ nonCollected |> Tuple.second |> .incinerating |> formatShareImpacts False ]
        , td [ class "text-end" ] [ nonCollected |> Tuple.second |> .landfilling |> formatShareImpacts False ]
        , td [ class "text-end pe-3" ]
            [ [ nonCollected |> Tuple.second |> .recycling |> .impacts
              , nonCollected |> Tuple.second |> .incinerating |> .impacts
              , nonCollected |> Tuple.second |> .landfilling |> .impacts
              ]
                |> ImpactSet.sumImpacts
                |> RichFormat.impact config.impact
            ]
        ]
    ]


type alias ProductCategorySelector msg =
    { onSelect : Maybe ProductCategory.Id -> msg
    , products : List ProductCategory
    , query : Query
    , sector : Sector.GenericSector
    }


productCategorySelectorView : ProductCategorySelector msg -> Html msg
productCategorySelectorView { onSelect, products, query, sector } =
    let
        sectoredProducts =
            products
                |> ProductCategory.findBySector sector
                |> List.sortBy .label
    in
    if List.isEmpty sectoredProducts || List.isEmpty query.items then
        text ""

    else
        div [ class "row align-items-center gx-2 gy-0 g-md-2 mt-2" ]
            [ div [ class "SimulatorFiedlLabel col-12 col-md-auto d-flex justify-content-md-end" ]
                [ label
                    [ Attr.for "product-category"
                    , class "col-form-label w-auto text-start fw-bold mb-1 mb-md-0"
                    ]
                    [ text "Catégorie de produit" ]
                ]
            , div [ class "col-12 col-md min-w-0" ]
                [ select
                    [ Attr.id "product-category"
                    , class "form-select"
                    , onInput <|
                        \str ->
                            if String.isEmpty str then
                                onSelect Nothing

                            else
                                ProductCategory.idFromString str
                                    |> Result.map (Just >> onSelect)
                                    |> Result.withDefault (onSelect Nothing)
                    ]
                    (option [ value "", selected (query.product == Nothing) ]
                        [ text "Autres" ]
                        :: List.map
                            (\product ->
                                option
                                    [ value (ProductCategory.idToString product.id)
                                    , selected (query.product == Just product.id)
                                    ]
                                    [ text product.label ]
                            )
                            sectoredProducts
                    )
                ]
            ]
