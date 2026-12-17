module Data.SplitTest exposing (..)

import Data.Split as Split
import Expect
import Json.Decode as Decode
import Json.Encode as Encode
import Mass
import Quantity
import Test exposing (..)
import TestUtils exposing (asTest)


suite : Test
suite =
    describe "Data.Split"
        [ describe "fromFloat constructor"
            [ -0.1
                |> Split.fromFloat
                |> Expect.equal (Err "Cette proportion doit être comprise entre 0 et 1 inclus (ici\u{202F}: -0.1)")
                |> asTest "should return an error if the split is less than 0"
            , 1.1
                |> Split.fromFloat
                |> Expect.equal (Err "Cette proportion doit être comprise entre 0 et 1 inclus (ici\u{202F}: 1.1)")
                |> asTest "should return an error if the split is greater than 1"
            , 0.12
                |> Split.fromFloat
                |> Result.map Split.toFloat
                |> Expect.equal (Ok 0.12)
                |> asTest "should provide a float constructor and extractor"
            ]
        , describe "fromBoundedFloat constructor"
            [ 0.1
                |> Split.fromBoundedFloat 0.2 1
                |> Expect.equal (Err "Cette proportion doit être comprise entre 0.2 et 1 inclus (ici\u{202F}: 0.1)")
                |> asTest "should return an error if the split is greater than min possible value"
            , 0.9
                |> Split.fromBoundedFloat 0 0.8
                |> Expect.equal (Err "Cette proportion doit être comprise entre 0 et 0.8 inclus (ici\u{202F}: 0.9)")
                |> asTest "should return an error if the split is greater than max possible value"
            ]
        , describe "fromPercent constructor"
            [ 12
                |> Split.fromPercent
                |> Result.map Split.toPercent
                |> Expect.equal (Ok 12)
                |> asTest "should provide a percent constructor and extractor"
            , ((0.928 * 100) + (0.072 * 100))
                -- 100.00000000000001 : Float
                |> Split.fromPercent
                |> Result.map Split.toPercent
                |> Expect.equal (Ok 100)
                |> asTest "should apply floating-point precision tolerance"
            , [ 0.928, 0.072 ]
                |> List.map (Split.fromFloat >> Result.map Split.toPercent)
                |> List.filterMap Result.toMaybe
                |> List.sum
                |> Split.fromPercent
                |> Expect.equal (Ok Split.full)
                |> asTest "should accept the percents stored for ratios 0.928 and 0.072"
            , 100.1
                |> Split.fromPercent
                |> Expect.equal (Err "Une part (en pourcentage) doit être comprise entre 0 et 100 inclus (ici\u{202F}: 100.1)")
                |> asTest "should return an error if the percent is greater than 100"
            , -0.1
                |> Split.fromPercent
                |> Expect.equal (Err "Une part (en pourcentage) doit être comprise entre 0 et 100 inclus (ici\u{202F}: -0.1)")
                |> asTest "should return an error if the percent is less than 0"
            ]
        , describe "toFloatString"
            [ 0.12
                |> Split.fromFloat
                |> Result.map Split.toFloatString
                |> Expect.equal (Ok "0.12")
                |> asTest "should return a float string representation"
            ]
        , describe "toPercentString"
            [ 0.12
                |> Split.fromFloat
                |> Result.map (Split.toPercentString 0)
                |> Expect.equal (Ok "12")
                |> asTest "should return a percent string representation"
            , 0.1234
                |> Split.fromFloat
                |> Result.map (Split.toPercentString 2)
                |> Expect.equal (Ok "12,34")
                |> asTest "should return a percent string representation with decimals"
            , 0.12
                |> Split.fromFloat
                |> Result.map (Split.toPercentString 2)
                |> Expect.equal (Ok "12,00")
                |> asTest "should return a percent string representation with decimals and trailing zeroes"
            ]
        , describe "complement"
            [ Split.zero
                |> Split.complement
                |> Expect.equal Split.full
                |> asTest "should find the complement of a '0' split is '1'"
            , Split.full
                |> Split.complement
                |> Expect.equal Split.zero
                |> asTest "should find the complement of a '1' split is '0'"
            , Split.fromFloat 0.3
                |> Result.map Split.complement
                |> Expect.equal (Split.fromFloat 0.7)
                |> asTest "should find the complement of a '0.3' split is '0.7'"
            ]
        , describe "apply"
            [ Split.zero
                |> Split.apply 123.45
                |> Expect.equal 0
                |> asTest "should return infinity when applying a 'zero' split"
            , Split.full
                |> Split.apply 123.45
                |> Expect.within (Expect.Absolute 0) 123.45
                |> asTest "should return the float when applying a 'full' split"
            , Split.fromFloat 0.5
                |> Result.map (Split.apply 123.45)
                |> Expect.equal (Ok 61.725)
                |> asTest "should return half of the float when applying a 0.5 split"
            ]
        , describe "applyToQuantity"
            [ Split.zero
                |> Split.applyToQuantity Mass.kilogram
                |> Expect.equal Quantity.zero
                |> asTest "should return an empty quantity when applying a 'zero' split"
            , Split.full
                |> Split.applyToQuantity Mass.kilogram
                |> Expect.equal Mass.kilogram
                |> asTest "should return the initial quantity when applying a 'full' split"
            , Split.half
                |> Split.applyToQuantity Mass.kilogram
                |> Expect.equal (Mass.kilograms 0.5)
                |> asTest "should return half of the quantity when applying a half split"
            ]
        , describe "divideBy"
            [ Split.zero
                |> Split.divideBy 123.45
                |> isInfinite
                |> Expect.equal True
                |> asTest "should return infinity when dividing by a 'zero' split"
            , Split.full
                |> Split.divideBy 123.45
                |> Expect.within (Expect.Absolute 0) 123.45
                |> asTest "should return the float when dividing by a 'full' split"
            , Split.fromFloat 0.5
                |> Result.map (Split.divideBy 123.45)
                |> Expect.equal (Ok 246.9)
                |> asTest "should return double the float when dividing by a 0.5 split"
            ]
        , describe "decoder"
            [ "0.12"
                |> Decode.decodeString Split.decodeFloat
                |> Result.mapError Decode.errorToString
                |> Expect.equal (Split.fromFloat 0.12)
                |> asTest "should provide a decoder"
            ]
        , describe "encode"
            [ Split.fromFloat 0.12
                |> Result.map Split.encodeFloat
                |> Result.map (Encode.encode 0)
                |> Expect.equal (Ok "0.12")
                |> asTest "should provide an encoder"
            , Split.fromFloat 0.9280000000000002
                |> Result.map Split.encodeFloat
                |> Result.map (Encode.encode 0)
                |> Expect.equal (Ok "0.928")
                |> asTest "should encode a percent round-trip as the original ratio"
            , Split.fromPercent 92.8
                |> Result.map Split.encodeFloat
                |> Result.map (Encode.encode 0)
                |> Expect.equal (Ok "0.928")
                |> asTest "should encode a typed 92.8% as the ratio 0.928"
            ]
        , describe "rounded ratio"
            [ Split.fromFloat 0.9280000000000002
                |> Expect.equal (Split.fromFloat 0.928)
                |> asTest "should round a ratio to 6 decimal places"
            , Split.fromPercent 92.8
                |> Expect.equal (Split.fromFloat 0.928)
                |> asTest "should store a typed 92.8% as a 0.928 ratio‹"
            , Split.fromPercent 7.2
                |> Expect.equal (Split.fromFloat 0.072)
                |> asTest "should store a typed 7.2% as a 0.072 ratio "
            , Split.fromFloat 0.928
                |> Result.map Split.toPercentValueString
                |> Expect.equal (Ok "92.8")
                |> asTest "should render the percent without binary noise"
            , Split.fromPercent 7.2
                |> Result.map Split.toPercentValueString
                |> Expect.equal (Ok "7.2")
                |> asTest "should render a typed 7.2% as 7.2"
            ]
        ]
