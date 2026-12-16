module RecordNarrowNumericUpdateTest exposing (main)

{-| A local function updates one field under `Just`. The two calls need
different numeric specializations of the updated record. In both, `total`
comes after `revision`. The demand for `next.total` must keep the other
fields of the binding even when the demanded type only names `total`.
-}

-- CHECK: totals: [318,17,319,21,320,25]

import Html exposing (text)


totals : Int -> List Int
totals i =
    let
        increment previous =
            case previous of
                Just value ->
                    let
                        next =
                            { value | total = value.total + 1 }
                    in
                    next.total

                Nothing ->
                    0

        integers =
            { label = "int", revision = i + 1, total = i + 317 }

        floats =
            { label = "float", revision = i + 1, total = toFloat i + 3.25 }
    in
    [ increment (Just integers)
    , round (4 * increment (Just floats))
    ]


main =
    let
        _ =
            Debug.log "totals" (List.concatMap totals [ 0, 1, 2 ])
    in
    text "done"
