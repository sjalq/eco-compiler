//===- CryptoExports.cpp - C exports of Eco.Kernel.Crypto -----------------===//
//
// `Crypto.sha256 : Bytes -> Bytes` and
// `Crypto.sha256Hex : Bytes -> String` compute the FIPS 180-4 SHA-256
// digest of any Bytes value (flat ByteBuffer, large byte buffer, slice, or the
// Empty constant).
//
// On POSIX builds OpenSSL EVP (`EVP_Digest` with `EVP_sha256()`) is used
// (libcrypto is already linked into native AOT executables and tests for
// TLS/WebSockets), enabling ARMv8-CE and x86 SHA-NI / AVX2 acceleration (note
// `EVP_Digest` allocates an internal `EVP_MD_CTX` on the C heap, so `Facts.elm`
// records `cppAlloc = True`). On Windows and as a fallback, the self-contained
// FIPS 180-4 implementation runs directly with stack buffers only.
//
// GC safety: the input Bytes view is hashed completely into a 32-byte stack
// buffer BEFORE allocating the output ByteBuffer or String, so no raw pointer
// into the Elm heap crosses an allocation point. Hex formatting writes into a
// stack u8[64] or u16[64] buffer with zero C++ heap allocations.
//
//===----------------------------------------------------------------------===//

#include "allocator/Allocator.hpp"
#include "allocator/Heap.hpp"
#include "allocator/HeapHelpers.hpp"
#include "allocator/StringOps.hpp"

#include <cstddef>
#include <cstdint>
#include <cstring>

#ifndef _WIN32
#include <openssl/evp.h>
#endif

using namespace Elm;

namespace {

inline uint32_t rotr32(uint32_t x, unsigned n) {
    return (x >> n) | (x << (32u - n));
}

void compressBlock(const uint8_t block[64], uint32_t state[8]) {
    static constexpr uint32_t kRound[64] = {
        0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u,
        0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
        0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
        0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
        0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu,
        0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
        0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,
        0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
        0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
        0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
        0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u,
        0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
        0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u,
        0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
        0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
        0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u,
    };

    uint32_t w[64];
    for (int i = 0; i < 16; ++i) {
        w[i] = (static_cast<uint32_t>(block[i * 4]) << 24)
             | (static_cast<uint32_t>(block[i * 4 + 1]) << 16)
             | (static_cast<uint32_t>(block[i * 4 + 2]) << 8)
             | static_cast<uint32_t>(block[i * 4 + 3]);
    }
    for (int i = 16; i < 64; ++i) {
        uint32_t s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }

    uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
    uint32_t e = state[4], f = state[5], g = state[6], h = state[7];
    for (int i = 0; i < 64; ++i) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t temp1 = h + S1 + ch + kRound[i] + w[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t temp2 = S0 + maj;
        h = g; g = f; f = e; e = d + temp1;
        d = c; c = b; b = a; a = temp1 + temp2;
    }
    state[0] += a; state[1] += b; state[2] += c; state[3] += d;
    state[4] += e; state[5] += f; state[6] += g; state[7] += h;
}

void computeSha256Portable(const uint8_t* data, size_t len, uint8_t out[32]) {
    uint32_t state[8] = {
        0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
        0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u,
    };
    size_t offset = 0;
    while (len - offset >= 64) {
        compressBlock(data + offset, state);
        offset += 64;
    }
    uint8_t tail[128] = {0};
    size_t rem = len - offset;
    if (rem > 0) std::memcpy(tail, data + offset, rem);
    tail[rem] = 0x80u;
    size_t totalTail = (rem < 56) ? 64 : 128;
    uint64_t bitLen = static_cast<uint64_t>(len) * 8u;
    for (int i = 0; i < 8; ++i) {
        tail[totalTail - 1 - i] = static_cast<uint8_t>((bitLen >> (i * 8)) & 0xFFu);
    }
    compressBlock(tail, state);
    if (totalTail == 128) compressBlock(tail + 64, state);
    for (int i = 0; i < 8; ++i) {
        out[i * 4]     = static_cast<uint8_t>((state[i] >> 24) & 0xFFu);
        out[i * 4 + 1] = static_cast<uint8_t>((state[i] >> 16) & 0xFFu);
        out[i * 4 + 2] = static_cast<uint8_t>((state[i] >> 8) & 0xFFu);
        out[i * 4 + 3] = static_cast<uint8_t>(state[i] & 0xFFu);
    }
}

void computeSha256(const uint8_t* data, size_t len, uint8_t out[32]) {
#ifndef _WIN32
    static constexpr uint8_t kEmpty = 0;
    if (::EVP_Digest(len > 0 ? data : &kEmpty, len, out, nullptr, ::EVP_sha256(), nullptr) == 1) {
        return;
    }
#endif
    computeSha256Portable(data, len, out);
}

} // namespace

extern "C" Elm::HPtr Eco_Kernel_Crypto_sha256(Elm::HPtr bytes) {
    void* ptr = alloc::resolveBytesOrNull(bytes.toHPointer());
    auto v = alloc::byteBufferView(ptr);
    uint8_t digest[32];
    computeSha256(v.data, v.length, digest);
    return Elm::HPtr::fromBits(hpBits(alloc::allocByteBuffer(digest, 32)));
}

extern "C" Elm::HPtr Eco_Kernel_Crypto_sha256Hex(Elm::HPtr bytes) {
    void* ptr = alloc::resolveBytesOrNull(bytes.toHPointer());
    auto v = alloc::byteBufferView(ptr);
    uint8_t digest[32];
    computeSha256(v.data, v.length, digest);
    static constexpr char kHex[16] = {
        '0', '1', '2', '3', '4', '5', '6', '7',
        '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
    };
    if (Allocator::instance().getConfig().utf8_strings_enabled) {
        u8 hex[64];
        for (size_t i = 0; i < 32; ++i) {
            hex[i * 2] = static_cast<u8>(kHex[digest[i] >> 4]);
            hex[i * 2 + 1] = static_cast<u8>(kHex[digest[i] & 0x0Fu]);
        }
        return Elm::HPtr::fromBits(hpBits(StringOps::makeUtf8LeafFromBytes(hex, 64)));
    }
    u16 hex[64];
    for (size_t i = 0; i < 32; ++i) {
        hex[i * 2] = static_cast<u16>(kHex[digest[i] >> 4]);
        hex[i * 2 + 1] = static_cast<u16>(kHex[digest[i] & 0x0Fu]);
    }
    return Elm::HPtr::fromBits(hpBits(alloc::allocString(hex, 64)));
}
