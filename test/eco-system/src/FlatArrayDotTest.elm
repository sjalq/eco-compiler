module FlatArrayDotTest exposing (main)

{-| Native and JS parity for slice arithmetic and transient SQ8 screens.
-}

-- CHECK: dot-order: True
-- CHECK: dot-bounds: True
-- CHECK: sq8-invalid: True
-- CHECK: sq8-bound: True
-- CHECK: sq8-peaks: True
-- CHECK: sq8-wide: True
-- CHECK: sq8-uneven: True
-- EXIT: 0

import FlatArray
import Stream
import System


check : String -> Bool -> String
check name ok =
    name
        ++ (if ok then
                ": True"

            else
                ": False"
           )


bounds : Int -> Bool
bounds width =
    let
        sign i =
            if modBy 3 i == 0 then
                -1.0

            else
                1.0

        unit =
            1.0 / sqrt (toFloat width)

        x =
            FlatArray.initialize width (\i -> unit * sign i)

        rows =
            FlatArray.initialize (2 * width) (\i -> unit * sign (i + 1))

        q =
            FlatArray.packSq8 width x

        m =
            FlatArray.packSq8 width rows

        upper =
            FlatArray.maxSq8Dot q m

        worst =
            max (FlatArray.dotFloat64Slice rows 0 x width) (FlatArray.dotFloat64Slice rows width x width)
    in
    FlatArray.sq8Width m
        == 2
        * (width + 28)
        && upper
        >= worst
        && upper
        < worst
        + 0.001


wideBounds : Int -> Bool
wideBounds width =
    let
        unit =
            1.0 / sqrt (toFloat width)

        query =
            FlatArray.packSq8 width (FlatArray.repeat width unit)

        rows =
            FlatArray.packSq8 width (FlatArray.repeat (2 * width) unit)
    in
    FlatArray.sq8Width query == 2 * width + 28
        && FlatArray.maxSq8Dot query rows >= 1.0
        && FlatArray.maxSq8Dot query rows < 1.001
        && isInfinite (FlatArray.maxSq8Dot rows query)


unevenBounds : Int -> Bool
unevenBounds offset =
    let
        width =
            1536

        row shift i =
            if i == shift then
                300.0

            else
                toFloat (modBy 71 (i + shift * 19) - 35)

        unit shift =
            let
                raw =
                    FlatArray.initialize width (row shift)

                norm =
                    sqrt (FlatArray.dotFloat64Slice raw 0 raw width)
            in
            FlatArray.initialize width (\i -> row shift i / norm)

        query =
            unit 0

        a =
            unit offset

        b =
            unit (offset + 1)

        rows =
            FlatArray.initialize (2 * width)
                (\i ->
                    if i < width then
                        FlatArray.get i a |> Maybe.withDefault 0

                    else
                        FlatArray.get (i - width) b |> Maybe.withDefault 0
                )

        score =
            max (FlatArray.dotFloat64Slice a 0 query width) (FlatArray.dotFloat64Slice b 0 query width)

        upper =
            FlatArray.maxSq8Dot (FlatArray.packSq8 width query) (FlatArray.packSq8 width rows)
    in
    upper >= score && upper < score + 0.02


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram
        (\env ->
            let
                data =
                    FlatArray.fromList [ 3.0, 1.0e20, 2.0, -1.0e20, 3.0, 4.0, 5.0, 6.0 ]

                q =
                    FlatArray.repeat 8 1.0

                dot =
                    FlatArray.dotFloat64Slice data 1 q 7

                axis =
                    FlatArray.packSq8 2 (FlatArray.fromList [ 0.0, -1.0 ])

                invalid =
                    FlatArray.packSq8 4 q

                peaked =
                    FlatArray.packSq8 2 (FlatArray.fromList [ 0.6, 0.8 ])

                other =
                    FlatArray.packSq8 2 (FlatArray.fromList [ 0.8, 0.6 ])

                peaks =
                    FlatArray.maxSq8Dot peaked other

                lines =
                    [ check "dot-order" (dot == 15.0 && FlatArray.dotFloat64Slice data 8 q 0 == 0.0)
                    , check "dot-bounds"
                        (isNaN (FlatArray.dotFloat64Slice data -1 q 2)
                            && isNaN (FlatArray.dotFloat64Slice data 2 q 7)
                            && isNaN (FlatArray.dotFloat64Slice data 0 FlatArray.empty 1)
                        )
                    , check "sq8-invalid"
                        (FlatArray.sq8Width invalid
                            == 0
                            && FlatArray.sq8Width (FlatArray.packSq8 3 q)
                            == 0
                            && isInfinite (FlatArray.maxSq8Dot axis invalid)
                            && isInfinite (FlatArray.maxSq8Dot invalid invalid)
                        )
                    , check "sq8-bound" (List.all bounds [ 1, 2, 7, 8, 15, 16, 17, 127, 1536, 16384 ])
                    , check "sq8-peaks" (peaks >= 0.96 && peaks < 0.961 && FlatArray.maxSq8Dot axis axis >= 1.0)
                    , check "sq8-wide" (List.all wideBounds [ 1536, 2047, 2048, 2049, 65536 ])
                    , check "sq8-uneven" (List.all unevenBounds [ 0, 1, 2, 17, 127, 1534 ])
                    ]
            in
            Stream.logLine (String.join "\n" lines) env.stdout
        )
