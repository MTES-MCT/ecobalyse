module Data.UnitTest exposing (..)

import Data.Impact as Impact exposing (Impact)
import Data.Split as Split
import Data.Unit as Unit
import Energy
import Expect exposing (Expectation)
import Json.Decode as Decode
import Length
import Mass
import Test exposing (..)


expectImpactFloat : Float -> Impact -> Expectation
expectImpactFloat value =
    Impact.toFloat >> Expect.within (Expect.Absolute 0.01) value


suite : Test
suite =
    describe "Data.Unit"
        [ describe "Impact"
            [ describe "Unit.impactFromFloat"
                [ test "should convert impact to float and the other way around" <|
                    \() ->
                        Impact.fromFloat 1
                            |> Impact.toFloat
                            |> Expect.equal 1
                ]
            , describe "Impact.aggregateScore"
                [ test "should compute impact aggregate score (1, 1)" <|
                    \() ->
                        Impact.fromFloat 1
                            |> Impact.aggregateScore (Impact.fromFloat 1) Split.full
                            |> Expect.equal (Impact.fromFloat 1000000)
                , test "should compute impact aggregate score (1, 0.5)" <|
                    \() ->
                        Impact.fromFloat 1
                            |> Impact.aggregateScore (Impact.fromFloat 2) Split.half
                            |> Expect.equal (Impact.fromFloat 250000)
                , test "should compute impact aggregate score (0.25, 0.75)" <|
                    \() ->
                        Impact.fromFloat 1
                            |> Impact.aggregateScore (Impact.fromFloat 0.25) (Split.fromFloat 0.75 |> Result.withDefault Split.zero)
                            |> Expect.equal (Impact.fromFloat 3000000)
                ]
            , describe "Unit.forKg"
                [ test "should compute impact for mass" <|
                    \() ->
                        Mass.kilograms 0.17
                            |> Unit.forKg (Impact.fromFloat 0.2)
                            |> Expect.equal (Impact.fromFloat 0.034)
                , test "should compute impact for mass from other scale unit" <|
                    \() ->
                        Mass.grams 170
                            |> Unit.forKg (Impact.fromFloat 0.2)
                            |> Expect.equal (Impact.fromFloat 0.034)
                , test "should compute negative impact for mass" <|
                    \() ->
                        Mass.grams 170
                            |> Unit.forKg (Impact.fromFloat -0.2)
                            |> Expect.equal (Impact.fromFloat -0.034)
                ]
            , describe "Unit.forKgAndDistance"
                [ test "should compute impact for mass and distance" <|
                    \() ->
                        Mass.kilograms 1
                            |> Unit.forKgAndDistance (Impact.fromFloat 0.2) (Length.kilometers 2000)
                            |> Expect.equal (Impact.fromFloat 0.4)
                ]
            , describe "Unit.forKWh"
                [ test "should compute impact for energy expressed in KWh" <|
                    \() ->
                        Energy.kilowattHours 1
                            |> Unit.forKWh (Impact.fromFloat 0.2)
                            |> expectImpactFloat 0.2
                ]
            , describe "Unit.forMJ"
                [ test "should compute impact for energy expressed in MJ" <|
                    \() ->
                        Energy.megajoules 1
                            |> Unit.forMJ (Impact.fromFloat 0.2)
                            |> expectImpactFloat 0.2
                ]
            , describe "Unit.ratioedForKg"
                [ test "should compute impact from ratioed impact and mass" <|
                    \() ->
                        Mass.kilograms 1
                            |> Unit.ratioedForKg ( Impact.fromFloat 0.25, Impact.fromFloat 0.75 ) (Unit.Ratio 0.5)
                            |> expectImpactFloat 0.5
                ]
            , describe "Unit.ratioedForKWh"
                [ test "should compute impact from ratioed impact and energy in KWh" <|
                    \() ->
                        Energy.kilowattHours 1
                            |> Unit.ratioedForKWh ( Impact.fromFloat 0.25, Impact.fromFloat 0.75 ) (Unit.Ratio 0.5)
                            |> expectImpactFloat 0.5
                ]
            , describe "Unit.ratioedForMJ"
                [ test "should compute impact from ratioed impact and energy in MJ" <|
                    \() ->
                        Energy.megajoules 1
                            |> Unit.ratioedForMJ ( Impact.fromFloat 0.25, Impact.fromFloat 0.75 ) (Unit.Ratio 0.5)
                            |> expectImpactFloat 0.5
                ]
            , describe "Unit.decodeYarnSize"
                [ test "should decode an int yarnSize value" <|
                    \() ->
                        "27"
                            |> Decode.decodeString Unit.decodeYarnSize
                            |> Expect.equal (Ok (Unit.yarnSizeKilometersPerKg 27))
                , test "should decode a float yarnSize value" <|
                    \() ->
                        "27.04"
                            |> Decode.decodeString Unit.decodeYarnSize
                            |> Expect.equal (Ok (Unit.yarnSizeKilometersPerKg 27.04))
                ]
            ]
        ]
