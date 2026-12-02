module Data.Generic.Db exposing
    ( Db
    , buildFromJson
    )

{-| Note: The generic database holds examples all generic sectors
-}

import Data.Example as Example exposing (Example)
import Data.Generic.Query as Query exposing (Query)
import Data.Process exposing (Process)
import Result.Extra as RE


type alias Db =
    { examples : List (Example Query)
    }


buildFromJson : List Process -> List String -> Result String Db
buildFromJson processes examplesJson =
    examplesJson
        |> RE.combineMap
            (Example.decodeListFromJsonString <|
                Query.decode processes
            )
        |> Result.map (List.concat >> Db)
