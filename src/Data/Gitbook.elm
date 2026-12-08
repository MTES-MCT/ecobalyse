module Data.Gitbook exposing
    ( Path(..)
    , publicUrlFromPath
    )

import Data.Env as Env


type Path
    = FoodInediblePart -- Part non-comestible
    | FoodRawToCookedRatio -- Rapport cru/cuit alimentaire
    | TextileCircularFootprintFormula -- Circular Footprint Formula (CFF)
    | TextileComplementMicrofibers -- Complément textile microfibres
    | TextileEnnoblingCountriesAquaticPollution -- Pollution aquatique lors de l'ennoblissement par pays
    | TextileSpinning -- Filature textile


pathToString : Path -> String
pathToString path =
    case path of
        FoodInediblePart ->
            "alimentaire/part-non-comestible"

        FoodRawToCookedRatio ->
            "alimentaire/rapport-cru-cuit"

        TextileCircularFootprintFormula ->
            "textile/cycle-de-vie-des-produits-textiles/circular-footpring-formula-cff"

        TextileComplementMicrofibers ->
            "textile/complements-hors-acv/microfibres"

        TextileEnnoblingCountriesAquaticPollution ->
            "textile/etapes-du-cycle-de-vie/ennoblissement/inventaires-enrichis#pays-less-than-greater-than-taux-de-pollution-aquatique"

        TextileSpinning ->
            "textile/cycle-de-vie-des-produits-textiles/etape-2-fabrication-du-fil"


publicUrlFromPath : Path -> String
publicUrlFromPath =
    pathToString >> publicUrlFromString


publicUrlFromString : String -> String
publicUrlFromString path =
    Env.gitbookUrl ++ "/" ++ path
