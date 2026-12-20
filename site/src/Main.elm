port module Main exposing (main)

import Browser
import File exposing (File)
import File.Select
import Html exposing (Html, a, button, div, h2, i, input, label, p, pre, section, span, strong, text, textarea)
import Html.Attributes as A exposing (attribute, class, disabled, hidden, href, id, maxlength, placeholder, title, value)
import Html.Events exposing (on, onClick, onInput, onSubmit)
import Inspector
import Json.Decode as D
import Session exposing (History, Outcome(..), Reply, Snapshot)
import Task


port request : { serial : Int, command : String, name : String, contents : String } -> Cmd msg


port response : (D.Value -> msg) -> Sub msg


type Phase
    = Loading
    | Running String
    | Reading
    | Ready Outcome
    | Problem String


type alias Model =
    { phase : Phase
    , serial : Int
    , state : Snapshot
    , history : History
    , transcript : List String
    , suggestion : String
    , sample : String
    , path : String
    , name : String
    , contents : String
    , warning : String
    , canvas : Bool
    , plain : Bool
    }


type Msg
    = Type String
    | Submit
    | Run String
    | ReplyReceived D.Value
    | Reset
    | HistoryUp
    | HistoryDown
    | Inspect String
    | Pick String
    | Filename String
    | Contents String
    | Import
    | Chosen Int File
    | Loaded Int String String
    | Add
    | Renderer Bool
    | Toggle


initial : Bool -> Int -> ( Model, Cmd Msg )
initial canvas serial =
    ( { phase = Loading
      , serial = serial
      , state = Snapshot "/demo" [] "" "" 0
      , history = Session.blank
      , transcript = []
      , suggestion = "rm-safe draft.txt"
      , sample = "draft.txt"
      , path = "/demo/Trash/info"
      , name = ""
      , contents = ""
      , warning = ""
      , canvas = canvas
      , plain = False
      }
    , request { serial = serial, command = "reset", name = "", contents = "" }
    )


busy : Model -> Bool
busy model =
    case model.phase of
        Ready _ ->
            False

        _ ->
            True


prompt : Model -> List String
prompt model =
    case model.phase of
        Ready result ->
            Session.answer result

        _ ->
            []


blocked : Model -> Bool
blocked model =
    busy model || not (List.isEmpty (prompt model))


stay : Model -> ( Model, Cmd Msg )
stay model =
    ( model, Cmd.none )


send : Model -> String -> String -> String -> ( Model, Cmd Msg )
send model command name contents =
    if busy model then
        stay model

    else if command == "reset" then
        initial model.canvas (model.serial + 1)

    else
        let
            serial : Int
            serial =
                model.serial + 1

            history : History
            history =
                if name == "" then
                    Session.remember command model.history

                else
                    model.history
        in
        ( { model | phase = Running command, serial = serial, history = history, warning = "" }
        , request { serial = serial, command = command, name = name, contents = contents }
        )


receive : Model -> D.Value -> ( Model, Cmd Msg )
receive model raw =
    case D.decodeValue (D.field "serial" D.int) raw of
        Err err ->
            stay { model | phase = Problem (D.errorToString err) }

        Ok serial ->
            if serial /= model.serial then
                stay model

            else
                case D.decodeValue (D.oneOf [ D.map Err (D.field "error" D.string), D.map Ok Session.reply ]) raw of
                    Err err ->
                        stay { model | phase = Problem (D.errorToString err) }

                    Ok (Err err) ->
                        stay { model | phase = Problem err }

                    Ok (Ok result) ->
                        case model.phase of
                            Loading ->
                                stay { model | state = result.state, phase = Ready result.outcome }

                            Running command ->
                                finish model command result

                            _ ->
                                stay model


