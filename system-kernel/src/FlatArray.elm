module FlatArray exposing
    ( FlatArray
    , empty, initialize, repeat, fromList, fromArray, fromBytesFloat64
    , isEmpty, length, get
    , dotFloat64Slice, Sq8, packSq8, sq8Width, maxSq8Dot
    , append, slice
    , toList, toIndexedList, toArray, toIndexedArray, toBytesFloat64
    , map, indexedMap, foldl, foldr
    )

{-| An immutable array kept in one flat block of memory.

Natively a `FlatArray` is a single heap array with its elements side by side (an Int, Float or Char
array holds them unboxed), so `get` is one bounds check and one load, where elm/core's `Array` walks
a tree. The price is that there is no cheap way to change one: every operation that builds a
`FlatArray` copies all of it, so the API has no `set` or `push`. Build one at once, with `fromList`,
`initialize` or `map`, and then read from it; for an array that changes, use `Array`.

In a JavaScript build a `FlatArray` is a JavaScript array.


# FlatArrays

@docs FlatArray


# Creation

@docs empty, initialize, repeat, fromList, fromArray, fromBytesFloat64


# Query

@docs isEmpty, length, get
@docs dotFloat64Slice, Sq8, packSq8, sq8Width, maxSq8Dot


# Combining

@docs append, slice


# Lists and Arrays

@docs toList, toIndexedList, toArray, toIndexedArray, toBytesFloat64


# Transform

@docs map, indexedMap, foldl, foldr

-}

import Array exposing (Array)
import Bytes exposing (Bytes, Endianness(..))
import Eco.Kernel.FlatArray
import JsArray exposing (JsArray)


{-| A fixed-length array of values of type `a`, stored flat.
-}
type FlatArray a
    = FlatArray (JsArray a)


{-| An array with no elements.
-}
empty : FlatArray a
empty =
    FlatArray JsArray.empty


{-| `initialize n f` is the array of length `n` whose element `i` is `f i`. A negative `n` gives the
empty array.

    initialize 4 identity == fromList [ 0, 1, 2, 3 ]

    initialize 4 (\n -> n * n) == fromList [ 0, 1, 4, 9 ]

-}
initialize : Int -> (Int -> a) -> FlatArray a
initialize n f =
    if n <= 0 then
        empty

    else
        FlatArray (JsArray.initialize n 0 f)


{-| `repeat n x` is the array of length `n` whose every element is `x`. A negative `n` gives the empty
array.

    repeat 3 0 == fromList [ 0, 0, 0 ]

-}
repeat : Int -> a -> FlatArray a
repeat n x =
    initialize n (\_ -> x)


{-| The array of the list's elements, in order.
-}
fromList : List a -> FlatArray a
fromList list =
    case list of
        [] ->
            empty

        _ ->
            FlatArray (Tuple.first (JsArray.initializeFromList (List.length list) list))


{-| The `FlatArray` of an `Array`'s elements, in order.
-}
fromArray : Array a -> FlatArray a
fromArray array =
    let
        n =
            Array.length array
    in
    if n == 0 then
        empty

    else
        FlatArray (Tuple.first (JsArray.initializeFromList n (Array.toList array)))


{-| Whether the array has no elements.
-}
isEmpty : FlatArray a -> Bool
isEmpty (FlatArray array) =
    JsArray.length array == 0


{-| The number of elements.
-}
length : FlatArray a -> Int
length (FlatArray array) =
    JsArray.length array


{-| The element at an index, or `Nothing` when the index is out of range.

    get 0 (fromList [ 'a', 'b' ]) == Just 'a'

    get 2 (fromList [ 'a', 'b' ]) == Nothing

    get -1 (fromList [ 'a', 'b' ]) == Nothing

-}
get : Int -> FlatArray a -> Maybe a
get index (FlatArray array) =
    -- Check the upper bound first so inlined reads can share the length.
    if index < JsArray.length array && index >= 0 then
        Just (JsArray.unsafeGet index array)

    else
        Nothing


{-| The elements of the first array followed by those of the second. Copies both.
-}
append : FlatArray a -> FlatArray a -> FlatArray a
append (FlatArray first) (FlatArray second) =
    if JsArray.length second == 0 then
        FlatArray first

    else if JsArray.length first == 0 then
        FlatArray second

    else
        FlatArray (JsArray.appendN (JsArray.length first + JsArray.length second) first second)


{-| `slice start end array` is the elements from index `start` up to, but not including, index `end`.
A negative index counts from the end, as in `Array.slice`, and the range is cut to the array.

    slice 1 3 (fromList [ 0, 1, 2, 3, 4 ]) == fromList [ 1, 2 ]

    slice 1 -1 (fromList [ 0, 1, 2, 3, 4 ]) == fromList [ 1, 2, 3 ]

-}
slice : Int -> Int -> FlatArray a -> FlatArray a
slice start end (FlatArray array) =
    let
        len =
            JsArray.length array

        from =
            clampIndex len start

        to =
            clampIndex len end
    in
    if from == 0 && to == len then
        FlatArray array

    else if from >= to then
        empty

    else
        FlatArray (JsArray.slice from to array)


clampIndex : Int -> Int -> Int
clampIndex len index =
    if index < 0 then
        max 0 (len + index)

    else
        min len index


{-| The elements as a list, in order.
-}
toList : FlatArray a -> List a
toList (FlatArray array) =
    JsArray.foldr (::) [] array


