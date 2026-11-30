module Data.Textile.EconomicsTest exposing (..)

import Data.Textile.Economics as Economics exposing (..)
import Data.Unit as Unit
import Expect
import Test exposing (..)


expectRatioEqual : Float -> Unit.Ratio -> Expect.Expectation
expectRatioEqual val =
    Unit.ratioToFloat
        >> Expect.within (Expect.Absolute 0.01) val


suite : Test
suite =
    describe "Data.Textile.Economics"
        [ describe "computeDurabilityIndex"
            [ test "should compute durability index" <|
                \() ->
                    Economics.computeNonPhysicalDurabilityIndex
                        { business = SmallBusiness
                        , numberOfReferences = 20000
                        , price = priceFromFloat 100
                        , repairCost = priceFromFloat 10
                        }
                        |> Unit.nonPhysicalDurabilityToFloat
                        |> Expect.within (Expect.Absolute 0.01) 1.06
            ]
        , describe "computeNumberOfReferencesIndex"
            ([ ( 1, 1 )
             , ( 500, 1 )
             , ( 750, 1 )
             , ( 1000, 1 )
             , ( 2000, 0.91 )
             , ( 3000, 0.83 )
             , ( 4500, 0.7 )
             , ( 7000, 0.5 )
             , ( 11500, 0.25 )
             , ( 16000, 0 )
             , ( 50000, 0 )
             , ( 100000, 0 )
             ]
                |> List.map
                    (\( n, expectedIndex ) ->
                        test ("should compute n=" ++ String.fromInt n) <|
                            \() ->
                                Economics.computeNumberOfReferencesIndex n
                                    |> expectRatioEqual expectedIndex
                    )
            )
        , describe "computeRepairCostIndex"
            [ describe "for TPE/PME"
                [ test "should compute lowest ratio" <|
                    \() ->
                        computeRepairCostIndex SmallBusiness (priceFromFloat 100) (priceFromFloat 90)
                            |> expectRatioEqual 0.054
                , test "should compute average ratio" <|
                    \() ->
                        computeRepairCostIndex SmallBusiness (priceFromFloat 100) (priceFromFloat 41.5)
                            |> expectRatioEqual 0.69
                , test "should compute highest ratio" <|
                    \() ->
                        computeRepairCostIndex SmallBusiness (priceFromFloat 100) (priceFromFloat 10)
                            |> expectRatioEqual 1
                ]
            , describe "for large businesses with service offerings"
                [ test "should compute lowest ratio" <|
                    \() ->
                        computeRepairCostIndex LargeBusinessWithServices (priceFromFloat 100) (priceFromFloat 90)
                            |> expectRatioEqual 0.36
                , test "should compute average ratio" <|
                    \() ->
                        computeRepairCostIndex LargeBusinessWithServices (priceFromFloat 100) (priceFromFloat 41.5)
                            |> expectRatioEqual 0.795
                , test "should compute highest ratio" <|
                    \() ->
                        computeRepairCostIndex LargeBusinessWithServices (priceFromFloat 100) (priceFromFloat 10)
                            |> expectRatioEqual 1
                ]
            , describe "for large businesses with no service offerings"
                [ test "should compute lowest ratio" <|
                    \() ->
                        computeRepairCostIndex LargeBusinessWithoutServices (priceFromFloat 100) (priceFromFloat 90)
                            |> expectRatioEqual 0.03
                , test "should compute average ratio" <|
                    \() ->
                        computeRepairCostIndex LargeBusinessWithoutServices (priceFromFloat 100) (priceFromFloat 41.5)
                            |> expectRatioEqual 0.46
                , test "should compute highest ratio" <|
                    \() ->
                        computeRepairCostIndex LargeBusinessWithoutServices (priceFromFloat 100) (priceFromFloat 10)
                            |> expectRatioEqual 0.67
                ]
            ]
        ]
