module CryptoHashTest exposing (main)

{-| `Crypto.Hash.sha256` and `Crypto.Hash.sha256Hex` checked against official
NIST FIPS 180-4 SHA-256 test vectors, block-boundary lengths (55, 56, 64),
copied and sliced `Bytes` views, and large buffers on both native and JS
backends.
-}

-- CHECK: empty: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
-- CHECK: abc: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
-- CHECK: nist448: 248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1
-- CHECK: len55: 9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318
-- CHECK: len56: b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a
-- CHECK: len64: ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb
-- CHECK: million-a-1000: 41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3
-- CHECK: raw-len: 32
-- CHECK: raw-matches-hex: True
-- CHECK: slice-abc: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
-- CHECK: slice-len56: b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a
-- EXIT: 0

import Bitwise
import Bytes exposing (Bytes)
import Bytes.Decode as BD
import Bytes.Encode as BE
import Crypto.Hash
import Stream
import System


encodeStr : String -> Bytes
encodeStr s =
    BE.encode (BE.string s)


hexDigit : Int -> String
hexDigit n =
    case n of
        0 -> "0"
        1 -> "1"
        2 -> "2"
        3 -> "3"
        4 -> "4"
        5 -> "5"
        6 -> "6"
        7 -> "7"
        8 -> "8"
        9 -> "9"
        10 -> "a"
        11 -> "b"
        12 -> "c"
        13 -> "d"
        14 -> "e"
        _ -> "f"


bytesToHex : Bytes -> String
bytesToHex bs =
    let
        step ( remaining, acc ) =
            if remaining <= 0 then
                BD.succeed (BD.Done (String.concat (List.reverse acc)))

            else
                BD.map
                    (\b ->
                        BD.Loop
                            ( remaining - 1
                            , (hexDigit (Bitwise.shiftRightZfBy 4 b) ++ hexDigit (Bitwise.and 15 b)) :: acc
                            )
                    )
                    BD.unsignedInt8
    in
    BD.decode (BD.loop ( Bytes.width bs, [] ) step) bs
        |> Maybe.withDefault "decode-failed"


boolString : Bool -> String
boolString b =
    if b then
        "True"

    else
        "False"


sliceBytes : Int -> Int -> Bytes -> Bytes
sliceBytes off len bs =
    BD.decode (BD.bytes off |> BD.andThen (\_ -> BD.bytes len)) bs
        |> Maybe.withDefault (BE.encode (BE.sequence []))


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram
        (\env ->
            let
                emptyBytes =
                    BE.encode (BE.sequence [])

                abcBytes =
                    encodeStr "abc"

                rawAbc =
                    Crypto.Hash.sha256 abcBytes

                hexAbc =
                    Crypto.Hash.sha256Hex abcBytes

                paddedAbc =
                    encodeStr (String.repeat 128 "x" ++ "abc" ++ String.repeat 128 "y")

                slicedAbc =
                    sliceBytes 128 3 paddedAbc

                paddedLen56 =
                    encodeStr (String.repeat 128 "x" ++ String.repeat 56 "a" ++ String.repeat 128 "y")

                slicedLen56 =
                    sliceBytes 128 56 paddedLen56

                lines =
                    [ "empty: " ++ Crypto.Hash.sha256Hex emptyBytes
                    , "abc: " ++ hexAbc
                    , "nist448: " ++ Crypto.Hash.sha256Hex (encodeStr "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
                    , "len55: " ++ Crypto.Hash.sha256Hex (encodeStr (String.repeat 55 "a"))
                    , "len56: " ++ Crypto.Hash.sha256Hex (encodeStr (String.repeat 56 "a"))
                    , "len64: " ++ Crypto.Hash.sha256Hex (encodeStr (String.repeat 64 "a"))
                    , "million-a-1000: " ++ Crypto.Hash.sha256Hex (encodeStr (String.repeat 1000 "a"))
                    , "raw-len: " ++ String.fromInt (Bytes.width rawAbc)
                    , "raw-matches-hex: " ++ boolString (bytesToHex rawAbc == hexAbc)
                    , "slice-abc: " ++ Crypto.Hash.sha256Hex slicedAbc
                    , "slice-len56: " ++ Crypto.Hash.sha256Hex slicedLen56
                    ]
            in
            Stream.logLine (String.join "\n" lines) env.stdout
        )
