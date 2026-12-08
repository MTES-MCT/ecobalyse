module Views.Example exposing (view)

import Autocomplete exposing (Autocomplete)
import Data.AutocompleteSelector as AutocompleteSelector
import Data.Example as Example exposing (Example)
import Data.Uuid exposing (Uuid)
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (..)
import Route exposing (Route)


type alias Config query msg =
    { currentQuery : query
    , emptyQuery : query
    , examples : List (Example query)
    , onOpen : Autocomplete query -> msg
    , routes :
        { explore : Route
        , load : Uuid -> Route
        , scopeHome : Route
        }
    }


view : Config query msg -> Html msg
view config =
    let
        autocompleteState =
            config.examples
                |> List.sortBy .name
                |> List.map .query
                |> AutocompleteSelector.init (Example.toName config.examples)
    in
    div [ class "d-flex flex-row justify-content-between align-items-start gap-3" ]
        [ label [ for "selector-example", class "form-label fw-bold lh-lg mb-0" ]
            [ text "Exemples" ]
        , div [ class "d-flex justify-content-between align-items-center flex-fill text-truncate" ]
            [ button
                [ class "form-select ElementSelector text-start"
                , id "selector-example"
                , title "Les simulations proposées ici constituent des exemples. Elles doivent être adaptées pour chaque produit modélisé"
                , onClick <| config.onOpen autocompleteState
                ]
                [ text <| Example.toName config.examples config.currentQuery
                ]
            ]
        ]
