module FlatArrayBytesTest exposing (main)

{-| `FlatArray.fromBytesFloat64` and `FlatArray.toBytesFloat64` in BE and LE
order across empty arrays, slices, negative/short bounds, and large buffers
exceeding the large-object threshold on both native and JS backends.
-}

-- CHECK: be-roundtrip: True
-- CHECK: le-roundtrip: True
-- CHECK: be-matches-encoder: True
-- CHECK: le-matches-encoder: True
-- CHECK: slice-decode: True
-- CHECK: empty-ok: True
-- CHECK: bounds-ok: True
-- CHECK: large-roundtrip: True
-- EXIT: 0

import Bytes exposing (Bytes, Endianness(..))
import Bytes.Decode as BD
import Bytes.Encode as BE
import Crypto.Hash
import FlatArray exposing (FlatArray)
import Stream
import System


boolString : Bool -> String
boolString b =
    if b then
        "True"

    else
        "False"


encodeViaBytes : Endianness -> List Float -> Bytes
encodeViaBytes order xs =
    BE.encode (BE.sequence (List.map (BE.float64 order) xs))


sliceBytes : Int -> Int -> Bytes -> Bytes
sliceBytes off len bs =
    BD.decode (BD.bytes off |> BD.andThen (\_ -> BD.bytes len)) bs
        |> Maybe.withDefault (BE.encode (BE.sequence []))


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram
        (\env ->
            let
                sample =
                    [ 0.0, -0.0, 1.5, -42.25, 3.141592653589793, 1.0e-300, 1.0e200 ]

                arr =
                    FlatArray.fromList sample

                beFast =
                    FlatArray.toBytesFloat64 BE arr

                leFast =
                    FlatArray.toBytesFloat64 LE arr

                beRef =
                    encodeViaBytes BE sample

                leRef =
                    encodeViaBytes LE sample

                beDec =
                    FlatArray.fromBytesFloat64 BE 0 (List.length sample) beFast

                leDec =
                    FlatArray.fromBytesFloat64 LE 0 (List.length sample) leFast

                padded =
                    BE.encode
                        (BE.sequence
                            [ BE.bytes (BE.encode (BE.string (String.repeat 96 "p")))
                            , BE.bytes beFast
                            , BE.bytes (BE.encode (BE.string (String.repeat 64 "q")))
                            ]
                        )

                sliced =
                    sliceBytes 96 (Bytes.width beFast) padded

                sliceDec =
                    FlatArray.fromBytesFloat64 BE 0 (List.length sample) sliced

                sliceOffDec =
                    FlatArray.fromBytesFloat64 BE 96 (List.length sample) padded

                unaligned =
                    BE.encode
                        (BE.sequence
                            [ BE.unsignedInt8 0xAA
                            , BE.unsignedInt8 0xBB
                            , BE.unsignedInt8 0xCC
                            , BE.bytes leFast
                            , BE.unsignedInt8 0xDD
                            ]
                        )

                unalignedDec =
                    FlatArray.fromBytesFloat64 LE 3 (List.length sample) unaligned

                emptyBytes =
                    FlatArray.toBytesFloat64 BE FlatArray.empty

                emptyOk =
                    Bytes.width emptyBytes == 0
                        && FlatArray.fromBytesFloat64 BE 0 0 emptyBytes == Just FlatArray.empty
                        && FlatArray.fromBytesFloat64 BE 1 0 beFast == Just FlatArray.empty

                boundsOk =
                    FlatArray.fromBytesFloat64 BE -1 1 beFast == Nothing
                        && FlatArray.fromBytesFloat64 BE 0 -1 beFast == Nothing
                        && FlatArray.fromBytesFloat64 BE 0 (List.length sample + 1) beFast == Nothing
                        && FlatArray.fromBytesFloat64 BE (Bytes.width beFast + 1) 0 beFast == Nothing
                        && FlatArray.fromBytesFloat64 BE 1 (List.length sample) beFast == Nothing

                largeArr =
                    FlatArray.initialize 4096 (\i -> toFloat i * 0.125 - 100.0)

                largeBe =
                    FlatArray.toBytesFloat64 BE largeArr

                largeDec =
                    FlatArray.fromBytesFloat64 BE 0 4096 largeBe

                largeLe =
                    FlatArray.toBytesFloat64 LE largeArr

                largeLeDec =
                    FlatArray.fromBytesFloat64 LE 0 4096 largeLe

                largeOk =
                    Bytes.width largeBe == 4096 * 8
                        && largeDec == Just largeArr
                        && (Maybe.map (FlatArray.toBytesFloat64 BE >> Crypto.Hash.sha256Hex) largeDec == Just (Crypto.Hash.sha256Hex largeBe))
                        && Bytes.width largeLe == 4096 * 8
                        && largeLeDec == Just largeArr
                        && (Maybe.map (FlatArray.toBytesFloat64 LE >> Crypto.Hash.sha256Hex) largeLeDec == Just (Crypto.Hash.sha256Hex largeLe))

                lines =
                    [ "be-roundtrip: " ++ boolString (beDec == Just arr)
                    , "le-roundtrip: " ++ boolString (leDec == Just arr)
                    , "be-matches-encoder: " ++ boolString (Crypto.Hash.sha256Hex beFast == Crypto.Hash.sha256Hex beRef)
                    , "le-matches-encoder: " ++ boolString (Crypto.Hash.sha256Hex leFast == Crypto.Hash.sha256Hex leRef)
                    , "slice-decode: " ++ boolString (sliceDec == Just arr && sliceOffDec == Just arr && unalignedDec == Just arr)
                    , "empty-ok: " ++ boolString emptyOk
                    , "bounds-ok: " ++ boolString boundsOk
                    , "large-roundtrip: " ++ boolString largeOk
                    ]
            in
            Stream.logLine (String.join "\n" lines) env.stdout
        )
