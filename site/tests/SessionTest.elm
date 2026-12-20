module SessionTest exposing (tests)

import Expect
import Json.Decode as Decode
import Session
import Test exposing (Test, describe, test)


decode : String -> Result Decode.Error Session.Reply
decode fields =
    Decode.decodeString Session.reply
        ("{\"cwd\":\"/demo\",\"nodes\":[{\"path\":\"/demo\",\"contents\":null}],\"count\":0,\"latest\":\"/demo/Trash/info\",\"undo\":\"rm-safe --undo\",\"choices\":[],\"output\":\"\"," ++ fields ++ "}")


tests : Test
tests =
    describe "Session"
        [ test "Up then Down restores unfinished input" <|
            \_ ->
                Session.blank |> Session.remember "rm-safe --help" |> Session.edit "draft" |> Session.back |> Session.forward |> .line |> Expect.equal "draft"
        , test "history stops at the oldest command" <|
            \_ ->
                Session.blank |> Session.remember "ls" |> Session.remember "pwd" |> Session.back |> Session.back |> Session.back |> .line |> Expect.equal "ls"
        , test "editing recalled text leaves the original command in history" <|
            \_ ->
                Session.blank |> Session.remember "ls" |> Session.back |> Session.edit "ls Trash" |> Session.remember "ls Trash" |> Session.back |> Session.back |> .line |> Expect.equal "ls"
        , test "a manual move selects the corresponding metadata" <|
            \_ ->
                Session.inspect (Session.Snapshot "/demo" [ Session.Entry "event" (Just "date\tuser\tTRASH_MANUAL\t/demo/a\t/demo/Trash/files/a\t") ] "event" "rm-safe --undo" 1)
                    |> Expect.equal "/demo/Trash/info/a.trashinfo"
        , test "the next undo uses the active offset" <|
            \_ ->
                Session.next (Session.Snapshot "/demo" [] "" "rm-safe --undo -2" 1) "rm-safe --undo" |> Expect.equal "rm-safe --undo -2"
        , test "reject paths, reserved samples and shell syntax" <|
            \_ ->
                List.filter Session.validName [ "../x", "draft.txt", "x;y", "café 1.txt", "x\n" ] |> Expect.equal [ "café 1.txt" ]
        , test "decodes a failing command" <|
            \_ ->
                decode "\"code\":1" |> Result.map .outcome |> Expect.equal (Ok (Session.Failure 1))
        , test "missing status is not success" <| \_ -> decode "\"x\":1" |> Expect.err
        , test "null status" <| \_ -> decode "\"code\":null" |> Expect.err
        , test "string status" <| \_ -> decode "\"code\":\"0\"" |> Expect.err
        , test "cannot enter a prompt without a choice" <| \_ -> decode "\"code\":-1" |> Expect.err
        ]
