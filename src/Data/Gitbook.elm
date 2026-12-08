module Data.Gitbook exposing
    ( Path(..)
    , publicUrlFromPath
    )

import Data.Env as Env


type Path
    = FoodComplements -- Bonus et compléments hors-ACV
    | FoodDistribution -- Distribution
    | FoodInediblePart -- Part non-comestible
    | FoodIngredients -- Ingrédients alimentaires
    | FoodPackaging -- Emballages
    | FoodRawToCookedRatio -- Rapport cru/cuit alimentaire
    | FoodTransformation -- Transformation des ingrédients
    | FoodTransport -- Transport entre étapes
    | FoodUse -- Consommation
    | TextileCircularFootprintFormula -- Circular Footprint Formula (CFF)
    | TextileComplementMicrofibers -- Complément textile microfibres
    | TextileEnnoblingCountriesAquaticPollution -- Pollution aquatique lors de l'ennoblissement par pays
    | TextileSpinning -- Filature textile


pathToString : Path -> String
pathToString path =
    case path of
        FoodComplements ->
            "alimentaire/impacts-consideres/complements-hors-acv-en-construction"

        FoodDistribution ->
            "alimentaire/etapes-du-cycles-de-vie/vente-au-detail"

        FoodInediblePart ->
            "alimentaire/part-non-comestible"

        FoodIngredients ->
            "alimentaire/donnees"

        FoodPackaging ->
            "alimentaire/etapes-du-cycles-de-vie/emballage"

        FoodRawToCookedRatio ->
            "alimentaire/rapport-cru-cuit"

        FoodTransformation ->
            "alimentaire/etapes-du-cycles-de-vie/transformation"

        FoodTransport ->
            "alimentaire/transport"

        FoodUse ->
            "alimentaire/etapes-du-cycles-de-vie/consommation"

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
