module Data.FormatTest exposing (..)

import Data.Format as DataFormat
import Expect
import Mass
import Quantity
import Test exposing (..)
import TestUtils exposing (it)


suite : Test
suite =
    describe "Data.Format"
        [ describe "formatFloat"
            [ 0
                |> DataFormat.float 99
                |> Expect.equal "0"
                |> it "should format zero"
            , 5
                |> DataFormat.float 2
                |> Expect.equal "5"
                |> it "should format an integer with no decimals"
            , 5.02
                |> DataFormat.float 2
                |> Expect.equal "5,02"
                |> it "should not format a float rounding it at a specific number of decimals"
            , 0.502
                |> DataFormat.float 2
                |> Expect.equal "0,50"
                |> it "should not format a float < 1 rounding it at a specific number of decimals"
            , 0.0502
                |> DataFormat.float 2
                |> Expect.equal "0,05"
                |> it "should not format a float < 0.1 rounding it at a specific number of decimals"
            , 0.00502
                |> DataFormat.float 2
                |> Expect.equal "5,02e-3"
                |> it "should format a float < 0.01 rounding it at a specific number of decimals"
            , 0.000502
                |> DataFormat.float 2
                |> Expect.equal "5,02e-4"
                |> it "should format a float < 0.001 in scientific notation (E-3)"
            , 0.000000502
                |> DataFormat.float 2
                |> Expect.equal "5,02e-7"
                |> it "should format a float < 0.000001 in scientific notation (E-6)"
            , 0.000000000502
                |> DataFormat.float 2
                |> Expect.equal "5,02e-10"
                |> it "should format a float < 0.000000001 in scientific notation (E-9)"
            , -5.02
                |> DataFormat.float 2
                |> Expect.equal "-5,02"
                |> it "should not format a negative float in scientific notation"
            , -0.000000000502
                |> DataFormat.float 2
                |> Expect.equal "-5,02e-10"
                |> it "should format a negative float in scientific notation"
            , 105
                |> DataFormat.float 2
                |> Expect.equal "105"
                |> it "should not format a number > 100 to provided decimal precision"
            , (1 / 0)
                |> DataFormat.float 2
                |> Expect.equal "∞"
                |> it "should format positive Infinity"
            , (-1 / 0)
                |> DataFormat.float 2
                |> Expect.equal "-∞"
                |> it "should format negative Infinity"
            , Quantity.infinity
                |> Quantity.multiplyBy 0
                |> Quantity.toFloat
                |> DataFormat.float 2
                |> Expect.equal "N/A"
                |> it "should format NaN"
            ]
        , describe "Format.roundedMassShare"
            [ DataFormat.roundedMassShare 2 (Mass.kilograms 0.5) (Mass.kilograms 1)
                |> Expect.equal 50
                |> it "should be below 100 when the finished mass is lighter than the target"
            , DataFormat.roundedMassShare 2 (Mass.kilograms 1.5) (Mass.kilograms 1.5)
                |> Expect.equal 100
                |> it "should be 100 when the finished mass matches the target"
            , DataFormat.roundedMassShare 2 (Mass.kilograms 0.99996) (Mass.kilograms 1)
                |> Expect.equal 100
                |> it "should round 99.996 to 100 so the share matches the displayed percentage"
            , DataFormat.roundedMassShare 2 (Mass.kilograms 0.190809) (Mass.kilograms 0.191)
                |> Expect.equal 100
                |> it "should be 100 when both masses display as 0,191 kg"
            , DataFormat.roundedMassShare 2 (Mass.kilograms 1.5) (Mass.kilograms 1)
                |> Expect.equal 150
                |> it "should be above 100 when the finished mass is heavier than the target"
            , DataFormat.roundedMassShare 3 (Mass.kilograms 1.5) (Mass.kilograms 1)
                |> Expect.equal 150
                |> it "should be above 100 when the finished mass is heavier than the target 2"
            ]
        ]
