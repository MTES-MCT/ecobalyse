module Page.Explore.Processes exposing (table)

import Data.Complement as Complement
import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Dataset as Dataset
import Data.Env as Env
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition exposing (Definitions)
import Data.Impacts as Impacts
import Data.Process as Process exposing (Process)
import Data.Process.Category as ProcessCategory
import Data.Sector exposing (Sector)
import Data.Session as Session exposing (Session)
import Data.Unit as Unit
import Energy
import Html exposing (..)
import Html.Attributes exposing (..)
import Page.Explore.Table as Table exposing (Column, Table)
import Route
import Views.Format as RichFormat


table : Session -> { detailed : Bool, sector : Sector } -> Table Process String msg
table session { detailed, sector } =
    { filename = "processes"
    , toId = .id >> Process.idToString
    , toRoute = .id >> Just >> Dataset.Processes sector >> Route.Explore sector
    , toSearchableText = .searchableText
    , facets =
        [ Table.Facet "Catégories" (.categories >> List.map ProcessCategory.toLabel)
        , Table.Facet "Unités" (.unit >> Process.unitToString >> List.singleton)
        , Table.Facet "Région"
            (.location
                >> Maybe.map (resolveRegionName session)
                >> Maybe.withDefault Table.emptyLabel
                >> List.singleton
            )
        ]
    , legend = []
    , columns = baseColumns session detailed ++ impactsColumns session ++ complementsColumns session
    }


baseColumns : Session -> Bool -> List (Column Process String msg)
baseColumns session detailed =
    [ { label = "Identifiant"
      , toValue = Table.StringValue <| .id >> Process.idToString
      , toCell =
            \process ->
                code [] [ text (Process.idToString process.id) ]
      }
    , { label = "Nom"
      , toValue = Table.StringValue Process.getDisplayName
      , toCell =
            \process ->
                [ Just <| text <| Process.getDisplayName process
                , process.alias |> Maybe.map (\alias_ -> code [ class "fs-9" ] [ text alias_ ])
                ]
                    |> List.filterMap identity
                    |> div [ class "d-flex flex-column", title <| Process.getDisplayName process ]
      }
    , { label = "Nom technique"
      , toValue = Table.StringValue Process.getTechnicalName
      , toCell = Process.getTechnicalName >> tooltipedCell
      }
    , { label = "Source"
      , toValue = Table.StringValue <| .source
      , toCell = .source >> text
      }
    , { label = "Région"
      , toValue = Table.StringValue <| .location >> Maybe.withDefault Table.emptyLabel
      , toCell = .location >> Maybe.map (resolveRegionName session) >> Maybe.withDefault Table.emptyLabel >> text
      }
    , { label = "Catégories"
      , toValue =
            Table.StringValue <|
                .categories
                    >> List.map ProcessCategory.toLabel
                    >> String.join ", "
      , toCell =
            .categories
                >> List.map ProcessCategory.toLabel
                >> String.join ", "
                >> tooltipedCell
      }
    , { label = "Unité"
      , toValue = Table.StringValue <| .unit >> Process.unitToString
      , toCell = .unit >> Process.unitToString >> text
      }
    , { label = "Électricité"
      , toValue = Table.FloatValue <| .elec >> Energy.inKilowattHours
      , toCell = .elec >> RichFormat.kilowattHours
      }
    , { label = "Chaleur"
      , toValue = Table.FloatValue <| .heat >> Energy.inMegajoules
      , toCell = .heat >> RichFormat.megajoules
      }
    , { label = "Ratio de variation de quantité"
      , toValue = Table.FloatValue <| .qtyVariationRatio >> Unit.qtyVariationRatioToFloat
      , toCell = .qtyVariationRatio >> RichFormat.qtyVariationRatio
      }
    , { label = "Masse par unité"
      , toValue = Table.StringValue <| .massPerUnit >> Maybe.map String.fromFloat >> Maybe.withDefault Table.emptyLabel
      , toCell = RichFormat.massPerUnit
      }
    , { label = "Commentaire"
      , toValue = Table.StringValue .comment
      , toCell = .comment >> commentCell detailed
      }
    ]


commentCell : Bool -> String -> Html msg
commentCell detailed comment =
    if detailed || String.length comment <= Env.explorerCommentExcerptLength then
        text comment

    else
        text (String.left Env.explorerCommentExcerptLength comment ++ "…")


complementsColumns : Session -> List (Column Process String msg)
complementsColumns { db } =
    let
        complementToMaybeFloat : (Complement.ComplementsImpacts -> Maybe Impact) -> Process -> Maybe Float
        complementToMaybeFloat accessor =
            .metadata
                >> Maybe.andThen .complements
                >> Maybe.andThen accessor
                >> Maybe.map Impact.impactToFloat
    in
    List.map2
        (\a b ->
            { label = b
            , toValue =
                Table.FloatValue <|
                    complementToMaybeFloat a
                        >> Maybe.withDefault 0
            , toCell =
                complementToMaybeFloat a
                    >> Maybe.map (RichFormat.impactAsFloat (Definition.get Definition.Ecs db.definitions))
                    >> Maybe.withDefault (text Table.emptyLabel)
            }
        )
        Complement.allComplementsFields
        (Complement.labels |> Complement.allComplementsToList)


impactCell : Definitions -> Definition.Trigram -> Column Process String msg
impactCell definitions trigram =
    { label = Definition.toString trigram
    , toValue = Table.FloatValue <| .impacts >> Impacts.getImpact trigram >> Impact.impactToFloat
    , toCell = .impacts >> RichFormat.impact (Definition.get trigram definitions)
    }


impactsColumns : Session -> List (Column Process String msg)
impactsColumns ({ db } as session) =
    if Session.isSuperuser session then
        Definition.trigrams
            |> List.map (impactCell db.definitions)

    else
        Definition.Ecs
            |> impactCell db.definitions
            |> List.singleton


resolveRegionName : Session -> String -> String
resolveRegionName { db } location =
    case db.countries |> Country.findByCode (CountryCode.fromString location) of
        Err _ ->
            location

        Ok { name } ->
            name ++ " (" ++ location ++ ")"


tooltipedCell : String -> Html msg
tooltipedCell string =
    span [ class "cursor-help", title string ]
        [ text string ]
