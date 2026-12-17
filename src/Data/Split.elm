module Data.Split exposing
    ( Split
    , apply
    , applyToQuantity
    , complement
    , decodeFloat
    , divideBy
    , encodeFloat
    , fifteen
    , fourty
    , fromBoundedFloat
    , fromFloat
    , fromPercent
    , full
    , half
    , quarter
    , sixty
    , tenth
    , third
    , thirty
    , toFloat
    , toFloatString
    , toPercent
    , toPercentString
    , toPercentValueString
    , twenty
    , two
    , zero
    )

{-| A share in `[0, 1]`, rounded to 6 decimal places.

    This module manages splits, or "shares", eg: 0.33, or 33%, or a third. Also, the precision will be up to two decimals, so the equivalent of a percent.
    0.121 or 1.119 will both be rounded to 0.12 or 12%.

-}

import FormatNumber
import FormatNumber.Locales exposing (Decimals(..), frenchLocale)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Encode as Encode
import Quantity exposing (Quantity)


type Split
    = Split Float


zero : Split
zero =
    Split 0


two : Split
two =
    Split 0.02


tenth : Split
tenth =
    Split 0.1


fifteen : Split
fifteen =
    Split 0.15


twenty : Split
twenty =
    Split 0.2


quarter : Split
quarter =
    Split 0.25


thirty : Split
thirty =
    Split 0.3


third : Split
third =
    Split 0.33


fourty : Split
fourty =
    Split 0.4


half : Split
half =
    Split 0.5


sixty : Split
sixty =
    Split 0.6


full : Split
full =
    Split 1


{-| Decimal places kept on a ratio. A percent keeps two fewer (`92.8` is `0.928`)
-}
ratioDecimals : Int
ratioDecimals =
    6


roundTo : Int -> Float -> Float
roundTo decimals n =
    let
        factor =
            Basics.toFloat (10 ^ decimals)
    in
    Basics.toFloat (round (n * factor)) / factor


fromFloat : Float -> Result String Split
fromFloat =
    fromBoundedFloat 0 1


fromBoundedFloat : Float -> Float -> Float -> Result String Split
fromBoundedFloat min max float =
    if float < min || float > max then
        Err <|
            ("Cette proportion doit être comprise entre "
                ++ String.fromFloat min
                ++ " et "
                ++ String.fromFloat max
                ++ " inclus (ici\u{202F}: "
                ++ String.fromFloat float
                ++ ")"
            )

    else
        float
            |> roundTo ratioDecimals
            |> Split
            |> Ok


fromPercent : Float -> Result String Split
fromPercent float =
    let
        clamped =
            clamp 0 100 float

        -- floating-point precision tolerance
        -- @see https://github.com/MTES-MCT/ecobalyse/issues/3176
        tolerance =
            1.0e-6
    in
    if abs (float - clamped) > tolerance then
        Err ("Une part (en pourcentage) doit être comprise entre 0 et 100 inclus (ici\u{202F}: " ++ String.fromFloat float ++ ")")

    else
        clamped
            / 100
            |> roundTo ratioDecimals
            |> Split
            |> Ok


toFloat : Split -> Float
toFloat (Split float) =
    float


toPercent : Split -> Float
toPercent (Split float) =
    float * 100


toFloatString : Split -> String
toFloatString =
    toFloat >> String.fromFloat


toPercentString : Int -> Split -> String
toPercentString decimals =
    toPercent >> FormatNumber.format { frenchLocale | decimals = Exact decimals }


toPercentValueString : Split -> String
toPercentValueString =
    toPercent >> roundTo (ratioDecimals - 2) >> String.fromFloat


complement : Split -> Split
complement (Split float) =
    Split (roundTo ratioDecimals (1 - float))


apply : Float -> Split -> Float
apply input split =
    toFloat split * input


applyToQuantity : Quantity Float units -> Split -> Quantity Float units
applyToQuantity quantity split =
    Quantity.multiplyBy (toFloat split) quantity


divideBy : Float -> Split -> Float
divideBy input split =
    input / toFloat split


decodeFloat : Decoder Split
decodeFloat =
    Decode.float
        |> Decode.andThen (fromFloat >> DE.fromResult)


encodeFloat : Split -> Encode.Value
encodeFloat =
    toFloat >> Encode.float
