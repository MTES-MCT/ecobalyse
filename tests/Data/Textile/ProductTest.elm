module Data.Textile.ProductTest exposing (..)

import Data.Textile.Product as Product
import Duration
import Expect
import Test exposing (..)


suite : Test
suite =
    describe "Data.Product"
        [ describe "customDaysOfWear"
            [ test "should compute custom number of days of wear" <|
                \() ->
                    Product.customDaysOfWear { daysOfWear = Duration.days 100, wearsPerCycle = 20 }
                        |> Expect.equal 5
            ]
        ]
