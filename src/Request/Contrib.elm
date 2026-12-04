module Request.Contrib exposing
    ( ExampleContribData
    , ExampleContribResponse
    , createExampleContrib
    )

import Data.Generic.Query as GenericQuery
import Data.Sector as Sector exposing (Sector)
import Data.Session exposing (Session)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import Request.BackendHttp as BackendHttp exposing (WebData)


type alias ExampleContribData =
    { description : String
    , name : String
    , query : GenericQuery.Query
    , sector : Sector
    }


type alias ExampleContribResponse =
    { branchName : String
    , pullRequestUrl : String
    }


createExampleContrib :
    Session
    -> ExampleContribData
    -> (WebData ExampleContribResponse -> msg)
    -> Cmd msg
createExampleContrib session contribData event =
    BackendHttp.post session
        "contrib/examples"
        event
        decodeExampleContribResponse
        (encodeExampleContribData contribData)


decodeExampleContribResponse : Decoder ExampleContribResponse
decodeExampleContribResponse =
    Decode.succeed ExampleContribResponse
        |> Decode.required "branchName" Decode.string
        |> Decode.required "pullRequestUrl" Decode.string


encodeExampleContribData : ExampleContribData -> Encode.Value
encodeExampleContribData contribData =
    Encode.object
        [ ( "description", Encode.string contribData.description )
        , ( "name", Encode.string contribData.name )
        , ( "query", GenericQuery.encode contribData.query )
        , ( "scope", contribData.sector |> Sector.toString |> Encode.string )
        ]
