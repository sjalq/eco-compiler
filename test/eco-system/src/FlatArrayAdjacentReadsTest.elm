module FlatArrayAdjacentReadsTest exposing (main)

{-| A run of checked reads can straddle either end of a published array.
Every missing element must still use its own default. A wrapped index
must not let the whole run take the fast path.
-}

-- CHECK: runs: [[9,8,7,1],[9,8,1,2],[9,1,2,3],[1,2,3,4],[2,3,4,5],[3,4,5,6],[4,5,7,6],[5,8,7,6],[9,8,7,6]]
-- CHECK: short: [1,2,7,6]
-- CHECK: empty: [9,8,7,6]
-- CHECK: wrapped: [9,8,7,6]

import Bitwise
import FlatArray exposing (FlatArray)
import System
import Task


read : FlatArray Int -> Int -> List Int
read array i =
    let
        a =
            FlatArray.get i array |> Maybe.withDefault 9

        b =
            FlatArray.get (i + 1) array |> Maybe.withDefault 8

        c =
            FlatArray.get (i + 2) array |> Maybe.withDefault 7

        d =
            FlatArray.get (i + 3) array |> Maybe.withDefault 6
    in
    [ a, b, c, d ]


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram (\_ -> Task.succeed (report ()))


report : () -> ()
report () =
    let
        array =
            FlatArray.fromList [ 1, 2, 3, 4, 5 ]

        _ =
            Debug.log "runs" (List.map (read array) (List.range -3 5))

        _ =
            Debug.log "short" (read (FlatArray.fromList [ 1, 2 ]) 0)

        _ =
            Debug.log "empty" (read FlatArray.empty 0)

        _ =
            Debug.log "wrapped" (read array (Bitwise.shiftRightZfBy 1 -1))
    in
    ()
