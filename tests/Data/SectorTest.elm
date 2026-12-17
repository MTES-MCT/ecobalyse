module Data.SectorTest exposing (..)

import Data.Sector as Sector
import Expect
import Test exposing (..)


suite : Test
suite =
    describe "Data.Sector"
        [ describe "anyOf should filter records against any of passed sectors"
            [ test "test1" <|
                \() ->
                    [ { sectors = [ Sector.Food ] }, { sectors = [ Sector.Food, Sector.Textile ] } ]
                        |> Sector.anyOf [ Sector.Food ]
                        |> List.length
                        |> Expect.equal 2
            , test "test2" <|
                \() ->
                    [ { sectors = [ Sector.Textile ] }, { sectors = [ Sector.Food, Sector.Textile ] } ]
                        |> Sector.anyOf [ Sector.Food ]
                        |> List.length
                        |> Expect.equal 1
            , test "test3" <|
                \() ->
                    [ { sectors = [ Sector.Generic Sector.Object ] }, { sectors = [ Sector.Generic Sector.Object, Sector.Textile ] } ]
                        |> Sector.anyOf [ Sector.Food ]
                        |> List.length
                        |> Expect.equal 0
            ]
        , describe "allGeneric"
            [ test "matches the generic entries of all" <|
                \() ->
                    Sector.all
                        |> List.filterMap Sector.toGenericSector
                        |> Expect.equal Sector.allGeneric
            ]
        , describe "toLabel"
            [ test "labels the generic food sector as Produits alimentaires" <|
                \() ->
                    Sector.Generic Sector.Food2
                        |> Sector.toLabel
                        |> Expect.equal "Produits alimentaires"
            ]
        ]
