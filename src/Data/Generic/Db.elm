module Data.Generic.Db exposing
    ( Db
    , buildFromJson
    )

{-| Note: The generic database holds examples all generic sectors
-}

import Data.Example as Example exposing (Example)
import Data.Generic.Query as GenericQuery
import Data.Process exposing (Process)
import Result.Extra as RE


type alias Db =
    { examples : List (Example GenericQuery.Query)
    }


buildFromJson : List Process -> List String -> Result String Db
buildFromJson processes examplesJson =
    examplesJson
        |> RE.combineMap
            (Example.decodeListFromJsonString <|
                GenericQuery.decode processes
            )
        |> Result.map (List.concat >> Db)
