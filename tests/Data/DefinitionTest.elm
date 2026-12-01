module Data.DefinitionTest exposing (..)

import Data.Impact.Definition as Definition
import Expect
import Set
import Test exposing (..)
import TestUtils exposing (it, suiteWithDb)


sumDefinitions : Definition.Trigrams Int -> Int
sumDefinitions =
    Definition.foldl (\_ a b -> a + b) 0


suite : Test
suite =
    suiteWithDb "Data.Impact.Definition"
        (\db ->
            [ Definition.trigrams
                |> List.length
                |> Expect.equal 20
                |> it "There are 20 impact trigrams"
            , Definition.trigrams
                |> List.map ((\trigram -> Definition.get trigram db.definitions) >> .trigram >> Definition.toString)
                |> Set.fromList
                |> Set.size
                |> Expect.equal (List.length Definition.trigrams)
                |> it "There are 20 unique impact definitions and trigrams"
            , Definition.trigrams
                |> List.map Definition.toString
                |> List.filterMap (Definition.toTrigram >> Result.toMaybe)
                |> List.length
                |> Expect.equal (List.length Definition.trigrams)
                |> it "There's a string for each trigram and a trigram for each string"
            , Definition.init 0
                |> sumDefinitions
                |> Expect.equal 0
                |> it "init will set all the fields to the same value"
            , Definition.init 0
                |> Definition.map (\_ a -> a + 1)
                |> Expect.equal (Definition.init 1)
                |> it "map will apply a function to all the fields"
            , Definition.init 0
                |> Definition.update Definition.Acd ((+) 1)
                |> sumDefinitions
                |> Expect.equal 1
                |> it "update will change only one field"
            , Definition.init 0
                |> Definition.update Definition.Acd ((+) 1)
                |> (\definitions -> (\trigram -> Definition.get trigram definitions) Definition.Acd)
                |> Expect.equal 1
                |> it "get will retrive the value of a field"
            , Definition.init 1
                |> Definition.filter ((==) Definition.Acd) (always 0)
                |> sumDefinitions
                |> Expect.equal 1
                |> it "filter will zero all the values for fields filtered out"
            , Definition.toList db.definitions
                |> List.length
                |> Expect.equal 20
                |> it "there are 20 impacts in total"
            , Definition.init 1
                |> Definition.filter Definition.isAggregate (always 0)
                |> sumDefinitions
                |> Expect.equal 1
                |> it "There are exactly one aggregated scores"
            ]
        )
