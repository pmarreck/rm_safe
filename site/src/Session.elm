module Session exposing (Entry, History, Outcome(..), Reply, Snapshot, answer, back, blank, edit, forward, inspect, next, remember, reply, sampleNames, validName)

import Json.Decode as D exposing (Decoder)


type alias History =
    { line : String, commands : List String, draft : String, depth : Int }


blank : History
blank =
    { line = "", commands = [], draft = "", depth = 0 }


edit : String -> History -> History
edit line history =
    if history.depth == 0 then
        { history | line = line, draft = line }

    else
        { history | line = line }


back : History -> History
back history =
    case List.drop history.depth history.commands of
        [] ->
            history

        item :: _ ->
            { history | line = item, depth = history.depth + 1 }


forward : History -> History
forward history =
    if history.depth <= 1 then
        { history | line = history.draft, depth = 0 }

    else
        { history
            | line = List.drop (history.depth - 2) history.commands |> List.head |> Maybe.withDefault history.draft
            , depth = history.depth - 1
        }


remember : String -> History -> History
remember line history =
    { blank | commands = List.take 32 (line :: history.commands) }


type alias Entry =
    { path : String, contents : Maybe String }


type alias Snapshot =
    { cwd : String, nodes : List Entry, latest : String, undo : String, count : Int }


type Outcome
    = Success
    | Canceled
    | Failure Int
    | Question (List String)


type alias Reply =
    { output : String, outcome : Outcome, state : Snapshot }


outcome : Int -> List String -> Decoder Outcome
outcome code choices =
    case ( code, choices ) of
        ( n, _ :: _ ) ->
            if n == -1 then
                D.succeed (Question choices)

            else
                D.fail "Conflicting exit status and prompt"

        ( 0, [] ) ->
            D.succeed Success

        ( 130, [] ) ->
            D.succeed Canceled

        ( n, [] ) ->
            if n > 0 then
                D.succeed (Failure n)

            else
                D.fail "Invalid exit status"


entry : Decoder Entry
entry =
    D.map2 Entry
        (D.field "path" D.string)
        (D.field "contents" (D.nullable D.string))


snapshot : Decoder Snapshot
snapshot =
    D.map5 Snapshot
        (D.field "cwd" D.string)
        (D.field "nodes" (D.list entry))
        (D.field "latest" D.string)
        (D.field "undo" D.string)
        (D.field "count" D.int)


reply : Decoder Reply
reply =
    D.map3 Reply
        (D.field "output" D.string)
        (D.map2 outcome (D.field "code" D.int) (D.field "choices" (D.list D.string)) |> D.andThen identity)
        snapshot


answer : Outcome -> List String
answer result =
    case result of
        Question values ->
            values ++ [ "cancel" ]

        _ ->
            []


sampleNames : Snapshot -> List String
sampleNames state =
    state.nodes
        |> List.map .path
        |> List.filter (\path -> String.startsWith "/demo/" path && path /= "/demo/Trash")
        |> List.map (String.dropLeft 6)
        |> List.filter (not << String.contains "/")


validName : String -> Bool
validName name =
    not (List.member name [ "", ".", "..", "Trash", "draft.txt", "notes", "field notes.txt" ])
        && name
        == String.trim name
        && String.length name
        <= 64
        && String.all (\c -> Char.toCode c >= 32 && Char.toCode c /= 127 && not (String.contains (String.fromChar c) "\\/\"'|;&<>$`")) name


inspect : Snapshot -> String
inspect state =
    case List.filter (\item -> item.path == state.latest) state.nodes |> List.head |> Maybe.andThen .contents of
        Nothing ->
            "/demo/Trash/info"

        Just line ->
            case String.split "\t" line of
                _ :: _ :: "TRASH_MANUAL" :: _ :: destination :: _ ->
                    String.replace "/Trash/files/" "/Trash/info/" destination ++ ".trashinfo"

                _ ->
                    state.latest


next : Snapshot -> String -> String
next state command =
    if state.cwd /= "/demo" then
        "cd /demo"

    else if state.count > 0 then
        if String.startsWith "rm-safe " command && not (String.startsWith "rm-safe --" command) then
            "rm-safe --log"

        else
            state.undo

    else if String.startsWith "rm-safe --undo" command then
        "cat draft.txt"

    else
        "rm-safe draft.txt"
