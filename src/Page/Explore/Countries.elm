module Page.Explore.Countries exposing (table)

import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Dataset as Dataset
import Data.Generic.AquaticPollution as AquaticPollution
import Data.Gitbook as Gitbook
import Data.Process as Process
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split
import Data.Text as Text
import Data.Transport as Transport
import Dict.Any as Dict
import Html exposing (..)
import Html.Attributes exposing (..)
import Page.Explore.Table as Table exposing (Table)
import Quantity
import Route
import Views.Format as RichFormat
import Views.Icon as Icon
import Views.Link as Link


table : AquaticPollution.Config -> Transport.Distances -> List Country.Country -> { detailed : Bool, sector : Sector } -> Table Country String msg
table aquaticPollutionConfig distances countries { detailed, sector } =
    { filename = "countries"
    , toId = .code >> CountryCode.toString
    , toRoute = .code >> Just >> Dataset.Countries >> Route.Explore sector
    , toSearchableText = Country.toSearchableString >> Text.toSearchable
    , facets =
        [ Table.Facet "Mix électrique" (.electricityProcess >> Process.getDisplayName >> List.singleton)
        , Table.Facet "Chaleur" (.heatProcess >> Process.getDisplayName >> List.singleton)
        , Table.Facet "Taux de pollution aquatique"
            (.aquaticPollutionScenario
                >> AquaticPollution.ratio aquaticPollutionConfig
                >> Split.toPercentString 0
                >> (\p -> [ p ++ "%" ])
            )
        ]
    , legend = []
    , columns =
        List.filterMap identity
            [ Just
                { label = "Code"
                , toValue = Table.StringValue <| .code >> CountryCode.toString
                , toCell =
                    \country ->
                        code [] [ text (CountryCode.toString country.code) ]
                }
            , Just
                { label = "Nom"
                , toValue = Table.StringValue .name
                , toCell = .name >> text
                }
            , Just
                { label = "Mix électrique"
                , toValue = Table.StringValue <| .electricityProcess >> Process.getDisplayName
                , toCell = .electricityProcess >> Process.getDisplayName >> text
                }
            , Just
                { label = "Chaleur"
                , toValue = Table.StringValue <| .heatProcess >> Process.getDisplayName
                , toCell = .heatProcess >> Process.getDisplayName >> text
                }
            , if sector == Sector.Textile then
                Just
                    { label = "Taux de pollution aquatique"
                    , toValue = Table.FloatValue (.aquaticPollutionScenario >> AquaticPollution.ratio aquaticPollutionConfig >> Split.toPercent)
                    , toCell =
                        \country ->
                            div [ classList [ ( "text-end", not detailed ) ] ]
                                [ RichFormat.splitAsPercentage 2 (AquaticPollution.ratio aquaticPollutionConfig country.aquaticPollutionScenario)
                                , Link.smallPillExternal
                                    [ href (Gitbook.publicUrlFromPath Gitbook.TextileEnnoblingCountriesAquaticPollution) ]
                                    [ Icon.info ]
                                ]
                    }

              else
                Nothing
            , if detailed then
                Just
                    { label = "Distances"
                    , toValue = Table.StringValue <| always ""
                    , toCell = displayDistances countries distances
                    }

              else
                Nothing
            ]
    }


displayDistances : List Country.Country -> Transport.Distances -> Country -> Html msg
displayDistances countries distances country =
    case Dict.get country.code distances of
        Just countryDistances ->
            countryDistances
                |> Dict.foldl (distancesToRows countries) []
                |> (\rows ->
                        Html.table [ class "table table-striped table-hover text-center w-100" ]
                            [ thead []
                                [ tr []
                                    [ th [] [ text "Code pays" ]
                                    , th [] [ text "Aérien" ]
                                    , th [] [ text "Routier" ]
                                    , th [] [ text "Maritime" ]
                                    ]
                                ]
                            , tbody []
                                (List.reverse rows)
                            ]
                   )

        Nothing ->
            text ""


distancesToRows : List Country.Country -> CountryCode.Code -> Transport.Transport -> List (Html msg) -> List (Html msg)
distancesToRows countries countryCode transport rows =
    rows
        |> (::) (transportToRow countryCode countries transport)


transportToRow : CountryCode.Code -> List Country.Country -> Transport.Transport -> Html msg
transportToRow countryCode countries transport =
    let
        formatDistance length =
            if length == Quantity.zero then
                text Table.emptyLabel

            else
                RichFormat.km length
    in
    tr []
        [ td
            [ Country.findByCode countryCode countries
                |> Result.map .name
                |> Result.withDefault ""
                |> title
            ]
            [ text <| CountryCode.toString countryCode ]
        , td [] [ formatDistance transport.air ]
        , td [] [ formatDistance transport.road ]
        , td [] [ formatDistance transport.sea ]
        ]
