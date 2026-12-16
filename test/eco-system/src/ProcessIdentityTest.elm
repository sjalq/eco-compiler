module ProcessIdentityTest exposing (main)

{-| `System.processIdentity` reports a positive OS PID and (on macOS/Linux
native) a non-empty start-time token.
-}

-- CHECK: pid-positive: True
-- CHECK: pid-stable: True
-- CHECK: start-ok: True
-- EXIT: 0

import Stream
import System
import Task


boolString : Bool -> String
boolString b =
    if b then
        "True"

    else
        "False"


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram
        (\env ->
            Task.map2 Tuple.pair System.processIdentity System.processIdentity
                |> Task.andThen
                    (\( id1, id2 ) ->
                        let
                            startOk =
                                case id1.startTime of
                                    Nothing ->
                                        True

                                    Just s ->
                                        not (String.isEmpty s) && id1.startTime == id2.startTime

                            lines =
                                [ "pid-positive: " ++ boolString (id1.pid > 0)
                                , "pid-stable: " ++ boolString (id1.pid == id2.pid)
                                , "start-ok: " ++ boolString startOk
                                ]
                        in
                        Stream.logLine (String.join "\n" lines) env.stdout
                    )
        )
