module Data.Generic exposing
    ( Config
    , DataContainer
    , Requirements
    , decodeUnitMass
    , elementMassShare
    , getDocLink
    , getElementMass
    , massFromProcess
    , parseConfig
    )

import Data.Country exposing (Country)
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Generic.Component as Component
import Data.Generic.Config as Config
import Data.Generic.ProductCategory exposing (ProductCategory)
import Data.Impact.Definition exposing (Definitions)
import Data.Process as Process exposing (Process)
import Data.Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Transport as Transport
import Json.Decode as Decode exposing (Decoder)
import Mass exposing (Mass)
import Quantity


{-| Proxified for convenience
-}
type alias Config =
    Config.Config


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


type alias Requirements db =
    { config : Config
    , db : DataContainer db
    , sector : Sector
    }


decodeUnitMass : Decoder Mass
decodeUnitMass =
    Decode.float
        |> Decode.andThen
            (\kilograms ->
                if kilograms > 0 then
                    Decode.succeed (Mass.kilograms kilograms)

                else
                    Decode.fail "La masse unitaire doit être strictement positive"
            )


{-| Share of an element's mass in a component's unit mass.

When the unit mass is 0, the share is 0.

-}
elementMassShare : Mass -> Mass -> Split
elementMassShare elementMass unitMass =
    if unitMass == Quantity.zero then
        Split.zero

    else
        Mass.inKilograms elementMass
            / Mass.inKilograms unitMass
            |> clamp 0 1
            |> Split.fromFloat
            |> Result.withDefault Split.zero


{-| Retrieve a documentation link from config, if defined
Note: proxified from Config for convenience
-}
getDocLink : Config.Config -> Sector -> String -> Maybe String
getDocLink =
    Config.getDocLink


{-| Compute the mass of an element, as implied by its amount and process
-}
getElementMass : DataContainer db -> Component.Element -> Result String Mass
getElementMass db element =
    Component.expandElement db element
        |> Result.map (\{ amount, material } -> massFromProcess amount material.process)


{-| Converts a process amount to a mass in kilograms.

  - Kilogram processes: the amount is already a mass
  - Other units: amount × massPerUnit (density). Missing density yields 0 kg.

-}
massFromProcess : Amount -> Process -> Mass
massFromProcess amount process =
    Mass.kilograms <|
        if process.unit == Process.Kilogram then
            Amount.toFloat amount

        else
            Amount.toFloat amount * Maybe.withDefault 0 process.massPerUnit


{-| Proxified for convenience
-}
parseConfig : DataContainer db -> String -> Result String Config
parseConfig =
    Config.parse
