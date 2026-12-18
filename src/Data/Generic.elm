module Data.Generic exposing
    ( compute
    , toStagesImpacts
    )

import Data.Db exposing (Db)
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Query as Query
import Data.Generic.Requirements exposing (Requirements)
import Data.Generic.Results as Results
import Data.Impact as Impact
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Stages as Stages
import Quantity


compute : Requirements Db -> Query.Query -> Result String LifeCycle
compute requirements =
    Query.validate requirements
        >> Result.andThen (LifeCycle.compute requirements)


{-| Impacts grouped by lifecycle stages, used by the comparator chart.

Note: In this chart, microfibers are added to the materials impact (unlike in the API,
where complements are in a dedicated field).

-}
toStagesImpacts : Definition.Trigram -> LifeCycle -> ImpactSet.StagesImpacts
toStagesImpacts trigram lifeCycle =
    let
        stages =
            LifeCycle.stagesImpacts lifeCycle
                |> Stages.map (Maybe.map (ImpactSet.getImpact trigram))

        microfibersImpact =
            (Results.extractComplementsImpacts lifeCycle.production).microfibers
    in
    case ( trigram, microfibersImpact ) of
        ( Definition.Ecs, Just microfibers ) ->
            { stages
                | materials =
                    stages.materials
                        |> Maybe.withDefault Impact.none
                        |> Quantity.plus (ImpactSet.getImpact Definition.Ecs microfibers)
                        |> Just
            }

        _ ->
            stages
