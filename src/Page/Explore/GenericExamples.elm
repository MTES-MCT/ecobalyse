module Page.Explore.GenericExamples exposing (table)

{-| Note: This module is used to display generic examples.
-}

import Data.Dataset as Dataset
import Data.Example as Example exposing (Example)
import Data.Generic.Query as GenericQuery
import Data.Sector as Sector exposing (Sector)
import Data.Text as Text
import Data.Uuid as Uuid
import Html exposing (..)
import Html.Attributes exposing (..)
import Page.Explore.Common as Common
import Page.Explore.Table as Table exposing (Table)
import Route
import Views.Icon as Icon


table :
    { maxScore : Float, maxPer100g : Float }
    -> Sector.GenericSector
    -> { detailed : Bool, sector : Sector }
    -> Table ( Example GenericQuery.Query, { score : Float, per100g : Float } ) String msg
table { maxScore, maxPer100g } genericSector { detailed, sector } =
    { filename = Sector.toString sector ++ "-examples"
    , toId = Tuple.first >> .id >> Uuid.toString
    , toRoute = Tuple.first >> .id >> Just >> Dataset.GenericExamples genericSector >> Route.Explore sector
    , toSearchableText = Tuple.first >> Example.toSearchableString >> Text.toSearchable
    , facets = []
    , legend = []
    , columns =
        [ { label = "Nom"
          , toValue = Table.StringValue (Tuple.first >> .name)
          , toCell = Tuple.first >> .name >> text
          }
        , { label = "Famille"
          , toValue = Table.StringValue (Tuple.first >> .sector >> Sector.toLabel)
          , toCell = Tuple.first >> .sector >> Sector.toLabel >> text
          }

        -- FIXME: this column should eventually be replaced with the product category
        , { label = "Catégorie"
          , toValue = Table.StringValue (Tuple.first >> .category)
          , toCell =
                \( { category }, _ ) ->
                    if category == "" then
                        i [ class "text-muted" ] [ text "non-renseigné" ]

                    else
                        text category
          }
        , { label = "Coût Environnemental"
          , toValue = Table.FloatValue (Tuple.second >> .score)
          , toCell =
                \( _, { score } ) ->
                    Common.impactBarGraph detailed maxScore score
          }
        , { label = "Coût Environnemental/100g"
          , toValue = Table.FloatValue (Tuple.second >> .per100g)
          , toCell =
                \( _, { per100g } ) ->
                    Common.impactBarGraph detailed maxPer100g per100g
          }
        , { label = ""
          , toValue = Table.NoValue
          , toCell =
                \( example, _ ) ->
                    a
                        [ class "btn btn-light btn-sm w-100"
                        , Route.href <| Route.GenericSimulatorExample genericSector example.id
                        , title <| "Charger " ++ example.name
                        ]
                        [ Icon.search ]
          }
        ]
    }
