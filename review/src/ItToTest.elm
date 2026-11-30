module ItToTest exposing (rule)

{-|

@docs rule

-}

import Elm.Syntax.Expression as Expression exposing (Expression)
import Elm.Syntax.Node as Node exposing (Node(..))
import Elm.Syntax.Range exposing (Range)
import Review.Fix as Fix
import Review.ModuleNameLookupTable exposing (ModuleNameLookupTable)
import Review.Rule as Rule exposing (Rule)


{-| Reports... REPLACEME

    config =
        [ ItToTest.rule
        ]


## Fail

    a =
        "REPLACEME example to replace"


## Success

    a =
        "REPLACEME example to replace"


## When (not) to enable this rule

This rule is useful when REPLACEME.
This rule is not useful when REPLACEME.


## Try it out

You can try this rule out by running the following command:

```bash
elm-review --template undefined/example --rules ItToTest
```

-}
rule : Rule
rule =
    Rule.newModuleRuleSchemaUsingContextCreator "ItToTest" initialContext
        |> Rule.withExpressionEnterVisitor expressionVisitor
        |> Rule.fromModuleRuleSchema


type alias Context =
    { lookupTable : ModuleNameLookupTable
    , extractSourceCode : Range -> String
    }


initialContext : Rule.ContextCreator () Context
initialContext =
    Rule.initContextCreator
        (\lookupTable extractSourceCode () ->
            { lookupTable = lookupTable
            , extractSourceCode = extractSourceCode
            }
        )
        |> Rule.withModuleNameLookupTable
        |> Rule.withSourceCodeExtractor


expressionVisitor : Node Expression -> Context -> ( List (Rule.Error {}), Context )
expressionVisitor (Node _ node) context =
    case node of
        Expression.Application [ Node itFromResultRange (Expression.FunctionOrValue [] "itFromResult"), Node titleRange _, Node resultRange result, Node fnRange _ ] ->
            ( [ Rule.errorWithFix
                    { message = "Use test instead"
                    , details = [ "" ]
                    }
                    itFromResultRange
                    (case result of
                        Expression.ParenthesizedExpression (Node insideParensRange _) ->
                            [ Fix.replaceRangeBy itFromResultRange "test"
                            , Fix.insertAt titleRange.end " <| \\() -> "
                            , Fix.replaceRangeBy { start = { row = resultRange.end.row, column = resultRange.end.column - 1 }, end = resultRange.end } "|> Result.map ("
                            , Fix.insertAt fnRange.end ") |> TestUtils.resultToExpectation"
                            ]

                        _ ->
                            [ Fix.replaceRangeBy itFromResultRange "test"
                            , Fix.insertAt titleRange.end " <| \\() -> "
                            , Fix.insertAt fnRange.start "|> Result.map ("
                            , Fix.insertAt fnRange.end ") |> TestUtils.resultToExpectation"
                            ]
                    )
              ]
            , context
            )

        _ ->
            ( [], context )
