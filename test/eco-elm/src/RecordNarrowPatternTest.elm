module RecordNarrowPatternTest exposing (main)

{-| The local helper only sees `total` in the inferred type of the
record under `Just`. The actual record also has a `revision` at slot
zero. Reading `total` must use the same layout through the pattern as
through the direct access to `current`.
-}

-- CHECK: totals: [317,318,-1,319,318,319,-1,320]

import Html exposing (text)


type alias Entry =
    { label : String, revision : Int, total : Int }


entry : Int -> Entry
entry i =
    { label = "entry", revision = i + 1, total = i + 317 }


totals : Int -> List Int
totals i =
    let
        read previous current =
            let
                total =
                    case previous of
                        Just value ->
                            value.total

                        Nothing ->
                            -1
            in
            [ total, current.total ]

        step pair =
            read pair.before pair.after
    in
    List.concatMap step
        [ { before = Just (entry i), after = entry (i + 1) }
        , { before = Nothing, after = entry (i + 2) }
        ]


main =
    let
        _ =
            Debug.log "totals" (List.concatMap totals [ 0, 1 ])
    in
    text "done"
