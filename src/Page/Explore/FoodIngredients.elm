module Page.Explore.FoodIngredients exposing (table)

import Data.Dataset as Dataset
import Data.Food.EcosystemicServices as EcosystemicServices
import Data.Food.Ingredient as Ingredient exposing (Ingredient)
import Data.Food.Ingredient.Category as IngredientCategory
import Data.Food.Ingredient.CropGroup as CropGroup
import Data.Food.Ingredient.Scenario as Scenario
import Data.Food.Origin as Origin
import Data.Format as DataFormat
import Data.Gitbook as Gitbook
import Data.Impact as Impact
import Data.Process as Process
import Data.Sector exposing (Sector)
import Data.Split as Split
import Data.Text as Text
import Data.Unit as Unit
import Html exposing (..)
import Html.Attributes exposing (..)
import Page.Explore.Table as Table exposing (Table)
import Route
import Views.Format as RichFormat
import Views.Icon as Icon
import Views.Link as Link


table : { detailed : Bool, sector : Sector } -> Table Ingredient String msg
table { detailed, sector } =
    { filename = "ingredients"
    , toId = .id >> Ingredient.idToString
    , toRoute = .id >> Just >> Dataset.FoodIngredients >> Route.Explore sector
    , toSearchableText = Ingredient.toSearchableString >> Text.toSearchable
    , facets = []
    , legend = []
    , columns =
        [ { label = "Identifiant"
          , toValue = Table.StringValue <| .id >> Ingredient.idToString
          , toCell =
                \ingredient ->
                    code [] [ text (Ingredient.idToString ingredient.id) ]
          }
        , { label = "Nom"
          , toValue = Table.StringValue .name
          , toCell = .name >> text
          }
        , { label = "Alias"
          , toValue = Table.StringValue .alias
          , toCell = \ingredient -> code [] [ text ingredient.alias ]
          }
        , { label = "Catégories"
          , toValue = Table.StringValue <| .categories >> List.map IngredientCategory.toLabel >> String.join ","
          , toCell = .categories >> List.map (\c -> li [] [ text (IngredientCategory.toLabel c) ]) >> ul [ class "mb-0" ]
          }
        , { label = "Origine par défaut"
          , toValue = Table.StringValue <| .defaultOrigin >> Origin.toLabel
          , toCell = .defaultOrigin >> Origin.toLabel >> text
          }
        , { label = "Groupe de culture"
          , toValue = Table.StringValue <| .cropGroup >> CropGroup.toLabel
          , toCell = .cropGroup >> CropGroup.toLabel >> text
          }
        , { label = "Scénario"
          , toValue = Table.StringValue <| .scenario >> Scenario.toLabel
          , toCell = .scenario >> Scenario.toLabel >> text
          }
        , { label = "Surface mobilisée"
          , toValue = Table.FloatValue <| .landOccupation
          , toCell = .landOccupation >> (\v -> DataFormat.float 2 v ++ " m2.an") >> text
          }
        , { label = "Part non-comestible"
          , toValue = Table.FloatValue <| .inediblePart >> Split.toPercent
          , toCell =
                \{ inediblePart } ->
                    div [ classList [ ( "text-end", not detailed ) ] ]
                        [ inediblePart
                            |> Split.toPercent
                            |> RichFormat.percent
                        , Link.smallPillExternal
                            [ href (Gitbook.publicUrlFromPath Gitbook.FoodInediblePart) ]
                            [ Icon.question ]
                        ]
          }
        , { label = "Rapport cru/cuit"
          , toValue = Table.FloatValue <| .rawToCookedRatio >> Unit.ratioToFloat
          , toCell =
                \{ rawToCookedRatio } ->
                    div [ classList [ ( "text-end", not detailed ) ] ]
                        [ rawToCookedRatio
                            |> Unit.ratioToFloat
                            |> String.fromFloat
                            |> text
                        , Link.smallPillExternal
                            [ href (Gitbook.publicUrlFromPath Gitbook.FoodRawToCookedRatio) ]
                            [ Icon.question ]
                        ]
          }
        , { label = "Transport frigorifique"
          , toValue = Table.StringValue <| .transportCooling >> Ingredient.transportCoolingToString
          , toCell = .transportCooling >> Ingredient.transportCoolingToString >> text
          }
        , { label = "Procédé"
          , toValue = Table.StringValue <| .process >> Process.getDisplayName
          , toCell =
                \{ process } ->
                    div []
                        [ div [ class "cursor-help", title <| Process.getTechnicalName process ]
                            [ text <| Process.getDisplayName process
                            , if detailed then
                                em []
                                    [ text " ("
                                    , text <| Process.getTechnicalName process
                                    , text ")"
                                    ]

                              else
                                text ""
                            ]
                        , div [ class "cursor-help", title process.comment ]
                            [ text process.comment ]
                        ]
          }
        , { label = "Source"
          , toValue = Table.StringValue <| .process >> .source
          , toCell = .process >> .source >> text
          }
        , { label = "Services écosystémiques"
          , toValue = Table.StringValue <| always Table.emptyLabel
          , toCell =
                \{ ecosystemicServices } ->
                    div [ class "overflow-scroll" ]
                        [ [ ( EcosystemicServices.labels.hedges, ecosystemicServices.hedges )
                          , ( EcosystemicServices.labels.plotSize, ecosystemicServices.plotSize )
                          , ( EcosystemicServices.labels.cropDiversity, ecosystemicServices.cropDiversity )
                          , ( EcosystemicServices.labels.permanentPasture, ecosystemicServices.permanentPasture )
                          ]
                            |> List.map
                                (\( label, impact ) ->
                                    span []
                                        [ text <| label ++ ": "
                                        , Impact.impactToFloat impact
                                            |> RichFormat.impactAsFloat { unit = "Pts/kg", decimals = 2 }
                                        ]
                                )
                            |> div [ class "d-flex gap-2" ]
                        ]
          }
        ]
    }
