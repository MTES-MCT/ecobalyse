module Data.Textile.FabricTest exposing (..)

import Data.Split as Split
import Data.Textile.Fabric as Fabric
import Data.Textile.MakingComplexity as MakingComplexity
import Expect
import Test exposing (..)


suite : Test
suite =
    describe "Data.Textile.Fabric"
        [ describe "getMakingComplexity"
            [ test "should retrieve a default making complexity" <|
                \() ->
                    Fabric.getMakingComplexity MakingComplexity.NotApplicable Nothing Nothing
                        |> Expect.equal MakingComplexity.NotApplicable
            , test "should retrieve a making complexity matching provided fabric" <|
                \() ->
                    Fabric.getMakingComplexity MakingComplexity.NotApplicable Nothing (Just Fabric.KnittingFullyFashioned)
                        |> Expect.equal MakingComplexity.VeryLow
            , test "should always retrieve provided custom complexity even when a fabric is provided" <|
                \() ->
                    Fabric.getMakingComplexity MakingComplexity.NotApplicable (Just MakingComplexity.VeryHigh) (Just Fabric.KnittingFullyFashioned)
                        |> Expect.equal MakingComplexity.VeryHigh
            , test "should retrieve provided custom complexity when no fabric is specified" <|
                \() ->
                    Fabric.getMakingComplexity MakingComplexity.NotApplicable (Just MakingComplexity.VeryHigh) Nothing
                        |> Expect.equal MakingComplexity.VeryHigh
            ]
        , describe "getMakingWaste"
            [ test "should retrieve a default making waste" <|
                \() ->
                    Fabric.getMakingWaste Split.twenty Nothing Nothing
                        |> Expect.equal Split.twenty
            , test "should retrieve a making waste matching provided fabric" <|
                \() ->
                    Fabric.getMakingWaste Split.twenty Nothing (Just Fabric.KnittingFullyFashioned)
                        |> Expect.equal Split.two
            , test "should always retrieve provided custom waste even when a fabric is provided" <|
                \() ->
                    Fabric.getMakingWaste Split.twenty (Just Split.zero) (Just Fabric.KnittingFullyFashioned)
                        |> Expect.equal Split.zero
            , test "should retrieve provided custom waste when no fabric is specified" <|
                \() ->
                    Fabric.getMakingWaste Split.twenty (Just Split.zero) Nothing
                        |> Expect.equal Split.zero
            ]
        ]
