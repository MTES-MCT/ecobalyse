module Data.Generic exposing
    ( compute
    , toStagesImpacts
    )

import Data.Db exposing (Db)
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Query as Query
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Stages as Stages
import Quantity


compute : Requirements Db -> Query.Query -> Result String LifeCycle
compute requirements =
    Query.validate requirements
        >> Result.andThen (LifeCycle.compute requirements)


toStagesImpacts : Definition.Trigram -> LifeCycle -> ImpactSet.StagesImpacts
toStagesImpacts trigram lifeCycle =
    let
        stages =
            LifeCycle.stagesImpacts lifeCycle
                |> Stages.map (Maybe.map (ImpactSet.getImpact trigram))
    in
    -- The API reports complements separately. Only the charts group microfibers with materials.
    case ( trigram, (Results.extractComplementsImpacts lifeCycle.production).microfibers ) of
        ( Definition.Ecs, Just microfibers ) ->
            { stages | materials = Maybe.map (Quantity.plus (ImpactSet.getImpact Definition.Ecs microfibers)) stages.materials }

        _ ->
            stages
