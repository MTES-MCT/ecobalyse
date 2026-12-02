module Views.ImpactTabs exposing
    ( Config
    , Tab(..)
    , createConfig
    , forFood
    , forGeneric
    , forTextile
    , tabToString
    , view
    )

import Data.Complement as Complement
import Data.Food.Recipe as Recipe
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Results as Results
import Data.Impact as Impact
import Data.Impact.Definition as Definition exposing (Definition, Definitions)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Scoring as Scoring exposing (Scoring)
import Data.Session as Session exposing (Session)
import Data.Stages as Stages
import Data.Textile.Simulator as TextileSimulator exposing (Simulator)
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (..)
import Route
import Views.CardTabs as CardTabs
import Views.StagesBorder as StagesBorder
import Views.Table as Table


type Tab
    = DetailedImpactsTab
    | StagesImpactsTab
    | SubscoresTab


type alias Config msg =
    { activeImpactsTab : Tab
    , complementsImpact : Complement.ComplementsImpacts
    , impactDefinition : Definition
    , onStageClick : String -> msg
    , scoring : Scoring
    , session : Session
    , stagesImpacts : ImpactSet.StagesImpacts
    , switchImpactsTab : Tab -> msg
    , total : Impacts
    }


detailedAccessNotice : Session -> String -> Html msg
detailedAccessNotice session notice =
    div [ class "card-body fs-7" ]
        [ p [ class "text-muted" ]
            [ text notice ]
        , p [ class "fw-bold" ]
            [ text "Comment y accéder\u{00A0}?" ]
        , ol [ class "ps-3" ]
            [ li [] [ text "S’identifier ou se créer un compte." ]
            , li [] [ text "Depuis votre compte, accepter les conditions d’utilisation des données Base empreinte et Ecoinvent." ]
            , li [] [ text "Revenir sur votre simulation en étant connecté et avec les conditions d’utilisation acceptées." ]
            ]
        , div [ class "text-center" ]
            [ if Session.isAuthenticated session then
                a [ class "btn btn-sm btn-outline-primary", Route.href Route.Auth ] [ text "Accéder à mon compte" ]

              else
                a [ class "btn btn-sm btn-outline-primary", Route.href Route.AuthSignup ] [ text "Créer un compte" ]
            ]
        ]


visibleTabs : Definition -> List Tab
visibleTabs impactDefinition =
    if impactDefinition.trigram == Definition.Ecs then
        [ StagesImpactsTab
        , SubscoresTab
        , DetailedImpactsTab
        ]

    else
        [ StagesImpactsTab ]


