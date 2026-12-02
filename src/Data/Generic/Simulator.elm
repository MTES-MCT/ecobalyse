module Data.Generic.Simulator exposing
    ( compute
    , toStagesImpacts
    )

import Data.Db exposing (Db)
import Data.Generic as Generic
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Query as Query
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Stages as Stages


compute : Generic.Requirements Db -> Query.Query -> Result String LifeCycle
compute requirements =
    Query.validateQuery requirements
        >> Result.andThen (LifeCycle.compute requirements)


toStagesImpacts : Definition.Trigram -> LifeCycle -> ImpactSet.StagesImpacts
toStagesImpacts trigram =
    LifeCycle.stagesImpacts
        >> Stages.map (Maybe.map (ImpactSet.getImpact trigram))
