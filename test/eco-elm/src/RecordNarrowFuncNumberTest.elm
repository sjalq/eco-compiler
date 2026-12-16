module RecordNarrowFuncNumberTest exposing (main)

{-| C010: An extensible record carrying both a function field and a number field
enters `valueMulti`. Accessing one field must not overwrite the record's row
extension variable in `enrichedSubst` with an empty record, or the specialized
definition and its callers would disagree on record field slots (`MONO_007`).
-}

-- CHECK: results: [636,34,638,42,640,50]

import Html exposing (text)


results : Int -> List Int
results i =
    let
        bumpAndApply previous =
            case previous of
                Just value ->
                    let
                        next =
                            { value | total = value.total + 1 }
                    in
                    next.apply next.total

                Nothing ->
                    0

        integers =
            { apply = \x -> x * 2
            , label = "int"
            , revision = i + 1
            , total = i + 317
            }

        floats =
            { apply = \x -> x * 2
            , label = "float"
            , revision = i + 1
            , total = toFloat i + 3.25
            }
    in
    [ bumpAndApply (Just integers)
    , round (4 * bumpAndApply (Just floats))
    ]


main =
    let
        _ =
            Debug.log "results" (List.concatMap results [ 0, 1, 2 ])
    in
    text "done"