view : Definitions -> Config msg -> Html msg
view definitions { activeImpactsTab, complementsImpact, impactDefinition, onStageClick, scoring, session, stagesImpacts, switchImpactsTab, total } =
    CardTabs.view
        { attrs = []
        , content =
            [ case ( activeImpactsTab, Session.hasAccessToDetailedImpacts session ) of
                ( DetailedImpactsTab, True ) ->
                    total
                        |> ImpactSet.getAggregatedScoreData definitions .ecoscoreData
                        |> List.map (\{ name, value } -> { entryAttributes = [], name = name, value = value })
                        |> (++)
                            [ -- Food ecosystemic services
                              { entryAttributes = []
                              , name = "Services écosystémiques"
                              , value = Impact.toFloat (Complement.sumEcosystemicImpacts complementsImpact)
                              }

                            -- Textile complements
                            , { entryAttributes = []
                              , name = "Complément " ++ String.toLower Complement.labels.outOfEuropeEOL
                              , value =
                                    complementsImpact.outOfEuropeEOL
                                        |> Maybe.withDefault Impact.none
                                        |> Impact.toFloat
                              }
                            , { entryAttributes = []
                              , name = "Complément " ++ String.toLower Complement.labels.microfibers
                              , value =
                                    complementsImpact.microfibers
                                        |> Maybe.withDefault Impact.none
                                        |> Impact.toFloat
                              }
                            , { entryAttributes = []
                              , name = "Complément " ++ String.toLower Complement.labels.forest
                              , value =
                                    complementsImpact.forest
                                        |> Maybe.withDefault Impact.none
                                        |> Impact.toFloat
                              }
                            ]
                        |> List.sortBy .value
                        |> List.reverse
                        |> Table.percentageTable impactDefinition

                ( DetailedImpactsTab, False ) ->
                    detailedAccessNotice session "Les impacts détaillés ne sont pas accessibles."

                ( StagesImpactsTab, _ ) ->
                    [ { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.trims
                            , onClick <| onStageClick "trims-stage"
                            ]
                      , name = "Accessoires"
                      , value = stagesImpacts.trims
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.materials
                            , onClick <| onStageClick "materials-stage"
                            ]
                      , name = "Matières premières"
                      , value = stagesImpacts.materials
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.transform
                            , onClick <| onStageClick "transform-stage"
                            ]
                      , name = "Transformation"
                      , value = stagesImpacts.transform
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.assembly
                            , onClick <| onStageClick "assembly-stage"
                            ]
                      , name = "Assemblage"
                      , value = stagesImpacts.assembly
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.packaging
                            , onClick <| onStageClick "packaging-stage"
                            ]
                      , name = "Emballage"
                      , value = stagesImpacts.packaging
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.transports
                            , onClick <| onStageClick "transport-stage"
                            ]
                      , name = "Transports"
                      , value = stagesImpacts.transports
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.distribution
                            , onClick <| onStageClick "distribution-stage"
                            ]
                      , name = "Distribution"
                      , value = stagesImpacts.distribution
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.usage
                            , onClick <| onStageClick "usage-stage"
                            ]
                      , name = "Utilisation"
                      , value = stagesImpacts.usage
                      }
                    , { entryAttributes =
                            [ StagesBorder.style ImpactSet.stagesColors.endOfLife
                            , onClick <| onStageClick "end-of-life-stage"
                            ]
                      , name = "Fin de vie"
                      , value = stagesImpacts.endOfLife
                      }
                    ]
                        |> List.map
                            (\{ entryAttributes, name, value } ->
                                { entryAttributes = style "cursor" "pointer" :: entryAttributes
                                , name = name
                                , value =
                                    value
                                        |> Maybe.map Impact.toFloat
                                        |> Maybe.withDefault 0
                                }
                            )
                        |> Table.percentageTable impactDefinition

                ( SubscoresTab, True ) ->
                    Table.percentageTable impactDefinition
                        [ { entryAttributes = [], name = "Climat", value = Impact.toFloat scoring.climate }
                        , { entryAttributes = [], name = "Biodiversité", value = Impact.toFloat scoring.biodiversity }
                        , { entryAttributes = [], name = "Santé environnementale", value = Impact.toFloat scoring.health }
                        , { entryAttributes = [], name = "Ressource", value = Impact.toFloat scoring.resources }
                        , { entryAttributes = []
                          , name = "Compléments"
                          , value = Impact.toFloat scoring.complements
                          }
                        ]

                ( SubscoresTab, False ) ->
                    detailedAccessNotice session "Les sous-scores ne sont pas accessibles."
            ]
        , tabs =
            visibleTabs impactDefinition
                |> List.map
                    (\tab ->
                        { active = activeImpactsTab == tab
                        , label = text <| tabToString tab
                        , onTabClick = switchImpactsTab tab
                        }
                    )
        }


createConfig : Session -> Definition -> Tab -> (String -> msg) -> (Tab -> msg) -> Config msg
createConfig session impactDefinition activeImpactsTab onStageClick switchImpactsTab =
    { activeImpactsTab = activeImpactsTab
    , complementsImpact = Complement.noComplementsImpacts
    , impactDefinition = impactDefinition
    , onStageClick = onStageClick
    , scoring = Scoring.empty
    , session = session
    , stagesImpacts = ImpactSet.noStagesImpacts
    , switchImpactsTab = switchImpactsTab
    , total = ImpactSet.empty
    }


forFood : Recipe.Results -> Config msg -> Config msg
forFood results config =
    { config
        | complementsImpact = results.recipe.totalComplementsImpact
        , scoring = results.scoring
        , stagesImpacts = Recipe.toStagesImpacts config.impactDefinition.trigram results
        , total = results.total
    }


forGeneric : Definitions -> LifeCycle -> Config msg -> Config msg
forGeneric definitions lifeCycle config =
    { config
        | complementsImpact =
            lifeCycle.production
                |> Results.extractComplementsImpacts
                |> Complement.mapComplements (Maybe.map (ImpactSet.getImpact config.impactDefinition.trigram))
        , scoring = LifeCycle.computeScoring definitions lifeCycle
        , stagesImpacts =
            lifeCycle
                |> LifeCycle.stagesImpacts
                |> Stages.map (Maybe.map (ImpactSet.getImpact config.impactDefinition.trigram))
        , total = LifeCycle.sumLifeCycleImpacts lifeCycle
    }


forTextile : Definitions -> Simulator -> Config msg -> Config msg
forTextile definitions simulator config =
    let
        totalImpactsWithoutComplements =
            TextileSimulator.getTotalImpactsWithoutComplements simulator
    in
    { config
        | complementsImpact = simulator.complementsImpacts
        , scoring =
            totalImpactsWithoutComplements
                |> Scoring.compute definitions (Complement.getTotalComplementsImpacts simulator.complementsImpacts)
        , stagesImpacts =
            simulator
                |> TextileSimulator.toStagesImpacts config.impactDefinition.trigram
        , total = totalImpactsWithoutComplements
    }


tabToString : Tab -> String
tabToString tab =
    case tab of
        DetailedImpactsTab ->
            "Impacts"

        StagesImpactsTab ->
            "Étapes"

        SubscoresTab ->
            "Sous-scores"
