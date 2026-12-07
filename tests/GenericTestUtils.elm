module GenericTestUtils exposing
    ( createTestRequirements
    , extractEcsImpact
    , findProcessByLabel
    , findProcessByUuidString
    , findProductCategoryByLabel
    , getEcsImpact
    , nonExistentUuid
    , updateRequirementsProcess
    )

import Data.Db exposing (Db)
import Data.Generic.ProductCategory exposing (ProductCategory)
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results exposing (Results)
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process as Process exposing (Process)
import Data.Sector as Sector
import List.Extra as LE
import TestUtils


createTestRequirements : Db -> Requirements Db
createTestRequirements db =
    TestUtils.componentConfig db
        |> Result.map
            (\config ->
                { config = config
                , db = db
                , sector = Sector.Generic Sector.Object
                }
            )
        |> orCrash "test requirements"


orCrash : String -> Result String a -> a
orCrash name result =
    case result of
        Ok a ->
            a

        Err error ->
            Debug.todo ("Failed to set up '" ++ name ++ "':\n\n" ++ error)


extractEcsImpact : Results -> Float
extractEcsImpact =
    Results.extractImpacts >> getEcsImpact


findProcessByLabel : Requirements db -> String -> Result String Process
findProcessByLabel { db } label =
    db.processes
        |> List.filter (Process.getDisplayName >> (==) label)
        |> List.head
        |> Result.fromMaybe ("Procédé introuvable label=" ++ label)


findProcessByUuidString : Requirements db -> String -> Result String Process
findProcessByUuidString { db } idString =
    Process.idFromString idString
        |> Result.andThen (\uuid -> Process.findById uuid db.processes)


findProductCategoryByLabel : Requirements db -> String -> Result String ProductCategory
findProductCategoryByLabel { db } label =
    db.products
        |> List.filter (.label >> (==) label)
        |> List.head
        |> Result.fromMaybe ("Catégorie de produit introuvable label=" ++ label)


getEcsImpact : Impacts -> Float
getEcsImpact =
    ImpactSet.getImpact Definition.Ecs >> Impact.toFloat


{-| A test uuid we're pretty sure that doesn't exist in our datasets
-}
nonExistentUuid : String
nonExistentUuid =
    "5fad4e70-5736-552d-a686-97e4fb627c37"


updateRequirementsProcess : Process -> (Process -> Process) -> Requirements db -> Requirements db
updateRequirementsProcess { id } fn ({ db } as requirements) =
    { requirements
        | db = { db | processes = db.processes |> LE.updateIf (.id >> (==) id) fn }
    }
