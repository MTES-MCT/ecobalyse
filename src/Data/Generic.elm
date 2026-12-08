module Data.Generic exposing
    ( compute
    , toStagesImpacts
    )

import Data.Db exposing (Db)
import Data.Generic.LifeCycle as LifeCycle exposing (LifeCycle)
import Data.Generic.Query as Query
import Data.Generic.Requirements exposing (Requirements)
import Data.Impact.Definition as Definition
import Data.ImpactSet as ImpactSet
import Data.Stages as Stages


compute : Requirements Db -> Query.Query -> Result String LifeCycle
compute requirements =
    Query.validate requirements
        >> Result.andThen (LifeCycle.compute requirements)


toStagesImpacts : Definition.Trigram -> LifeCycle -> ImpactSet.StagesImpacts
toStagesImpacts trigram =
    LifeCycle.stagesImpacts
        >> Stages.map (Maybe.map (ImpactSet.getImpact trigram))
