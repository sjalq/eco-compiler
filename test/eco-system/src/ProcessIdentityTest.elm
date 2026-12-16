module ProcessIdentityTest exposing (main)

{-| `System.processIdentity`, `System.processIdentityForPid`, and the opaque
`System.ProcessStart` token: self-identity matches `processIdentityForPid` of
the current PID, `ProcessStart` round-trips and rejects empty/whitespace strings,
invalid/out-of-range PIDs return `Nothing`, live PID 1 is not misclassified as
dead, and a spawned child process is visible while alive and `Nothing` after it
exits.
-}

-- CHECK: pid-positive: True
-- CHECK: pid-stable: True
-- CHECK: start-ok: True
-- CHECK: start-parse-ok: True
-- CHECK: self-probe-matches: True
-- CHECK: invalid-pids-nothing: True
-- CHECK: pid1-alive: True
-- CHECK: child-alive-ok: True
-- CHECK: child-exited-nothing: True
-- EXIT: 0

import ChildProcess as P
import Process
import Stream
import System
import Task exposing (Task)


type Msg
    = SelfChecked Int (List String)
    | ChildStarted { processId : Process.Id, streams : P.StreamIO }
    | ChildProbedWhileAlive (Maybe Int) Bool
    | ChildExited Int
    | ChildProbedAfterExit Bool
    | Logged


type alias Model =
    { env : System.Environment
    , selfPid : Int
    , phase1Lines : List String
    , childPid : Maybe Int
    , childAliveOk : Maybe Bool
    , childExitCode : Maybe Int
    , afterProbeStarted : Bool
    }


boolString : Bool -> String
boolString b =
    if b then
        "True"

    else
        "False"


expectStartToken : System.Platform -> Bool
expectStartToken platform =
    case platform of
        System.Darwin ->
            True

        System.Linux ->
            True

        _ ->
            False


selfChecks : System.Environment -> Task Never Msg
selfChecks env =
    System.processIdentity
        |> Task.andThen
            (\id1 ->
                System.processIdentity
                    |> Task.andThen
                        (\id2 ->
                            System.processIdentityForPid id1.pid
                                |> Task.andThen
                                    (\selfProbe ->
                                        Task.map4
                                            (\p0 pm1 pm42 pBig ->
                                                p0 == Nothing
                                                    && pm1 == Nothing
                                                    && pm42 == Nothing
                                                    && pBig == Nothing
                                            )
                                            (System.processIdentityForPid 0)
                                            (System.processIdentityForPid -1)
                                            (System.processIdentityForPid -42)
                                            (System.processIdentityForPid 4294967297)
                                            |> Task.andThen
                                                (\invalidOk ->
                                                    System.processIdentityForPid 1
                                                        |> Task.map
                                                            (\p1 ->
                                                                let
                                                                    startOk =
                                                                        case id1.startTime of
                                                                            Nothing ->
                                                                                not (expectStartToken env.platform)
                                                                                    && id1.startTime == id2.startTime

                                                                            Just ps ->
                                                                                let
                                                                                    text =
                                                                                        System.processStartToString ps
                                                                                in
                                                                                not (String.isEmpty text)
                                                                                    && id1.startTime == id2.startTime
                                                                                    && System.processStartFromString text == Just ps
                                                                                    && System.processStartFromString ("  " ++ text ++ "\n") == Just ps

                                                                    startParseOk =
                                                                        System.processStartFromString "" == Nothing
                                                                            && System.processStartFromString "   \t\n  " == Nothing
                                                                            && System.processStartFromString "token-a" == System.processStartFromString "token-a"
                                                                            && System.processStartFromString "token-a" /= System.processStartFromString "token-b"
                                                                            && Maybe.map System.processStartToString (System.processStartFromString "  token-a \n") == Just "token-a"

                                                                    pid1Alive =
                                                                        if expectStartToken env.platform then
                                                                            case p1 of
                                                                                Just info ->
                                                                                    info.pid == 1

                                                                                Nothing ->
                                                                                    False

                                                                        else
                                                                            True

                                                                    lines =
                                                                        [ "pid-positive: " ++ boolString (id1.pid > 0)
                                                                        , "pid-stable: " ++ boolString (id1.pid == id2.pid)
                                                                        , "start-ok: " ++ boolString startOk
                                                                        , "start-parse-ok: " ++ boolString startParseOk
                                                                        , "self-probe-matches: " ++ boolString (selfProbe == Just id1)
                                                                        , "invalid-pids-nothing: " ++ boolString invalidOk
                                                                        , "pid1-alive: " ++ boolString pid1Alive
                                                                        ]
                                                                in
                                                                SelfChecked id1.pid lines
                                                            )
                                                )
                                    )
                        )
            )


