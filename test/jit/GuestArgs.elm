module GuestArgs exposing (main)

{-| Prints every argument, including argv[0], in an unambiguous JSON array.
The standalone runtime probe compares it with the exact original strings.
-}

import Json.Encode as Encode
import Stream
import System


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram
        (\env ->
            Stream.logLine
                ("GUEST_ARGS=["
                    ++ String.join "," (List.map (Encode.encode 0 << Encode.string) env.args)
                    ++ "]"
                )
                env.stdout
        )
