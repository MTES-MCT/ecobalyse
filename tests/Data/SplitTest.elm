module Data.SplitTest exposing (..)

import Data.Split as Split
import Expect
import Json.Decode as Decode
import Json.Encode as Encode
import Mass
import Quantity
import Result.Extra as RE
import Test exposing (..)


suite : Test
suite =
    describe "Data.Split"
        [ describe "fromFloat constructor"
            [ test "should return an error if the split is less than 0" <|
                \() ->
                    -0.1
                        |> Split.fromFloat
                        |> Expect.equal (Err "Cette proportion doit être comprise entre 0 et 1 inclus (ici\u{202F}: -0.1)")
            , test "should return an error if the split is greater than 1" <|
                \() ->
                    1.1
                        |> Split.fromFloat
                        |> Expect.equal (Err "Cette proportion doit être comprise entre 0 et 1 inclus (ici\u{202F}: 1.1)")
            , test "should provide a float constructor and extractor" <|
                \() ->
                    0.12
                        |> Split.fromFloat
                        |> Result.map Split.toFloat
                        |> Expect.equal (Ok 0.12)
            , test "should accept a ratio slightly above 1 when rounding brings it back in range" <|
                \() ->
                    1.0000001
                        |> Split.fromFloat
                        |> Expect.equal (Ok Split.full)
            , test "should accept a ratio slightly below 0 when rounding brings it back in range" <|
                \() ->
                    -0.0000001
                        |> Split.fromFloat
                        |> Expect.equal (Ok Split.zero)
            , test "should round a third to 6 decimal places" <|
                \() ->
                    (1 / 3)
                        |> Split.fromFloat
                        |> Expect.equal (Split.fromFloat 0.333333)
            ]
        , describe "fromBoundedFloat constructor"
            [ test "should return an error if the split is greater than min possible value" <|
                \() ->
                    0.1
                        |> Split.fromBoundedFloat 0.2 1
                        |> Expect.equal (Err "Cette proportion doit être comprise entre 0.2 et 1 inclus (ici\u{202F}: 0.1)")
            , test "should return an error if the split is greater than max possible value" <|
                \() ->
                    0.9
                        |> Split.fromBoundedFloat 0 0.8
                        |> Expect.equal (Err "Cette proportion doit être comprise entre 0 et 0.8 inclus (ici\u{202F}: 0.9)")
            , test "should accept a bounded ratio that rounds back onto the max" <|
                \() ->
                    0.8000001
                        |> Split.fromBoundedFloat 0 0.8
                        |> Expect.equal (Split.fromFloat 0.8)
            ]
        , describe "fromPercent constructor"
            [ test "should provide a percent constructor and extractor" <|
                \() ->
                    12
                        |> Split.fromPercent
                        |> Result.map Split.toPercent
                        |> Expect.equal (Ok 12)
            , test "should apply floating-point precision tolerance" <|
                \() ->
                    ((0.928 * 100) + (0.072 * 100))
                        -- 100.00000000000001 : Float
                        |> Split.fromPercent
                        |> Result.map Split.toPercent
                        |> Expect.equal (Ok 100)
            , test "should accept the percents stored for 0.928 and 0.072" <|
                \() ->
                    [ 0.928, 0.072 ]
                        |> List.map (Split.fromFloat >> Result.map Split.toPercent)
                        |> List.filterMap Result.toMaybe
                        |> List.sum
                        |> Split.fromPercent
                        |> Expect.equal (Ok Split.full)
            , test "should return an error if the percent is greater than 100" <|
                \() ->
                    100.1
                        |> Split.fromPercent
                        |> Expect.equal (Err "Une part (en pourcentage) doit être comprise entre 0 et 100 inclus (ici\u{202F}: 100.1)")
            , test "should return an error if the percent is less than 0" <|
                \() ->
                    -0.1
                        |> Split.fromPercent
                        |> Expect.equal (Err "Une part (en pourcentage) doit être comprise entre 0 et 100 inclus (ici\u{202F}: -0.1)")
            ]
        , describe "toFloatString"
            [ test "should return a float string representation" <|
                \() ->
                    0.12
                        |> Split.fromFloat
                        |> Result.map Split.toFloatString
                        |> Expect.equal (Ok "0.12")
            ]
        , describe "toPercentString"
            [ test "should return a percent string representation" <|
                \() ->
                    0.12
                        |> Split.fromFloat
                        |> Result.map (Split.toPercentString 0)
                        |> Expect.equal (Ok "12")
            , test "should return a percent string representation with decimals" <|
                \() ->
                    0.1234
                        |> Split.fromFloat
                        |> Result.map (Split.toPercentString 2)
                        |> Expect.equal (Ok "12,34")
            , test "should return a percent string representation with decimals and trailing zeroes" <|
                \() ->
                    0.12
                        |> Split.fromFloat
                        |> Result.map (Split.toPercentString 2)
                        |> Expect.equal (Ok "12,00")
            ]
        , describe "complement"
            [ test "should find the complement of a '0' split is '1'" <|
                \() ->
                    Split.zero
                        |> Split.complement
                        |> Expect.equal Split.full
            , test "should find the complement of a '1' split is '0'" <|
                \() ->
                    Split.full
                        |> Split.complement
                        |> Expect.equal Split.zero
            , test "should find the complement of a '0.3' split is '0.7'" <|
                \() ->
                    Split.fromFloat 0.3
                        |> Result.map Split.complement
                        |> Expect.equal (Split.fromFloat 0.7)
            , test "should round the complement of 0.928 to 0.072" <|
                \() ->
                    Split.fromFloat 0.928
                        |> Result.map Split.complement
                        |> Expect.equal (Split.fromFloat 0.072)
            ]
        , describe "apply"
            [ test "should return infinity when applying a 'zero' split" <|
                \() ->
                    Split.zero
                        |> Split.apply 123.45
                        |> Expect.equal 0
            , test "should return the float when applying a 'full' split" <|
                \() ->
                    Split.full
                        |> Split.apply 123.45
                        |> Expect.within (Expect.Absolute 0) 123.45
            , test "should return half of the float when applying a 0.5 split" <|
                \() ->
                    Split.fromFloat 0.5
                        |> Result.map (Split.apply 123.45)
                        |> Expect.equal (Ok 61.725)
            ]
        , describe "applyToQuantity"
            [ test "should return an empty quantity when applying a 'zero' split" <|
                \() ->
                    Split.zero
                        |> Split.applyToQuantity Mass.kilogram
                        |> Expect.equal Quantity.zero
            , test "should return the initial quantity when applying a 'full' split" <|
                \() ->
                    Split.full
                        |> Split.applyToQuantity Mass.kilogram
                        |> Expect.equal Mass.kilogram
            , test "should return half of the quantity when applying a half split" <|
                \() ->
                    Split.half
                        |> Split.applyToQuantity Mass.kilogram
                        |> Expect.equal (Mass.kilograms 0.5)
            ]
        , describe "assemble"
            [ test "should accept a list of splits summing to exactly 100%" <|
                \() ->
                    [ Split.zero, Split.full ]
                        |> Split.assemble
                        |> Expect.ok
            , test "should reject a list of splits < 100%" <|
                \() ->
                    [ Split.zero, Split.tenth ]
                        |> Split.assemble
                        |> Expect.err
            , test "should reject a list of splits exceeding 100%" <|
                \() ->
                    [ Split.full, Split.full ]
                        |> Split.assemble
                        |> Expect.err
            , test "should accept a list of splits summing to 100% with float precision error" <|
                \() ->
                    [ Split.fromFloat (1 / 3), Split.fromFloat (1 / 3), Split.fromFloat (1 / 3) ]
                        |> RE.combine
                        |> Result.andThen Split.assemble
                        |> Expect.equal (Ok Split.full)
            , test "should accept 60% + 30% + 10%" <|
                \() ->
                    [ Split.sixty, Split.thirty, Split.tenth ]
                        |> Split.assemble
                        |> Expect.ok
            ]
        , describe "divideBy"
            [ test "should return infinity when dividing by a 'zero' split" <|
                \() ->
                    Split.zero
                        |> Split.divideBy 123.45
                        |> isInfinite
                        |> Expect.equal True
            , test "should return the float when dividing by a 'full' split" <|
                \() ->
                    Split.full
                        |> Split.divideBy 123.45
                        |> Expect.within (Expect.Absolute 0) 123.45
            , test "should return double the float when dividing by a 0.5 split" <|
                \() ->
                    Split.fromFloat 0.5
                        |> Result.map (Split.divideBy 123.45)
                        |> Expect.equal (Ok 246.9)
            ]
        , describe "fromBool"
            [ test "should return a full split when given true" <|
                \() ->
                    True
                        |> Split.fromBool
                        |> Expect.equal Split.full
            , test "should return a zero split when given false" <|
                \() ->
                    False
                        |> Split.fromBool
                        |> Expect.equal Split.zero
            ]
        , describe "decoder"
            [ test "should provide a decoder" <|
                \() ->
                    "0.12"
                        |> Decode.decodeString Split.decodeFloat
                        |> Result.mapError Decode.errorToString
                        |> Expect.equal (Split.fromFloat 0.12)
            ]
        , describe "encode"
            [ test "should provide an encoder" <|
                \() ->
                    Split.fromFloat 0.12
                        |> Result.map Split.encodeFloat
                        |> Result.map (Encode.encode 0)
                        |> Expect.equal (Ok "0.12")
            , test "should encode a percent round-trip as the original ratio" <|
                \() ->
                    Split.fromFloat 0.9280000000000002
                        |> Result.map Split.encodeFloat
                        |> Result.map (Encode.encode 0)
                        |> Expect.equal (Ok "0.928")
            , test "should encode a typed 92.8% as the ratio 0.928" <|
                \() ->
                    Split.fromPercent 92.8
                        |> Result.map Split.encodeFloat
                        |> Result.map (Encode.encode 0)
                        |> Expect.equal (Ok "0.928")
            ]
        , describe "rounded ratio"
            [ test "should round a ratio to 6 decimal places" <|
                \() ->
                    Split.fromFloat 0.9280000000000002
                        |> Expect.equal (Split.fromFloat 0.928)
            , test "should store a typed 92.8% as a 0.928 ratio" <|
                \() ->
                    Split.fromPercent 92.8
                        |> Expect.equal (Split.fromFloat 0.928)
            , test "should store a typed 7.2% as a 0.072 ratio" <|
                \() ->
                    Split.fromPercent 7.2
                        |> Expect.equal (Split.fromFloat 0.072)
            , test "should render the percent without binary noise" <|
                \() ->
                    Split.fromFloat 0.928
                        |> Result.map Split.toPercentValueString
                        |> Expect.equal (Ok "92.8")
            , test "should render a typed 7.2% as 7.2" <|
                \() ->
                    Split.fromPercent 7.2
                        |> Result.map Split.toPercentValueString
                        |> Expect.equal (Ok "7.2")
            ]
        ]
