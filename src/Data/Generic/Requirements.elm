module Data.Generic.Requirements exposing
    ( DataContainer
    , Requirements
    )

import Data.Country exposing (Country)
import Data.Generic.Component as Component
import Data.Generic.Config exposing (Config)
import Data.Generic.ProductCategory exposing (ProductCategory)
import Data.Impact.Definition exposing (Definitions)
import Data.Process exposing (Process)
import Data.Sector exposing (Sector)
import Data.Transport as Transport


{-| A Db-like interface holding components and processes
-}
type alias DataContainer db =
    { db
        | components : List Component.Component
        , countries : List Country
        , definitions : Definitions
        , distances : Transport.Distances
        , processes : List Process
        , products : List ProductCategory
    }


{-| Sector config, database slice and sector required to compute a generic query.
-}
type alias Requirements db =
    { config : Config
    , db : DataContainer db
    , sector : Sector
    }
