module Page.Explore.Impacts exposing (table)

import Data.Dataset as Dataset
import Data.Impact as Impact
import Data.Impact.Definition as Definition exposing (Definition)
import Data.Sector exposing (Sector)
import Data.Split as Split
import Data.Text as Text
import Html exposing (..)
import Html.Attributes exposing (..)
import Page.Explore.Table as Table exposing (Table)
import Route
import Views.Format as RichFormat
import Views.Markdown as Markdown


table : { detailed : Bool, sector : Sector } -> Table Definition String msg
table { detailed, sector } =
    { filename = "impacts"
    , toId = .trigram >> Definition.toString
    , toRoute = .trigram >> Just >> Dataset.Impacts >> Route.Explore sector
    , toSearchableText = Definition.toSearchableString >> Text.toSearchable
    , facets =
        [ Table.Facet "Unité" (.unit >> List.singleton)
        ]
    , legend = []
    , columns =
        [ { label = "Code"
          , toValue = Table.StringValue <| .trigram >> Definition.toString
          , toCell =
                \def ->
                    code [] [ text (Definition.toString def.trigram) ]
          }
        , { label = "Nom"
          , toValue = Table.StringValue <| .label
          , toCell =
                \def ->
                    span [ title def.label ] [ text def.label ]
          }
        , { label = "Unité"
          , toValue = Table.StringValue <| .unit
          , toCell = \def -> code [] [ text def.unit ]
          }
        , { label = "Normalisation (Coût Evt)"
          , toValue =
                Table.FloatValue <|
                    .ecoscoreData
                        >> Maybe.map (.normalization >> Impact.impactToFloat)
                        >> Maybe.withDefault 0
          , toCell =
                \def ->
                    def.ecoscoreData
                        |> Maybe.map (.normalization >> Impact.impactToFloat >> RichFormat.float 2 def.unit)
                        |> Maybe.withDefault (text Table.emptyLabel)
          }
        , { label = "Pondération (Coût Evt)"
          , toValue =
                Table.FloatValue <|
                    .ecoscoreData
                        >> Maybe.map (.weighting >> Split.toFloat)
                        >> Maybe.withDefault 0
          , toCell = .ecoscoreData >> Maybe.map (.weighting >> RichFormat.splitAsPercentage 2) >> Maybe.withDefault (text Table.emptyLabel)
          }
        , { label = "Description"
          , toValue = Table.StringValue .description
          , toCell =
                \def ->
                    if detailed then
                        Markdown.simple [] def.description

                    else
                        span [ title def.description ]
                            [ def.description
                                |> String.replace "*" ""
                                |> text
                            ]
          }
        ]
    }
