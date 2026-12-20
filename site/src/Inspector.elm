module Inspector exposing (view)

import Html exposing (Html, a, button, code, dd, div, dl, dt, h2, h3, option, p, pre, section, select, span, text)
import Html.Attributes exposing (attribute, class, disabled, href, id, selected, style, title, value)
import Html.Events exposing (onClick, onInput)
import Session exposing (Entry, Snapshot)


relative : String -> String
relative =
    String.dropLeft 12


row : String -> (String -> msg) -> Entry -> Html msg
row current inspect item =
    let
        parts : List String
        parts =
            String.split "/" (relative item.path)

        name : String
        name =
            List.reverse parts |> List.head |> Maybe.withDefault ""

        isDirectory : Bool
        isDirectory =
            item.contents == Nothing

        label : String
        label =
            case ( List.head parts, item.contents ) of
                ( Just "rm-safe-log", Just bytes ) ->
                    case String.split "\t" bytes of
                        stamp :: _ :: action :: _ ->
                            String.slice 11 19 stamp ++ " " ++ action

                        _ ->
                            name

                _ ->
                    if isDirectory then
                        name ++ "/"

                    else
                        name
    in
    button
        [ class
            (if isDirectory then
                "directory"

             else
                "file"
            )
        , attribute "data-path" item.path
        , title item.path
        , attribute "aria-pressed"
            (if item.path == current then
                "true"

             else
                "false"
            )
        , style "padding-left" (String.fromInt (10 + 15 * (List.length parts - 1)) ++ "px")
        , onClick (inspect item.path)
        ]
        [ text label ]


explain : String -> Bool -> String
explain group folder =
    case ( group, folder ) of
        ( "info", True ) ->
            "Each top-level item gets one record, even a directory with many files."

        ( "info", False ) ->
            "Path uses URL escaping. DeletionDate uses local time, set to UTC in this workspace."

        ( "files", True ) ->
            "A directory moves with its entire contents."

        ( "files", False ) ->
            "Undo restores the file to its original path and removes its metadata."

        ( _, True ) ->
            "rm-safe keeps a separate log for undo. Each fragment records one action."

        ( _, False ) ->
            "One tab-separated rm-safe record. The fields are decoded below."


describe : List Entry -> Entry -> Html msg
describe nodes item =
    let
        path : String
        path =
            relative item.path

        group : String
        group =
            String.split "/" path |> List.head |> Maybe.withDefault ""

        directory : Bool
        directory =
            item.contents == Nothing

        children : List String
        children =
            nodes
                |> List.filter (\node -> String.startsWith (item.path ++ "/") node.path)
                |> List.map (\node -> String.dropLeft (String.length item.path + 1) node.path)
                |> List.filter (not << String.contains "/")

        listing : String
        listing =
            if List.isEmpty children then
                "(empty)"

            else
                String.join "\n" children

        field : String -> String -> List (Html msg)
        field label data =
            [ dt [] [ text label ]
            , dd []
                [ text
                    (if data == "" then
                        "(empty)"

                     else
                        data
                    )
                ]
            ]

        fields : List (Html msg)
        fields =
            case ( group, item.contents ) of
                ( "rm-safe-log", Just line ) ->
                    List.map2 field [ "Time (UTC)", "User", "Action", "Source", "Destination", "Details" ] (String.split "\t" line)
                        |> List.concat

                _ ->
                    []
    in
    div [ class "viewer", attribute "aria-live" "polite" ]
        [ h3 [ id "path" ]
            [ text
                (if directory then
                    path ++ "/"

                 else
                    path
                )
            ]
        , pre [ id "bytes" ] [ text (Maybe.withDefault listing item.contents) ]
        , p [ id "description" ] [ text (explain group directory) ]
        , dl [ id "fields" ] fields
        ]


view : { a | inspect : String -> msg, pick : String -> msg, submit : String -> msg, blocked : Bool, sample : String, path : String } -> Snapshot -> Html msg
view controls state =
    let
        samples : List String
        samples =
            Session.sampleNames state

        entries : List Entry
        entries =
            List.filter (\item -> String.startsWith "/demo/Trash/" item.path) state.nodes

        current : Maybe Entry
        current =
            List.filter (\item -> item.path == controls.path) entries |> List.head

        name : String
        name =
            controls.sample

        move : String
        move =
            (if name == "notes" then
                "rm-safe -r "

             else
                "rm-safe "
            )
                ++ "\"/demo/"
                ++ name
                ++ "\""

        sample : String -> Html msg
        sample file =
            option [ value file, selected (file == name) ]
                [ text
                    (if file == "notes" then
                        "notes/"

                     else
                        file
                    )
                ]
    in
    section [ id "trash", attribute "aria-labelledby" "inside" ]
        [ div [ class "bar" ]
            [ h2 [ id "inside" ] [ text "Inside the Trash" ]
            , span [ class "tag", id "count" ]
                [ text
                    (String.fromInt state.count
                        ++ (if state.count == 1 then
                                " item"

                            else
                                " items"
                           )
                    )
                ]
            , a [ href "#demo" ] [ text "Terminal ↑" ]
            ]
        , p [] [ text "Pick a file or directory, move it, then open its contents and matching ", code [] [ text ".trashinfo" ], text " record. Undo leaves the audit trail in place." ]
        , div [ class "tools" ]
            [ select [ id "sample", attribute "aria-label" "Sample to move", onInput controls.pick, disabled (controls.blocked || List.isEmpty samples) ] (List.map sample samples)
            , button [ id "send-sample", disabled (controls.blocked || name == ""), title move, onClick (controls.submit move) ] [ text "Move to Trash" ]
            , button [ id "recover", disabled (controls.blocked || state.count == 0), title state.undo, onClick (controls.submit state.undo) ] [ text "Undo" ]
            ]
        , div [ class "browser" ]
            [ div [ class "tree" ]
                [ div [ class "root" ] [ text "/demo/Trash/" ]
                , div [ id "entries", attribute "role" "group", attribute "aria-label" "Inspect Trash files" ] (List.map (row controls.path controls.inspect) entries)
                ]
            , Maybe.map (describe entries) current |> Maybe.withDefault (p [] [ text "Choose a file to inspect." ])
            ]
        ]
