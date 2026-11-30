module Data.Food.PreparationTest exposing (..)

import Data.Food.Preparation as Preparation
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Split as Split
import Energy
import Expect
import Mass
import Test exposing (..)
import TestUtils exposing (suiteWithDb)


suite : Test
suite =
    suiteWithDb "Data.Food.Preparation"
        (\{ food } ->
            [ describe "apply"
                [ test "compute impacts from applying a consumption preparation technique" <|
                    \() ->
                        { id = Preparation.Id "sample"
                        , name = "Sample"
                        , elec = ( Energy.kilowattHours 1, Split.half )
                        , heat = ( Energy.megajoules 1, Split.half )
                        , applyRawToCookedRatio = False
                        }
                            |> Preparation.apply food.wellKnown (Mass.kilograms 1)
                            |> ImpactSet.getImpact Definition.Ecs
                            |> Impact.toFloat
                            |> Expect.within (Expect.Absolute 0.001) 11.544
                ]
            ]
        )
