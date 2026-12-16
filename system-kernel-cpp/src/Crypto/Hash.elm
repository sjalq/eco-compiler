module Crypto.Hash exposing (sha256, sha256Hex)

{-| Cryptographic hash functions over `Bytes`.

@docs sha256, sha256Hex

-}

import Bytes exposing (Bytes)
import Eco.Kernel.Crypto


{-| Compute the 32-byte FIPS 180-4 SHA-256 digest of a `Bytes` value.
-}
sha256 : Bytes -> Bytes
sha256 =
    Eco.Kernel.Crypto.sha256


{-| Compute the 64-character lowercase hexadecimal FIPS 180-4 SHA-256 digest of a `Bytes` value.
-}
sha256Hex : Bytes -> String
sha256Hex =
    Eco.Kernel.Crypto.sha256Hex
