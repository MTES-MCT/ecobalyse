module Data.Generic.Context exposing (Context)

import Data.Country exposing (Country)
import Data.Process exposing (Process)


{-| Countries and processes only. Narrower than `Generic.DataContainer`, which also carries components, definitions, distances and products.

TODO: move to Data.Generic if possible

-}
type alias Context db =
    { db
        | countries : List Country
        , processes : List Process
    }
