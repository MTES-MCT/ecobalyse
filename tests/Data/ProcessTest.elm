module Data.ProcessTest exposing (..)

import Data.Country as Country
import Data.Country.Code as CountryCode
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Process as Process
import Data.Process.Category as Category
import Data.Split as Split
import Energy
import Expect
import GenericTestUtils as GTU
import Test exposing (..)
import TestUtils exposing (db)


suite : Test
suite =
    describe "Data.Process"
        [ describe "impactsPerUnit"
            [ test "should compute impacts per unit" <|
                \() ->
                    let
                        process =
                            db.processes |> List.head |> Result.fromMaybe "Empty processes db" |> TestUtils.orCrash "process"

                        france =
                            Country.findByCode CountryCode.france db.countries |> TestUtils.orCrash "france"
                    in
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
        , describe "computeImpacts"
            [ test "should compute impacts per unit" <|
                \() ->
                    let
                        id =
                            Process.idFromString "97c209ec-7782-5a29-8c47-af7f17c82d11"
                                |> TestUtils.orCrash "id"

                        aquaticPollutionDependentProcess =
                            db.processes |> Process.findById id |> TestUtils.orCrash "process"

                        nonAquaticPollutionDependentProcess =
                            { aquaticPollutionDependentProcess | categories = List.filter (\category -> category /= Category.AquaticPollutionDependent) aquaticPollutionDependentProcess.categories }

                        requirements =
                            GTU.createTestRequirements db

                        heatProcess =
                            GTU.findProcessByLabel requirements "Mix chaleur (Europe)"
                                |> TestUtils.orCrash "heatProcess"

                        elecProcess =
                            GTU.findProcessByLabel requirements "Electricité basse tension, France"
                                |> TestUtils.orCrash "elecProcess"

                        withoutPollution =
                            Process.computeImpacts { elec = elecProcess, heat = heatProcess } Split.half nonAquaticPollutionDependentProcess

                        withPollution =
                            Process.computeImpacts { elec = elecProcess, heat = heatProcess } Split.half aquaticPollutionDependentProcess

                        toFloat =
                            ImpactSet.getImpact Definition.Ecs >> Impact.toFloat
                    in
                    toFloat withPollution
                        |> TestUtils.expectFloatMostlyEqual (1.5 * toFloat withoutPollution)
            ]
        ]