{-| The elements paired with their indexes, in order.

    toIndexedList (fromList [ 'a', 'b' ]) == [ ( 0, 'a' ), ( 1, 'b' ) ]

-}
toIndexedList : FlatArray a -> List ( Int, a )
toIndexedList (FlatArray array) =
    JsArray.foldr
        (\x ( i, list ) -> ( i - 1, ( i, x ) :: list ))
        ( JsArray.length array - 1, [] )
        array
        |> Tuple.second


{-| The elements as an elm/core `Array`, in order.
-}
toArray : FlatArray a -> Array a
toArray (FlatArray array) =
    Array.initialize (JsArray.length array) (\i -> JsArray.unsafeGet i array)


{-| The elements paired with their indexes as an elm/core `Array`, in order.
-}
toIndexedArray : FlatArray a -> Array ( Int, a )
toIndexedArray (FlatArray array) =
    Array.initialize (JsArray.length array) (\i -> ( i, JsArray.unsafeGet i array ))


{-| Apply a function to every element.
-}
map : (a -> b) -> FlatArray a -> FlatArray b
map f (FlatArray array) =
    FlatArray (JsArray.map f array)


{-| Apply a function to every element and its index.

    indexedMap (\i x -> i * x) (fromList [ 5, 5, 5 ]) == fromList [ 0, 5, 10 ]

-}
indexedMap : (Int -> a -> b) -> FlatArray a -> FlatArray b
indexedMap f (FlatArray array) =
    FlatArray (JsArray.indexedMap f 0 array)


{-| Reduce the array from the left (index 0 first).
-}
foldl : (a -> b -> b) -> b -> FlatArray a -> b
foldl f acc (FlatArray array) =
    JsArray.foldl f acc array


{-| Reduce the array from the right (the last index first).

    foldr (::) [] (fromList [ 1, 2, 3 ]) == [ 1, 2, 3 ]

-}
foldr : (a -> b -> b) -> b -> FlatArray a -> b
foldr f acc (FlatArray array) =
    JsArray.foldr f acc array


{-| Decode `count` contiguous IEEE-754 64-bit floats starting at byte `offset`
in `bytes` into an unboxed `FlatArray Float`, returning `Nothing` if `offset` or
`count` is negative or extends past the end of `bytes`.
-}
fromBytesFloat64 : Endianness -> Int -> Int -> Bytes -> Maybe (FlatArray Float)
fromBytesFloat64 endianness offset count bytes =
    let
        avail =
            Bytes.width bytes - offset
    in
    if offset < 0 || count < 0 || avail < 0 || count > avail // 8 then
        Nothing

    else if count == 0 then
        Just empty

    else
        Just (FlatArray (kDecodeFloat64Array (endianness == LE) offset count bytes))


{-| Encode every element of a `FlatArray Float` into contiguous IEEE-754 64-bit
floats in the given byte order.
-}
toBytesFloat64 : Endianness -> FlatArray Float -> Bytes
toBytesFloat64 endianness (FlatArray array) =
    kEncodeFloat64Array (endianness == LE) array


kDecodeFloat64Array : Bool -> Int -> Int -> Bytes -> JsArray Float
kDecodeFloat64Array =
    Eco.Kernel.FlatArray.decodeFloat64Array


kEncodeFloat64Array : Bool -> JsArray Float -> Bytes
kEncodeFloat64Array =
    Eco.Kernel.FlatArray.encodeFloat64Array


{-| Dot product of `count` elements starting at `offset` in the first array
and at zero in the second. Uses four binary64 accumulators, combines
`(s0 + s1) + (s2 + s3)`, then adds the remaining products. Returns NaN for
out-of-bounds slices. The native loop allocates no heap objects.
-}
dotFloat64Slice : FlatArray Float -> Int -> FlatArray Float -> Int -> Float
dotFloat64Slice (FlatArray data) offset (FlatArray query) count =
    kDotFloat64Slice data offset query count


kDotFloat64Slice : JsArray Float -> Int -> JsArray Float -> Int -> Float
kDotFloat64Slice =
    Eco.Kernel.FlatArray.dotFloat64Slice


{-| Opaque, transient scalar-quantized unit vectors. Multi-row slabs use
one signed byte per dimension. Single rows, including the query, use two
bytes per dimension to narrow the screening bound. Each row also stores
its normalized scale, error radius and largest coordinate with its index.
-}
type Sq8
    = Sq8 Int Bytes


{-| Pack complete, consecutive rows of 1 to 65536 dimensions. Invalid
input, including squared norms more than 1e-8 from one, gives an empty
screen that disables pruning. Never persist this private representation.
-}
packSq8 : Int -> FlatArray Float -> Sq8
packSq8 width (FlatArray array) =
    Sq8 width (kPackSq8 width array)


kPackSq8 : Int -> JsArray Float -> Bytes
kPackSq8 =
    Eco.Kernel.FlatArray.packSq8


{-| Byte count of the packed data.
-}
sq8Width : Sq8 -> Int
sq8Width (Sq8 _ bytes) =
    Bytes.width bytes


{-| A conservative upper bound on any dot product between the first
argument (one unit vector) and a matrix of unit vectors. Returns positive
infinity if the inputs are empty or incompatible. Use only for rejecting
strictly worse rows, and compute final scores from the original vectors.
-}
maxSq8Dot : Sq8 -> Sq8 -> Float
maxSq8Dot (Sq8 dim query) (Sq8 width rows) =
    if dim == width then
        kMaxSq8Dot dim query rows

    else
        1.0 / 0.0


kMaxSq8Dot : Int -> Bytes -> Bytes -> Float
kMaxSq8Dot =
    Eco.Kernel.FlatArray.maxSq8Dot
