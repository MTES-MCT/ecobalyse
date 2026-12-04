module Data.Generic.Consumption exposing
    ( Consumption
    , consumption
    , decode
    , decodeAndValidate
    , encode
    , fromProcess
    , validate
    )

import Data.Common.DecodeUtils as DU
import Data.Generic.Amount as Amount exposing (Amount)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Decode.Pipeline as Pipe
import Json.Encode as Encode


{-| A use-stage consumption: a process id and, when the process is not product-mass-dependent,
an amount (validation ensures integrity).
-}
type alias Consumption =
    { amount : Maybe Amount
    , processId : Process.Id
    }


consumption : Maybe Amount -> Process.Id -> Consumption
consumption amount processId =
    { amount = amount, processId = processId }


decode : Decoder Consumption
decode =
    Decode.oneOf
        [ -- id only; this must be a product-mass-dependent process
          Process.decodeId |> Decode.map (Consumption Nothing)

        -- the process may be product-mass-dependent, runtime validation will ensure integrity
        , Decode.succeed Consumption
            |> DU.strictOptional "amount" Amount.decode
            |> Pipe.required "processId" Process.decodeId
        ]


{-| Decodes and validates a consumption against a list of processes.
-}
decodeAndValidate : List Process -> Decoder Consumption
decodeAndValidate processes =
    decode |> Decode.andThen (validate processes >> DE.fromResult)


encode : Consumption -> Encode.Value
encode entry =
    case entry.amount of
        Just amount ->
            Encode.object
                [ ( "amount", Amount.encode amount )
                , ( "processId", Process.encodeId entry.processId )
                ]

        Nothing ->
            Process.encodeId entry.processId


fromProcess : Process -> Consumption
fromProcess process =
    { amount =
        if Process.hasCategory Category.ProductMassDependent process then
            Nothing

        else
            -- By default, always set the amount to 1 unit (eg. 1kg, 1m3, 1L etc)
            Just (Amount.fromFloat 1)
    , processId = process.id
    }


validate : List Process -> Consumption -> Result String Consumption
validate processes entry =
    processes
        |> Process.findById entry.processId
        |> Result.andThen
            (\process ->
                case ( entry.amount, Process.isMassDependent process ) of
                    ( Just _, True ) ->
                        """Le procédé "{processName}" étant productmassdependent, le champ amount n'est pas accepté"""
                            |> String.replace "{processName}" (Process.getDisplayName process)
                            |> Err

                    ( Just amount, False ) ->
                        Amount.validate amount
                            |> Result.map (\validAmount -> { entry | amount = Just validAmount })

                    ( Nothing, True ) ->
                        Ok entry

                    ( Nothing, False ) ->
                        """Le procédé "{processName}" n’etant pas productmassdependent, le champ amount est requis"""
                            |> String.replace "{processName}" (Process.getDisplayName process)
                            |> Err
            )
