module Request.VersionTest exposing (..)

import Expect
import Http exposing (Error(..))
import RemoteData exposing (RemoteData(..))
import Request.Version as Version exposing (Version(..))
import Test exposing (..)


suite : Test
suite =
    describe "Request.Version"
        [ describe "update"
            [ describe "Failed poll"
                [ test "should leave the current version unchanged (Unknown) if the poll failed" <|
                    \() ->
                        Failure (BadBody "bad body")
                            |> Version.update Unknown
                            |> Expect.equal Unknown
                , test "should leave the current version unchanged (Version ...) if the poll failed" <|
                    \() ->
                        Failure (BadBody "bad body")
                            |> Version.update (Version { hash = "hash", tag = Nothing })
                            |> Expect.equal (Version { hash = "hash", tag = Nothing })
                , test "should leave the current version unchanged (NewerVersion) if the poll failed" <|
                    \() ->
                        Failure (BadBody "bad body")
                            |> Version.update (NewerVersion { hash = "hash", tag = Just "tag" } { hash = "hash", tag = Just "tag" })
                            |> Expect.equal (NewerVersion { hash = "hash", tag = Just "tag" } { hash = "hash", tag = Just "tag" })
                ]
            , describe "Successful poll"
                [ test "should go from Unknown to Version ..." <|
                    \() ->
                        Success { hash = "hash", tag = Nothing }
                            |> Version.update Unknown
                            |> Expect.equal (Version { hash = "hash", tag = Nothing })
                , test "should leave the version unchanged if it didn't change" <|
                    \() ->
                        Success { hash = "hash", tag = Just "tag" }
                            |> Version.update (Version { hash = "hash", tag = Just "tag" })
                            |> Expect.equal (Version { hash = "hash", tag = Just "tag" })
                , test "should change to NewerVersion if the hash changed" <|
                    \() ->
                        Success { hash = "hash2", tag = Nothing }
                            |> Version.update (Version { hash = "hash1", tag = Nothing })
                            |> Expect.equal (NewerVersion { hash = "hash1", tag = Nothing } { hash = "hash2", tag = Nothing })
                , test "should change to NewerVersion if the tag changed" <|
                    \() ->
                        Success { hash = "hash1", tag = Just "tag" }
                            |> Version.update (Version { hash = "hash1", tag = Nothing })
                            |> Expect.equal (NewerVersion { hash = "hash1", tag = Nothing } { hash = "hash1", tag = Just "tag" })
                , test "should leave the current version unchanged (NewerVersion)" <|
                    \() ->
                        Success { hash = "hash", tag = Nothing }
                            |> Version.update (NewerVersion { hash = "hash", tag = Just "tag" } { hash = "hash", tag = Just "tag" })
                            |> Expect.equal (NewerVersion { hash = "hash", tag = Just "tag" } { hash = "hash", tag = Just "tag" })
                ]
            ]
        , describe "toMaybe"
            [ test "should map to Just a version" <|
                \() ->
                    Version { hash = "hash", tag = Nothing }
                        |> Version.toMaybe
                        |> Expect.equal (Just { hash = "hash", tag = Nothing })
            , test "should map to Just the current version even when a new one is available" <|
                \() ->
                    NewerVersion { hash = "oldHash", tag = Just "oldTag" } { hash = "newHash", tag = Just "newTag" }
                        |> Version.toMaybe
                        |> Expect.equal (Just { hash = "oldHash", tag = Just "oldTag" })
            , test "should map to Nothing when the version is unknown" <|
                \() ->
                    Unknown
                        |> Version.toMaybe
                        |> Expect.equal Nothing
            ]
        ]