cleanupStreams : P.StreamIO -> Task Never ()
cleanupStreams streams =
    Stream.closeWritable streams.stdin
        |> Task.onError (\_ -> Task.succeed ())
        |> Task.andThen (\_ -> Stream.cancelReadable "done" streams.stdout |> Task.onError (\_ -> Task.succeed ()))
        |> Task.andThen (\_ -> Stream.cancelReadable "done" streams.stderr |> Task.onError (\_ -> Task.succeed ()))


probeChildWhileAlive : System.Platform -> Int -> P.StreamIO -> Task Never Msg
probeChildWhileAlive platform selfPid streams =
    Stream.readLine streams.stdout
        |> Task.map (String.trim >> String.toInt)
        |> Task.onError (\_ -> Task.succeed Nothing)
        |> Task.andThen
            (\maybePid ->
                case maybePid of
                    Nothing ->
                        cleanupStreams streams
                            |> Task.map (\_ -> ChildProbedWhileAlive Nothing False)

                    Just childPid ->
                        System.processIdentityForPid childPid
                            |> Task.andThen
                                (\maybeInfo ->
                                    let
                                        aliveOk =
                                            case maybeInfo of
                                                Just info ->
                                                    info.pid == childPid
                                                        && info.pid /= selfPid
                                                        && (not (expectStartToken platform) || info.startTime /= Nothing)

                                                Nothing ->
                                                    False
                                    in
                                    cleanupStreams streams
                                        |> Task.map (\_ -> ChildProbedWhileAlive (Just childPid) aliveOk)
                                )
            )


maybeProbeAfterExit : Model -> ( Model, Cmd Msg )
maybeProbeAfterExit model =
    if model.afterProbeStarted then
        ( model, Cmd.none )

    else
        case ( model.childAliveOk, model.childExitCode ) of
            ( Just _, Just code ) ->
                case model.childPid of
                    Just childPid ->
                        ( { model | afterProbeStarted = True }
                        , System.processIdentityForPid childPid
                            |> Task.map (\afterProbe -> ChildProbedAfterExit (code == 0 && afterProbe == Nothing))
                            |> Task.perform identity
                        )

                    Nothing ->
                        ( { model | afterProbeStarted = True }
                        , Task.perform identity (Task.succeed (ChildProbedAfterExit False))
                        )

            _ ->
                ( model, Cmd.none )


main : Platform.Program System.Environment Model Msg
main =
    Platform.worker
        { init =
            \env ->
                ( { env = env
                  , selfPid = 0
                  , phase1Lines = []
                  , childPid = Nothing
                  , childAliveOk = Nothing
                  , childExitCode = Nothing
                  , afterProbeStarted = False
                  }
                , Task.perform identity (selfChecks env)
                )
        , update =
            \msg model ->
                case msg of
                    SelfChecked selfPid lines ->
                        let
                            opts =
                                P.defaultSpawnOptions (P.External ChildStarted) ChildExited
                        in
                        ( { model | selfPid = selfPid, phase1Lines = lines }
                        , P.spawn "sh" [ "-c", "echo $$; read line || true" ] { opts | shell = P.NoShell }
                        )

                    ChildStarted { streams } ->
                        ( model
                        , Task.perform identity (probeChildWhileAlive model.env.platform model.selfPid streams)
                        )

                    ChildProbedWhileAlive maybePid aliveOk ->
                        maybeProbeAfterExit { model | childPid = maybePid, childAliveOk = Just aliveOk }

                    ChildExited code ->
                        maybeProbeAfterExit { model | childExitCode = Just code }

                    ChildProbedAfterExit afterOk ->
                        let
                            allLines =
                                model.phase1Lines
                                    ++ [ "child-alive-ok: " ++ boolString (Maybe.withDefault False model.childAliveOk)
                                       , "child-exited-nothing: " ++ boolString afterOk
                                       ]
                        in
                        ( model
                        , Stream.logLine (String.join "\n" allLines) model.env.stdout
                            |> Task.perform (\_ -> Logged)
                        )

                    Logged ->
                        ( model, Cmd.none )
        , subscriptions = \_ -> Sub.none
        }
