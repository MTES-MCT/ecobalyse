module ReviewConfig exposing (config)

import NoDebug.TodoOrToString
import NoExposingEverything
import NoImportingEverything
import NoMissingTypeAnnotation
import NoUnsortedConstructors
import NoUnsortedRecordFields
import NoUnused.CustomTypeConstructorArgs
import NoUnused.CustomTypeConstructors
import NoUnused.Dependencies
import NoUnused.Exports
import NoUnused.Parameters
import NoUnused.Patterns
import NoUnused.Variables
import Review.Rule as Rule exposing (Rule)
import Simplify


config : List Rule
config =
    [ -- NoDebug
      NoDebug.TodoOrToString.rule
        |> Rule.ignoreErrorsForDirectories [ "tests/" ]

    -- Common
    , NoExposingEverything.rule
        |> Rule.ignoreErrorsForFiles
            [ "src/Data/Color.elm"
            , "src/Views/Icon.elm"
            ]
        |> Rule.ignoreErrorsForDirectories [ "tests/" ]
    , NoImportingEverything.rule
        [ "Html"
        , "Html.Attributes"
        , "Html.Events"
        , "Svg"
        , "Svg.Attributes"
        ]
        |> Rule.ignoreErrorsForDirectories [ "tests/" ]
    , NoMissingTypeAnnotation.rule
        |> Rule.ignoreErrorsForDirectories [ "tests/" ]
    , NoUnsortedRecordFields.rule
        |> Rule.ignoreErrorsForDirectories [ "tests/", "src/Page/" ]
        |> Rule.ignoreErrorsForFiles
            [ "src/Data/Generic/Config.elm"
            , "src/Data/Impact/Definition.elm"
            , "src/Data/ImpactSet.elm"
            ]
    , NoUnsortedConstructors.rule
        |> Rule.ignoreErrorsForDirectories [ "tests/" ]
        |> Rule.ignoreErrorsForFiles [ "src/Data/Impact/Definition.elm" ]

    -- NoUnused
    , NoUnused.CustomTypeConstructors.rule []
        |> Rule.ignoreErrorsForFiles [ "src/Views/Modal.elm" ]
    , NoUnused.CustomTypeConstructorArgs.rule
        |> Rule.ignoreErrorsForFiles
            [ "src/Server/Route.elm"
            , "src/Views/Navigation.elm"
            ]
    , NoUnused.Dependencies.rule
    , NoUnused.Exports.rule
        |> Rule.ignoreErrorsForFiles [ "src/Views/Button.elm" ]
    , NoUnused.Parameters.rule
        |> Rule.ignoreErrorsForFiles [ "src/Page/Stats.elm" ]
    , NoUnused.Patterns.rule
    , NoUnused.Variables.rule

    -- Simplify
    , Simplify.rule Simplify.defaults
    ]
