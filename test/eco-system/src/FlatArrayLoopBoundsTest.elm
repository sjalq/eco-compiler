module FlatArrayLoopBoundsTest exposing (main)

{-| Verify counted `FlatArray` loops (4-way unrolled dot product and 1-way
`i >= dim` loops) across full in-bounds ranges, short arrays, negative base
offsets, empty ranges, non-multiple lengths, and overflow-adjacent bases.
-}

-- CHECK: dot-full: 1496
-- CHECK: dot-odd: 385
-- CHECK: dot-offset: 2584
-- CHECK: dot-short: 55
-- CHECK: dot-negbase: 26
-- CHECK: dot-empty: 0
-- CHECK: dot-maxbase: 0
-- CHECK: sum-full: 136
-- CHECK: sum-short: 26
-- CHECK: sum-neg: 58
-- EXIT: 0

import FlatArray exposing (FlatArray)
import Stream
import System


dotFlatSlice : FlatArray Float -> Int -> FlatArray Float -> Int -> Float
dotFlatSlice data baseOff qArr dim =
    let
        limit4 =
            dim - 3

        loop4 i s0 s1 s2 s3 =
            if i < limit4 then
                let
                    o =
                        baseOff + i

                    a0 =
                        FlatArray.get o data |> Maybe.withDefault 0.0

                    b0 =
                        FlatArray.get i qArr |> Maybe.withDefault 0.0

                    a1 =
                        FlatArray.get (o + 1) data |> Maybe.withDefault 0.0

                    b1 =
                        FlatArray.get (i + 1) qArr |> Maybe.withDefault 0.0

                    a2 =
                        FlatArray.get (o + 2) data |> Maybe.withDefault 0.0

                    b2 =
                        FlatArray.get (i + 2) qArr |> Maybe.withDefault 0.0

                    a3 =
                        FlatArray.get (o + 3) data |> Maybe.withDefault 0.0

                    b3 =
                        FlatArray.get (i + 3) qArr |> Maybe.withDefault 0.0
                in
                loop4 (i + 4) (s0 + a0 * b0) (s1 + a1 * b1) (s2 + a2 * b2) (s3 + a3 * b3)

            else
                loop1 i ((s0 + s1) + (s2 + s3))

        loop1 i s =
            if i >= dim then
                s

            else
                let
                    a =
                        FlatArray.get (baseOff + i) data |> Maybe.withDefault 0.0

                    b =
                        FlatArray.get i qArr |> Maybe.withDefault 0.0
                in
                loop1 (i + 1) (s + a * b)
    in
    loop4 0 0.0 0.0 0.0 0.0


sumGe : FlatArray Int -> Int -> Int -> Int
sumGe arr start end =
    let
        loop i acc =
            if i >= end then
                acc

            else
                let
                    v =
                        FlatArray.get i arr |> Maybe.withDefault 10
                in
                loop (i + 1) (acc + v)
    in
    loop start 0


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram
        (\env ->
            let
                f16 =
                    FlatArray.initialize 16 (\i -> toFloat (i + 1))

                f24 =
                    FlatArray.initialize 24 (\i -> toFloat (i + 1))

                f5 =
                    FlatArray.initialize 5 (\i -> toFloat (i + 1))

                i16 =
                    FlatArray.initialize 16 (\i -> i + 1)

                i3 =
                    FlatArray.initialize 3 (\i -> i + 1)

                halfMax =
                    1073741824 * 1073741824 * 4

                maxBase =
                    (halfMax - 1) + halfMax - 2

                fmt f =
                    String.fromInt (round f)

                lines =
                    [ "dot-full: " ++ fmt (dotFlatSlice f16 0 f16 16)
                    , "dot-odd: " ++ fmt (dotFlatSlice f16 0 f16 10)
                    , "dot-offset: " ++ fmt (dotFlatSlice f24 8 f16 16)
                    , "dot-short: " ++ fmt (dotFlatSlice f5 0 f16 16)
                    , "dot-negbase: " ++ fmt (dotFlatSlice f16 -2 f5 5)
                    , "dot-empty: " ++ fmt (dotFlatSlice f16 0 f16 0)
                    , "dot-maxbase: " ++ fmt (dotFlatSlice f16 maxBase f5 5)
                    , "sum-full: " ++ String.fromInt (sumGe i16 0 16)
                    , "sum-short: " ++ String.fromInt (sumGe i3 0 5)
                    , "sum-neg: " ++ String.fromInt (sumGe i16 -3 7)
                    ]
            in
            Stream.logLine (String.join "\n" lines) env.stdout
        )