finish : Model -> String -> Reply -> ( Model, Cmd Msg )
finish model command result =
    let
        state : Snapshot
        state =
            result.state

        added : Bool
        added =
            command == "" && result.outcome == Success

        choice : String
        choice =
            if added then
                model.name

            else
                let
                    choices : List String
                    choices =
                        Session.sampleNames state
                in
                if List.member model.sample choices then
                    model.sample

                else
                    List.head choices |> Maybe.withDefault ""

        selectedPath : String
        selectedPath =
            if String.startsWith "rm-safe --log" command && state.latest /= "" then
                state.latest

            else if state.latest /= model.state.latest then
                Session.inspect state

            else
                model.path

        block : String
        block =
            (if command == "" then
                "Workspace"

             else
                "$ " ++ command
            )
                ++ (if result.output == "" then
                        ""

                    else
                        "\n" ++ result.output
                   )
    in
    stay
        { model
            | state = state
            , phase = Ready result.outcome
            , sample = choice
            , path = selectedPath
            , transcript = List.take 12 (block :: model.transcript)
            , suggestion = Session.next state command
            , name =
                if added then
                    ""

                else
                    model.name
            , contents =
                if added then
                    ""

                else
                    model.contents
            , warning =
                if command == "" && not added then
                    result.output

                else
                    ""
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Type line ->
            stay { model | history = Session.edit line model.history }

        HistoryUp ->
            stay { model | history = Session.back model.history }

        HistoryDown ->
            stay { model | history = Session.forward model.history }

        Reset ->
            initial model.canvas (model.serial + 1)

        Run command ->
            send model command "" ""

        Submit ->
            let
                line : String
                line =
                    String.trim model.history.line
            in
            if line /= "" then
                send model line "" ""

            else if blocked model then
                stay model

            else
                send model model.suggestion "" ""

        ReplyReceived raw ->
            receive model raw

        Inspect path ->
            stay { model | path = path }

        Pick name ->
            stay { model | sample = name }

        Filename name ->
            stay { model | name = name, warning = "" }

        Contents contents ->
            stay { model | contents = contents, warning = "" }

        Add ->
            if blocked model then
                stay model

            else if not (Session.validName model.name) || List.member model.name (Session.sampleNames model.state) then
                stay { model | warning = "Use a new filename without path separators, quotes or shell operators." }

            else
                send model "" model.name model.contents

        Import ->
            ( model, File.Select.file [ "text/plain" ] (Chosen model.serial) )

        Chosen n file ->
            if n /= model.serial || blocked model then
                stay model

            else if File.size file > 4096 then
                stay { model | warning = "Choose a text file up to 4 KiB." }

            else
                ( { model | phase = Reading, serial = n + 1 }
                , Task.perform (Loaded (n + 1) (File.name file)) (File.toString file)
                )

        Loaded n name contents ->
            if n /= model.serial || model.phase /= Reading then
                stay model

            else
                stay { model | phase = Ready Success, name = name, contents = contents, warning = "" }

        Renderer available ->
            stay { model | canvas = available }

        Toggle ->
            stay { model | plain = not model.plain }


status : Phase -> String
status phase =
    case phase of
        Loading ->
            "Starting Lua…"

        Running _ ->
            "Running…"

        Reading ->
            "Reading file…"

        Ready Success ->
            "Exit 0"

        Ready Canceled ->
            "Canceled · Exit 130"

        Ready (Failure code) ->
            "Exit " ++ String.fromInt code

        Ready (Question _) ->
            "Awaiting reply"

        Problem err ->
            "Could not run the command. Reset to retry. " ++ err



-- Native textarea handles selection, graphemes, wrapping, IME and paste.
-- Only history and submit keys override native editing.


key : D.Decoder ( Msg, Bool )
key =
    D.map2 Tuple.pair (D.field "key" D.string) (D.field "isComposing" D.bool)
        |> D.andThen
            (\event ->
                case event of
                    ( "Enter", False ) ->
                        D.succeed ( Submit, True )

                    ( "ArrowUp", False ) ->
                        D.succeed ( HistoryUp, True )

                    ( "ArrowDown", False ) ->
                        D.succeed ( HistoryDown, True )

                    _ ->
                        D.fail "Native editing"
            )


terminal : Model -> Html Msg
terminal model =
    let
        replies : List String
        replies =
            prompt model

        latest : String
        latest =
            List.head model.transcript |> Maybe.withDefault ""

        long : Bool
        long =
            List.length (String.lines latest) > 6 || String.length latest > 150 || String.any (\c -> Char.toCode c > 126 || c == '\t') latest

        useCanvas : Bool
        useCanvas =
            model.canvas && not model.plain && not long

        shortcut : String -> Html Msg
        shortcut command =
            button [ disabled (blocked model), attribute "data-command" command, onClick (Run command) ] [ text command ]

        block : String -> Html Msg
        block transcript =
            span [] [ text transcript ]
    in
    div [ class "console" ]
        [ div [ class "terminal-title" ]
            [ span [ id "cwd" ] [ text (model.state.cwd ++ "/") ]
            , span [ id "status", attribute "role" "status" ]
                [ text
                    (if model.phase == Ready Success && latest == "" then
                        "Ready"

                     else
                        status model.phase
                    )
                ]
            , button [ id "engine", hidden (not model.canvas || long), onClick Toggle ]
                [ text
                    (if model.plain then
                        "Show Ghostty"

                     else
                        "Ghostty · Show text"
                    )
                ]
            ]
        , div
            [ class
                (if long then
                    "screen expanded"

                 else
                    "screen"
                )
            ]
            [ pre [ id "welcome", hidden (latest /= "") ] [ text "$ ls\ndraft.txt   field notes.txt\nnotes/      Trash/\n\n$ cat draft.txt\nMeet at the lighthouse." ]
            , pre
                [ id "transcript"
                , A.tabindex 0
                , attribute "role" "log"
                , attribute "aria-label" "Command history"
                , class
                    (if useCanvas then
                        "reader"

                     else
                        ""
                    )
                ]
                (model.transcript |> List.reverse |> List.map block)
            , Html.node "rm-output" [ id "tty", hidden (not useCanvas), attribute "inert" "", attribute "aria-hidden" "true", attribute "data-text" latest, on "renderer" (D.map Renderer (D.field "detail" D.bool)) ] []
            ]
        , Html.form [ id "prompt", onSubmit Submit ]
            [ label [ A.for "command" ] [ text "$" ]
            , textarea
                [ id "command"
                , attribute "aria-label" "Demo command"
                , attribute "aria-describedby" "hint"
                , A.autocomplete False
                , attribute "autocapitalize" "off"
                , A.spellcheck False
                , A.rows 1
                , maxlength 256
                , value model.history.line
                , placeholder
                    (if List.isEmpty replies then
                        model.suggestion

                     else
                        "Answer or cancel"
                    )
                , onInput Type
                , Html.Events.preventDefaultOn "keydown" key
                ]
                []
            , button [ disabled (busy model) ] [ text "Run ↵" ]
            ]
        , div [ id "choices" ] (List.map (\v -> button [ onClick (Run v) ] [ text v ]) replies)
        , div [ id "hint" ] [ shortcut "rm-safe --help", text " · ", shortcut "tree Trash", text " · ", shortcut "rm-safe --undo-picker", text " · ", shortcut "help" ]
        ]


editor : Model -> Html Msg
editor model =
    Html.details [ id "editor" ]
        [ Html.summary [] [ text "Add a text file" ]
        , p [] [ text "Add up to five samples. Type one here or choose a text file up to 4 KiB. Only a copy stays in this tab. Reset clears it." ]
        , div [ class "tools" ]
            [ input [ id "filename", attribute "aria-label" "New filename", placeholder "example.txt", maxlength 64, value model.name, onInput Filename ] []
            , button [ disabled (blocked model), onClick Import ] [ text "Choose file…" ]
            ]
        , textarea [ id "contents", attribute "aria-label" "File contents", A.rows 3, maxlength 4096, placeholder "File contents", value model.contents, onInput Contents ] []
        , div [ class "tools" ]
            [ button [ id "add", disabled (blocked model), onClick Add ] [ text "Add to /demo/" ]
            , span [ attribute "role" "status" ] [ text model.warning ]
            ]
        ]


view : Model -> Html Msg
view model =
    let
        away : Bool
        away =
            model.phase /= Loading && not (List.member "draft.txt" (Session.sampleNames model.state))

        here : Bool
        here =
            model.state.cwd == "/demo"

        action : String -> String -> String -> Bool -> Html Msg
        action num name command unavailable =
            button
                [ disabled (blocked model || unavailable)
                , title command
                , class
                    (if model.suggestion == command then
                        "next"

                     else
                        ""
                    )
                , onClick (Run command)
                ]
                [ i [] [ text num ], text name ]
    in
    div [ id "workspace" ]
        [ section [ id "demo", attribute "aria-label" "Interactive demo" ]
            [ div [ class "bar" ] [ h2 [] [ text "Try it here" ], span [ class "tag" ] [ text "Lua · in memory" ], button [ id "reset", onClick Reset ] [ text "↻ Reset" ] ]
            , div [ class "split" ]
                [ div [ class "visual" ]
                    [ Html.node "rm-scene"
                        [ id "scene"
                        , attribute "data-location"
                            (if away then
                                "trash"

                             else
                                "folder"
                            )
                        ]
                        []
                    , div [ class "caption" ]
                        [ strong [ id "message" ]
                            [ text
                                (if away then
                                    "draft.txt is in the Trash."

                                 else
                                    "draft.txt is in /demo/."
                                )
                            ]
                        , div [ id "tip" ]
                            [ text
                                (if List.isEmpty (prompt model) then
                                    "Try " ++ model.suggestion

                                 else
                                    "Answer the prompt or cancel."
                                )
                            ]
                        ]
                    ]
                , terminal model
                ]
            , div [ id "actions" ]
                [ action "01" "Move to Trash" "rm-safe draft.txt" (away || not here)
                , action "02" "View log" "rm-safe --log" False
                , action "03" "Undo" model.state.undo (model.state.count == 0)
                , action "04" "Read file" "cat draft.txt" (not here)
                ]
            , p [ class "note" ] [ a [ href "#trash" ] [ text "Inspect the Trash ↓" ], text " · Virtual files only. No shell. ", a [ href "#runtime" ] [ text "How it works" ] ]
            , editor model
            ]
        , Inspector.view { inspect = Inspect, pick = Pick, submit = Run, blocked = blocked model, sample = model.sample, path = model.path } model.state
        ]


main : Program () Model Msg
main =
    Browser.element
        { init = \() -> initial False 0, update = update, subscriptions = \_ -> response ReplyReceived, view = view }
