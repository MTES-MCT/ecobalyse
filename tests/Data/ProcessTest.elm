module Data.ProcessTest exposing (..)

import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Process as Process
import Energy
import Expect
import Test exposing (..)
import TestUtils exposing (suiteWithDb)


suite : Test
suite =
    suiteWithDb "Data.Process"
        (\db ->
            [ TestUtils.suiteFromResult2 "impactsPerUnit"
                -- setup
                (db.processes |> List.head |> Result.fromMaybe "Empty processes db")
                (Country.findByCode CountryCode.france db.countries)
                -- test
                (\process france ->
                    [ test "should compute impacts per unit" <|
                        \() ->
                            { process
                                | elec = Energy.kilowattHours 1
                                , heat = Energy.megajoules 1
                                , impacts = ImpactSet.empty |> ImpactSet.update db.definitions Definition.Ecs (Impact.fromFloat 1)
                            }
                                |> Process.impactsPerUnit france
                                |> ImpactSet.getImpact Definition.Ecs
                                |> Impact.toFloat
                                |> Expect.greaterThan 0
                    ]
                )
            ]
        )
