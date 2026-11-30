module Data.Textile.FormulaTest exposing (..)

import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Split as Split
import Data.Textile.Formula as Formula
import Data.Textile.MakingComplexity as MakingComplexity
import Data.Unit as Unit
import Energy
import Expect
import Mass exposing (Mass)
import Quantity
import Test exposing (..)
import TestUtils exposing (suiteWithDb)


kg : Float -> Mass
kg =
    Mass.kilograms


suite : Test
suite =
    suiteWithDb "Data.Formula"
        (\db ->
            let
                sampleProcess =
                    db.textile.wellKnown.fading

                defaultImpacts =
                    ImpactSet.empty
                        |> ImpactSet.update db.definitions Definition.Cch Quantity.zero
                        |> ImpactSet.update db.definitions Definition.Fwe Quantity.zero
            in
            [ describe "Formula.genericWaste"
                [ test "should compute generic waste using input waste ratio" <|
                    \() ->
                        kg 1
                            |> Formula.genericWaste (Unit.qtyVariationRatio 0.5)
                            |> Expect.equal { mass = kg 2, waste = kg 1 }
                ]
            , describe "Formula.makingDeadStock"
                [ test "should compute deadstock from deadstock data" <|
                    \() ->
                        kg 1
                            |> Formula.makingDeadStock Split.half
                            |> Expect.equal { mass = kg 2, deadstock = kg 1 }
                ]
            , describe "Formula.makingImpact"
                (let
                    res =
                        kg 1
                            |> Formula.makingImpacts
                                defaultImpacts
                                { makingComplexity = MakingComplexity.Medium
                                , fadingProcess = Nothing
                                , countryElecProcess =
                                    { sampleProcess
                                        | impacts =
                                            ImpactSet.empty
                                                |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 0.5)
                                                |> ImpactSet.update db.definitions Definition.Fwe (Impact.fromFloat 1.5)
                                    }
                                , countryHeatProcess =
                                    { sampleProcess
                                        | impacts =
                                            ImpactSet.empty
                                                |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 0.5)
                                                |> ImpactSet.update db.definitions Definition.Fwe (Impact.fromFloat 1.5)
                                    }
                                }
                 in
                 [ test "should compute Making stage cch from process and country data" <|
                    \() ->
                        res.impacts
                            |> ImpactSet.getImpact Definition.Cch
                            |> Impact.toFloat
                            |> Expect.within (Expect.Absolute 0.01) 0.435
                 , test "should compute Making stage fwe from process and country data" <|
                    \() ->
                        res.impacts
                            |> ImpactSet.getImpact Definition.Fwe
                            |> Impact.toFloat
                            |> Expect.within (Expect.Absolute 0.01) 1.305
                 , test "should compute Making stage kwh from process and country data" <|
                    \() ->
                        res.kwh
                            |> Energy.inKilowattHours
                            |> Expect.within (Expect.Absolute 0.01) 0.87
                 ]
                )
            , describe "Formula.weavingImpact"
                (let
                    res =
                        Formula.weavingImpacts
                            defaultImpacts
                            { countryElecProcess =
                                { sampleProcess
                                    | impacts =
                                        ImpactSet.empty
                                            |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 8.13225e-2)
                                            |> ImpactSet.update db.definitions Definition.Fwe (Impact.fromFloat 3.26897e-8)
                                }
                            , outputMass = kg 0.478
                            , pickingElec = 1
                            , surfaceMass = Unit.gramsPerSquareMeter 180
                            , yarnSize = Unit.yarnSizeKilometersPerKg 45
                            }
                 in
                 [ test "should compute Fabric stage picking" <|
                    \() ->
                        res.picking
                            |> Expect.equal (Just (Unit.pickPerMeter 9958))

                 --  , res.impacts
                 --     |> Impact.getImpact (Definition.Cch)
                 --     |> Impact.toFloat
                 --     |> Expect.within (Expect.Absolute 0.01) 0.8
                 --     |> asTest "should compute Fabric stage cch impact"
                 --  , res.impacts
                 --     |> Impact.getImpact (Definition.Fwe)
                 --     |> Impact.toFloat
                 --     |> Expect.within (Expect.Absolute 0.01) 4
                 --     |> asTest "should compute Fabric stage fwe impact"
                 --  , res.kwh
                 --     |> Energy.inKilowattHours
                 --     |> Expect.within (Expect.Absolute 0.01) 8
                 --     |> asTest "should compute Fabric stage elec"
                 ]
                )
            , describe "Formula.knittingImpact"
                (let
                    res =
                        kg 1
                            |> Formula.knittingImpacts
                                defaultImpacts
                                { elec = Energy.kilowattHours 5
                                , countryElecProcess =
                                    { sampleProcess
                                        | impacts =
                                            ImpactSet.empty
                                                |> ImpactSet.update db.definitions Definition.Cch (Impact.fromFloat 0.2)
                                                |> ImpactSet.update db.definitions Definition.Fwe (Impact.fromFloat 0.5)
                                    }
                                }
                 in
                 [ test "should compute KnittingWeaving stage cch from process and product data" <|
                    \() ->
                        res.impacts
                            |> ImpactSet.getImpact Definition.Cch
                            |> Impact.toFloat
                            |> Expect.within (Expect.Absolute 0.01) 1
                 , test "should compute KnittingWeaving stage fwe from process and product data" <|
                    \() ->
                        res.impacts
                            |> ImpactSet.getImpact Definition.Fwe
                            |> Impact.toFloat
                            |> Expect.within (Expect.Absolute 0.01) 2.5
                 , test "should compute KnittingWeaving stage kwh from process and product data" <|
                    \() ->
                        res.kwh
                            |> Energy.inKilowattHours
                            |> Expect.within (Expect.Absolute 0.01) 5
                 ]
                )
            ]
        )
