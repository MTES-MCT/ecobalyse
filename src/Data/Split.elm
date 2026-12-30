module Data.Split exposing
    ( Split
    , apply
    , applyToQuantity
    , assemble
    , complement
    , decodeFloat
    , decodePercent
    , divideBy
    , encodeFloat
    , encodePercent
    , fifteen
    , fourty
    , fromBool
    , fromBoundedFloat
    , fromFloat
    , fromPercent
    , full
    , half
    , nearFull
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

This module manages splits, or "shares", eg: 0.33, or 33%, or a third.

-}

import FormatNumber
import FormatNumber.Locales exposing (Decimals(..), frenchLocale)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Encode as Encode
import Quantity exposing (Quantity)


type Split
    = Split Float


config : { percentTolerance : Float, ratioDecimals : Int, sumTolerance : Float }
config =
    { -- How far a percent may sit outside `[0, 100]` and still be accepted
      percentTolerance = 1.0e-6

    -- Decimal places kept on a ratio. A percent keeps two fewer (eg. `92.8` is `0.928`)
    , ratioDecimals = 6

    -- How far a sum of ratios may sit from 1 and still count as 100%
    , sumTolerance = 1.0e-5
    }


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


{-| True when `total` is close enough to `1` to count as 100%.
-}
nearFull : Float -> Bool
nearFull total =
    abs (total - 1) <= config.sumTolerance


{-| Round a float to a given number of decimal places.
-}
roundTo : Int -> Float -> Float
roundTo decimals value =
    let
        factor =
            Basics.toFloat (10 ^ decimals)
    in
    Basics.toFloat (round (value * factor)) / factor


fromBool : Bool -> Split
fromBool bool =
    if bool then
        full

    else
        zero


fromFloat : Float -> Result String Split
fromFloat =
    fromBoundedFloat 0 1


fromBoundedFloat : Float -> Float -> Float -> Result String Split
fromBoundedFloat min max float =
    let
        rounded =
            roundTo config.ratioDecimals float
    in
    if rounded < min || rounded > max then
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
        Ok (Split rounded)


fromPercent : Float -> Result String Split
fromPercent percentFloat =
    let
        clamped =
            clamp 0 100 percentFloat
    in
    if abs (percentFloat - clamped) > config.percentTolerance then
        Err ("Une part (en pourcentage) doit être comprise entre 0 et 100 inclus (ici\u{202F}: " ++ String.fromFloat percentFloat ++ ")")

    else
        clamped
            / 100
            |> roundTo config.ratioDecimals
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
    toPercent >> roundTo (config.ratioDecimals - 2) >> String.fromFloat


complement : Split -> Split
complement (Split float) =
    Split (roundTo config.ratioDecimals (1 - float))


apply : Float -> Split -> Float
apply input split =
    toFloat split * input


applyToQuantity : Quantity Float units -> Split -> Quantity Float units
applyToQuantity quantity split =
    Quantity.multiplyBy (toFloat split) quantity


{-| Sums splits. The total must be 100% within rounding tolerance.

A successful assemble yields a full split.

-}
assemble : List Split -> Result String Split
assemble splits =
    let
        total =
            splits |> List.map toFloat |> List.sum
    in
    if nearFull total then
        Ok full

    else
        Err <|
            "La somme des parts ne doit pas excéder 100%; ici\u{00A0}: "
                ++ String.fromFloat (total * 100)
                ++ "%"


divideBy : Float -> Split -> Float
divideBy input split =
    input / toFloat split


decodeFloat : Decoder Split
decodeFloat =
    Decode.float
        |> Decode.andThen (fromFloat >> DE.fromResult)


decodePercent : Decoder Split
decodePercent =
    Decode.float
        |> Decode.andThen (fromPercent >> DE.fromResult)


encodeFloat : Split -> Encode.Value
encodeFloat =
    toFloat >> Encode.float


encodePercent : Split -> Encode.Value
encodePercent =
    toPercent >> Encode.float
