module BytesCapturedReaderTest exposing (main)

{-| A map4 decoder captures a partially applied reader four times.
Exercise both byte orders and failure on a truncated final word.
-}

-- CHECK: big: Just [1,2,3,4]
-- CHECK: little: Just [16777216,33554432,50331648,67108864]
-- CHECK: short: Nothing

import Bytes exposing (Bytes, Endianness(..))
import Bytes.Decode as D
import Bytes.Encode as E
import Html exposing (text)


words : Endianness -> D.Decoder (List Int)
words order =
    let
        word =
            D.unsignedInt32 order
    in
    D.map4 (\a b c d -> [ a, b, c, d ]) word word word word


decode : Endianness -> Bytes -> Maybe (List Int)
decode order input =
    D.decode (words order) input


main =
    let
        input =
            E.encode (E.sequence (List.map (E.unsignedInt32 BE) [ 1, 2, 3, 4 ]))

        _ =
            Debug.log "big" (decode BE input)

        _ =
            Debug.log "little" (decode LE input)

        _ =
            Debug.log "short" (D.decode (D.bytes 15) input |> Maybe.andThen (decode BE))
    in
    text "done"
