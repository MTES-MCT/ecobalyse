module Data.Generic.AquaticPollution exposing (Config, Scenario, configDecoder, ratio, scenarioDecoder, scenarioToString)

import Data.Split as Split exposing (Split)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Decode.Pipeline as Decode


type alias Config =
    { average : Split
    , best : Split
    , worst : Split
    }


configDecoder : Decoder Config
configDecoder =
    Decode.succeed Config
        |> Decode.required "Average" Split.decodePercent
        |> Decode.required "Best" Split.decodePercent
        |> Decode.required "Worst" Split.decodePercent


type Scenario
    = Average
    | Best
    | Worst


scenarioDecoder : Decoder Scenario
scenarioDecoder =
    Decode.string
        |> Decode.map scenarioFromString
        |> Decode.andThen DE.fromResult


scenarioFromString : String -> Result String Scenario
scenarioFromString string =
    case string of
        "Average" ->
            Ok Average

        "Best" ->
            Ok Best

        "Worst" ->
            Ok Worst

        _ ->
            Err <| "Le scenario '" ++ string ++ "' n'est pas un scénario de pollution aquatique valide (choix entre ['Best', 'Average', 'Worst']"


scenarioToString : Scenario -> String
scenarioToString scenario =
    case scenario of
        Average ->
            "Average"

        Best ->
            "Best"

        Worst ->
            "Worst"


ratio : Scenario -> Split
ratio scenario =
    Result.withDefault Split.full <|
        case scenario of
            Average ->
                Split.fromPercent 19

            Best ->
                Split.fromPercent 5

            Worst ->
                Split.fromPercent 37
