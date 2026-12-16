module FlatArrayGetCaseTest exposing (main)

{-| An immediately consumed get must keep the bounds check and load,
without allocating a Just. Cover a default, a tail call that uses the
field twice, and a boxed element. FlatArrayTest covers escaping results.
-}

-- CHECK: floats: [7.5,0.5,1.5,7.5]
-- CHECK: empty: 7.5
-- CHECK: loop: 28
-- CHECK: records: ["missing","eco!","missing"]
-- CHECK-MLIR: eco.span.load
-- CHECK-MLIR-NOT: constructor = "Just"

import FlatArray exposing (FlatArray)
import System
import Task


read : FlatArray Float -> Int -> Float
read array index =
    FlatArray.get index array |> Maybe.withDefault 7.5


loop : FlatArray Int -> Int -> Int -> Int
loop array index acc =
    case FlatArray.get index array of
        Just n ->
            loop array (index + 1) (acc + n * n)

        Nothing ->
            acc


label : FlatArray { name : String } -> Int -> String
label array index =
    case FlatArray.get index array of
        Nothing ->
            "missing"

        Just r ->
            r.name ++ "!"


main : Platform.Program System.Environment () ()
main =
    System.simpleProgram (\_ -> Task.succeed (report ()))


report : () -> ()
report () =
    let
        _ =
            Debug.log "floats" (List.map (read (FlatArray.fromList [ 0.5, 1.5 ])) [ -1, 0, 1, 2 ])

        _ =
            Debug.log "empty" (read FlatArray.empty 0)

        _ =
            Debug.log "loop" (loop (FlatArray.fromList [ 2, 2, 2, 4 ]) 0 0)

        _ =
            Debug.log "records" (List.map (label (FlatArray.fromList [ { name = "eco" } ])) [ -1, 0, 1 ])
    in
    ()
