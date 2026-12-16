module FlatArrayLoopLengthTest exposing (main)

{-| The two arrays have different bounds. A step can miss on the
left, the right, both or neither. The exit allocates a list and must
see the final index and both accumulators, even after zero steps.
-}

-- CHECK: lengths: [[0,0,0],[2,26,51],[4,121,37],[6,99,39],[8,101,41]]
-- CHECK: negative: [2,28,53]
-- CHECK: empty: [2,2,2]

import FlatArray exposing (FlatArray)
import System
import Task


products : FlatArray Int -> FlatArray Int -> Int -> Int -> List Int
products left right start end =
    let
        step i even odd =
            if i < end then
                let
                    x0 =
                        FlatArray.get i left |> Maybe.withDefault -1

                    x1 =
                        FlatArray.get (i + 1) left |> Maybe.withDefault -1

                    y0 =
                        FlatArray.get i right |> Maybe.withDefault -2

                    y1 =
                        FlatArray.get (i + 1) right |> Maybe.withDefault -2
                in
                step (i + 2) (even + x0 * y0) (odd + x1 * y1)

            else
                [ i, even, odd ]
    in
    step start 0 0


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram (\_ -> Task.succeed (report ()))


report : () -> ()
report () =
    let
        run =
            products (FlatArray.fromList [ 2, 3, 5, 7, 11 ]) (FlatArray.fromList [ 13, 17, 19 ])

        _ =
            Debug.log "lengths" (List.map (run 0) [ 0, 2, 4, 6, 8 ])

        _ =
            Debug.log "negative" (run -2 2)

        _ =
            Debug.log "empty" (products FlatArray.empty FlatArray.empty 0 2)
    in
    ()
