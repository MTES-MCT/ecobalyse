module GenericFixtures exposing
    ( Fixtures
    , chair
    , fixtures
    )

import Data.Db exposing (Db)
import Data.Generic.Component as Component exposing (Component)
import Data.Generic.Item as Item exposing (Item)
import Data.Process as Process exposing (Process)
import Json.Decode as Decode
import TestUtils exposing (decodeJson)


type alias Fixtures =
    { chairBack : Result String Component
    , chipsBag : Result String Process
    , confection : Result String Process
    , dryDistribution : Result String Process
    , injectionMoulding : Result String Process
    , lowVoltageElec : Result String Process
    , sawing : Result String Process
    , sofaFabric : Result String Component
    , steel : Result String Process
    , wood : Result String Process
    }


chair : () -> List Item
chair () =
    """ [ { "id": "64fa65b3-c2df-4fd0-958b-83965bd6aa08", "quantity": 4 }
            , { "id": "ad9d7f23-076b-49c5-93a4-ee1cd7b53973", "quantity": 1 }
            , { "id": "eda5dd7e-52e4-450f-8658-1876efc62bd6", "quantity": 1 }
            ]
        """
        |> decodeJson (Decode.list Item.decode)
        |> TestUtils.orCrash "chair"


findComponentById : Db -> String -> Result String Component
findComponentById db rawId =
    db.components
        |> List.filter
            (\component ->
                component.id
                    |> Maybe.map Component.idToString
                    |> (==) (Just rawId)
            )
        |> List.head
        |> Result.fromMaybe ("Composant introuvable id=" ++ rawId)


findProcessById : Db -> String -> Result String Process
findProcessById db =
    Process.idFromString
        >> Result.andThen (\id -> Process.findById id db.processes)


fixtures : Db -> Fixtures
fixtures db =
    { chairBack = findComponentById db "ad9d7f23-076b-49c5-93a4-ee1cd7b53973"
    , chipsBag = findProcessById db "4a80c078-9f86-4a7d-b402-73db3381e33b"
    , confection = findProcessById db "dc05647f-1dbd-4bf8-a89d-18c5b47aad2d"
    , dryDistribution = findProcessById db "29118025-efa0-47bb-94e2-f5ccba31a903"
    , injectionMoulding = findProcessById db "111539de-deea-588a-9581-6f6ceaa2dfa9"
    , lowVoltageElec = findProcessById db "931c9bb0-619a-5f75-b41b-ab8061e2ad92"
    , sawing = findProcessById db "c172d131-b5d1-5d9b-822b-5762afb91c66"
    , sofaFabric = findComponentById db "8ca2ca05-8aec-4121-acaa-7cdcc03150a9"
    , steel = findProcessById db "6527710e-2434-5347-9bef-2205e0aa4f66"
    , wood = findProcessById db "17431e06-2973-516e-b043-be9ad405e4fb"
    }
