module RecordNarrowNestedTest exposing (main)

{-| C011: Narrow extensible records nested inside tuples, `Maybe`, lists, and
equal-key outer records must retain their full field layouts through pattern
destructuring and numeric record updates (`MONO_007`).
-}

-- CHECK: nested: [317,318,317,318,317,318,318,17,318,17]

import Html exposing (text)


type Box a
    = Box a


type alias Entry =
    { label : String, revision : Int, total : Int }


entry : Int -> Entry
entry i =
    { label = "entry", revision = i + 1, total = i + 317 }


fromTuple : Int -> List Int
fromTuple i =
    let
        read pair =
            case pair of
                Just ( value, tag ) ->
                    value.total + tag

                Nothing ->
                    -1
    in
    [ read (Just ( entry i, 0 ))
    , read (Just ( entry (i + 1), 0 ))
    ]


fromNestedMaybe : Int -> List Int
fromNestedMaybe i =
    let
        read wrapped =
            case wrapped of
                Box (Just value) ->
                    value.total

                Box Nothing ->
                    -1
    in
    [ read (Box (Just (entry i)))
    , read (Box (Just (entry (i + 1))))
    ]


fromOuterRecord : Int -> List Int
fromOuterRecord i =
    let
        read wrapped =
            case wrapped of
                Just outer ->
                    outer.inner.total

                Nothing ->
                    -1
    in
    [ read (Just { inner = entry i })
    , read (Just { inner = entry (i + 1) })
    ]


numericTupleUpdate : Int -> List Int
numericTupleUpdate i =
    let
        bump wrapped =
            case wrapped of
                Just ( value, tag ) ->
                    let
                        updated =
                            ( { value | total = value.total + 1 }, tag )
                    in
                    Tuple.first updated |> .total

                Nothing ->
                    0

        integers =
            { label = "int", revision = i + 1, total = i + 317 }

        floats =
            { label = "float", revision = i + 1, total = toFloat i + 3.25 }
    in
    [ bump (Just ( integers, "a" ))
    , round (4 * bump (Just ( floats, "b" )))
    ]


numericOuterRecordUpdate : Int -> List Int
numericOuterRecordUpdate i =
    let
        bump wrapped =
            case wrapped of
                Just outer ->
                    let
                        inner =
                            outer.inner

                        updated =
                            { outer | inner = { inner | total = inner.total + 1 } }
                    in
                    updated.inner.total

                Nothing ->
                    0

        integers =
            { inner = { label = "int", revision = i + 1, total = i + 317 } }

        floats =
            { inner = { label = "float", revision = i + 1, total = toFloat i + 3.25 } }
    in
    [ bump (Just integers)
    , round (4 * bump (Just floats))
    ]


main =
    let
        _ =
            Debug.log "nested"
                (fromTuple 0
                    ++ fromNestedMaybe 0
                    ++ fromOuterRecord 0
                    ++ numericTupleUpdate 0
                    ++ numericOuterRecordUpdate 0
                )
    in
    text "done"
