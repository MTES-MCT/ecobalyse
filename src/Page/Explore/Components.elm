module Page.Explore.Components exposing (table)

import Data.Dataset as Dataset
import Data.Generic.Amount as Amount
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.LifeCycle as LifeCycle
import Data.Generic.Query as Query
import Data.Generic.Results as Results
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Process as Process
import Data.Sector exposing (Sector)
import Data.Session exposing (Session)
import Data.Text as Text
import Html exposing (..)
import Html.Attributes exposing (..)
import Page.Explore.Table as Table exposing (Table)
import Route
import Views.Alert as Alert
import Views.Format as RichFormat


table : Session -> { detailed : Bool, sector : Sector } -> Table Component.Component String msg
table ({ db } as session) { sector } =
    { filename = "components"
    , toId = .id >> Maybe.map Component.idToString >> Maybe.withDefault ""
    , toRoute = .id >> Dataset.Components sector >> Route.Explore sector
    , toSearchableText = Component.toSearchableString db >> Text.toSearchable
    , facets = []
    , legend = []
    , columns =
        [ { label = "Identifiant"
          , toValue = Table.StringValue <| .id >> Maybe.map Component.idToString >> Maybe.withDefault Table.emptyLabel
          , toCell =
                \component ->
                    case component.id of
                        Just id ->
                            code [] [ text (Component.idToString id) ]

                        Nothing ->
                            text Table.emptyLabel
          }
        , { label = "Nom"
          , toValue = Table.StringValue .name
          , toCell = .name >> text >> List.singleton >> strong []
          }
        , { label = "Éléments"
          , toValue =
                Table.StringValue <|
                    \{ elements } ->
                        case Component.expandElements db elements of
                            Err _ ->
                                ""

                            Ok list ->
                                list
                                    |> List.map
                                        (\{ amount, material } ->
                                            Amount.toString amount
                                                ++ Process.unitToString material.process.unit
                                                ++ " de "
                                                ++ Process.getDisplayName material.process
                                        )
                                    |> String.join ", "
          , toCell =
                \{ elements } ->
                    case Component.expandElements db elements of
                        Err err ->
                            Alert.simple
                                { attributes = []
                                , close = Nothing
                                , content = [ text err ]
                                , level = Alert.Danger
                                , title = Nothing
                                }

                        Ok [] ->
                            em [] [ text "Aucun élément" ]

                        Ok list ->
                            list
                                |> List.map
                                    (\{ amount, material, transforms } ->
                                        li []
                                            [ RichFormat.amount material.process amount
                                            , text <| " de " ++ Process.getDisplayName material.process
                                            , transforms
                                                |> List.map (.process >> Process.getDisplayName >> text >> List.singleton >> li [])
                                                |> ul []
                                            ]
                                    )
                                |> ul [ class "m-0 px-2" ]
          }
        , { label = "Commentaire"
          , toValue = Table.StringValue <| .comment >> Maybe.withDefault Table.emptyLabel
          , toCell = .comment >> Maybe.withDefault Table.emptyLabel >> text
          }
        , { label = "Coût environnemental"
          , toValue = Table.FloatValue <| getComponentEcoscore session sector >> Result.withDefault 0
          , toCell =
                getComponentEcoscore session sector
                    >> Result.map (RichFormat.impactAsFloat { decimals = 2, unit = "Pts par composant" })
                    >> Result.withDefault (text Table.emptyLabel)
          }
        ]
    }


getComponentEcoscore : Session -> Sector -> Component -> Result String Float
getComponentEcoscore { componentConfig, db } sector =
    LifeCycle.computeImpacts
        { config = componentConfig
        , db = db
        , sector = sector
        }
        Query.defaultTransportOptions
        >> Result.map
            (Results.extractImpacts
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.toFloat
            )
