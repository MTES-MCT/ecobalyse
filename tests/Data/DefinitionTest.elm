module Data.DefinitionTest exposing (..)

import Data.Impact.Definition as Definition
import Expect
import Set
import Test exposing (..)
import TestUtils exposing (suiteWithDb)


sumDefinitions : Definition.Trigrams Int -> Int
sumDefinitions =
    Definition.foldl (\_ a b -> a + b) 0


suite : Test
suite =
    suiteWithDb "Data.Impact.Definition"
        (\db ->
            [ test "There are 20 impact trigrams" <|
                \() ->
                    Definition.trigrams
                        |> List.length
                        |> Expect.equal 20
            , test "There are 20 unique impact definitions and trigrams" <|
                \() ->
                    Definition.trigrams
                        |> List.map ((\trigram -> Definition.get trigram db.definitions) >> .trigram >> Definition.toString)
                        |> Set.fromList
                        |> Set.size
                        |> Expect.equal (List.length Definition.trigrams)
            , test "There's a string for each trigram and a trigram for each string" <|
                \() ->
                    Definition.trigrams
                        |> List.map Definition.toString
                        |> List.filterMap (Definition.toTrigram >> Result.toMaybe)
                        |> List.length
                        |> Expect.equal (List.length Definition.trigrams)
            , test "init will set all the fields to the same value" <|
                \() ->
                    Definition.init 0
                        |> sumDefinitions
                        |> Expect.equal 0
            , test "map will apply a function to all the fields" <|
                \() ->
                    Definition.init 0
                        |> Definition.map (\_ a -> a + 1)
                        |> Expect.equal (Definition.init 1)
            , test "update will change only one field" <|
                \() ->
                    Definition.init 0
                        |> Definition.update Definition.Acd ((+) 1)
                        |> sumDefinitions
                        |> Expect.equal 1
            , test "get will retrive the value of a field" <|
                \() ->
                    Definition.init 0
                        |> Definition.update Definition.Acd ((+) 1)
                        |> (\definitions -> (\trigram -> Definition.get trigram definitions) Definition.Acd)
                        |> Expect.equal 1
            , test "filter will zero all the values for fields filtered out" <|
                \() ->
                    Definition.init 1
                        |> Definition.filter ((==) Definition.Acd) (always 0)
                        |> sumDefinitions
                        |> Expect.equal 1
            , test "there are 20 impacts in total" <|
                \() ->
                    Definition.toList db.definitions
                        |> List.length
                        |> Expect.equal 20
            , test "There are exactly one aggregated scores" <|
                \() ->
                    Definition.init 1
                        |> Definition.filter Definition.isAggregate (always 0)
                        |> sumDefinitions
                        |> Expect.equal 1
            ]
        )
