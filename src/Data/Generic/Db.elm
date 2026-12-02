module Data.Generic.Db exposing
    ( Db
    , buildFromJson
    )

{-| Note: The generic database holds examples all generic sectors
-}

import Data.Example as Example exposing (Example)
import Data.Generic as Generic
import Data.Process exposing (Process)
import Result.Extra as RE


type alias Db =
    { examples : List (Example Generic.Query)
    }


buildFromJson : List Process -> List String -> Result String Db
buildFromJson processes examplesJson =
    examplesJson
        |> RE.combineMap
            (Example.decodeListFromJsonString <|
                Generic.decodeQuery processes
            )
        |> Result.map (List.concat >> Db)
