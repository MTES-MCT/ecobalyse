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
        Expression.OperatorApplication "|>" _ (Node leftRange _) (Node rightRange right) ->
            case right of
                Expression.Application [ Node itRange (Expression.FunctionOrValue [] "it"), Node titleRange _ ] ->
                    ( [ Rule.errorWithFix
                            { message = "Use test instead"
                            , details = [ "" ]
                            }
                            itRange
                            [ Fix.insertAt leftRange.start ("test " ++ context.extractSourceCode titleRange ++ " <| \\() -> ")
                            , Fix.removeRange { start = leftRange.end, end = rightRange.end }
                            ]
                      ]
                    , context
                    )

                _ ->
                    ( [], context )

        _ ->
            ( [], context )
