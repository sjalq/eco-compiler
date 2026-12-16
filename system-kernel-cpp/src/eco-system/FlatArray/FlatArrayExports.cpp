//===- FlatArrayExports.cpp - C-linkage exports for eco/system's FlatArray ===//
//
// `FlatArray.fromBytesFloat64` and `FlatArray.toBytesFloat64` convert between
// raw IEEE-754 Float64 sequences in `Bytes` and contiguous unboxed
// `JsArray Float` (`ElmArray` with `header.unboxed == 2`), avoiding per-element
// `List Float` / `Bytes.Encode.Encoder` heap allocation.
//
// ABI: `Bool` crosses as a boxed `Elm::HPtr` (the True or False constant word,
// REP_ABI_001), `Int` as `int64_t`, and `Bytes` / `JsArray Float` as `Elm::HPtr`.
//
// GC safety: any input `HPointer` that is read after an allocation is rooted
// across that allocation with `Elm::StackRootGuard` and re-resolved afterwards.
//
//===----------------------------------------------------------------------===//

#include "allocator/Allocator.hpp"
#include "allocator/Heap.hpp"
#include "allocator/HeapHelpers.hpp"
#include "allocator/RuntimeExports.h"

#include <bit>
#include <cassert>
#include <cstddef>
#include <cstdint>
#include <cstring>

static_assert(std::endian::native == std::endian::little,
              "Eco assumes a little-endian host (Float64 byte swaps)");
static_assert(sizeof(Elm::Unboxable) == 8 && offsetof(Elm::Unboxable, f) == 0,
              "FlatArray Float64 memcpy requires 8-byte Unboxable with f at offset 0");

using namespace Elm;

extern "C" Elm::HPtr Eco_Kernel_FlatArray_decodeFloat64Array(
    Elm::HPtr isLE, int64_t offset, int64_t count, Elm::HPtr bytesVal) {
    if (offset < 0 || count <= 0) {
        return Elm::HPtr::fromBits(hpBits(alloc::allocArray(0)));
    }
    const size_t off = static_cast<size_t>(offset);
    const size_t n = static_cast<size_t>(count);
    {
        auto v = alloc::byteBufferView(alloc::resolveBytesOrNull(bytesVal.toHPointer()));
        if (off > v.length || n > (v.length - off) / 8 || n > UINT32_MAX) {
            return Elm::HPtr::fromBits(hpBits(alloc::allocArray(0)));
        }
    }

    HPointer bytesHP = bytesVal.toHPointer();
    Elm::StackRootGuard guard(&bytesHP);

    HPointer arrHP = alloc::allocArray(n);
    auto v = alloc::byteBufferView(alloc::resolveBytesOrNull(bytesHP));
    ElmArray* arr = static_cast<ElmArray*>(Allocator::resolveFast(arrHP));
    arr->header.unboxed = 2;  // Float
    arr->length = static_cast<u32>(n);

    const u8* src = v.data + off;
    const bool le = Elm::boolValueBits(isLE.toBits()) != 0;
    if (le) {
        std::memcpy(arr->elements, src, n * 8);
    } else {
        for (size_t i = 0; i < n; ++i) {
            uint64_t bits;
            std::memcpy(&bits, src + i * 8, 8);
            bits = __builtin_bswap64(bits);
            std::memcpy(&arr->elements[i].f, &bits, 8);
        }
    }
    return Elm::HPtr::fromBits(hpBits(arrHP));
}

extern "C" Elm::HPtr Eco_Kernel_FlatArray_encodeFloat64Array(
    Elm::HPtr isLE, Elm::HPtr arrVal) {
    HPointer arrHP = arrVal.toHPointer();
    Elm::StackRootGuard guard(&arrHP);

    ElmArray* arr = static_cast<ElmArray*>(Allocator::resolveFast(arrHP));
    const size_t n = arr->length;
    if (n == 0) {
        return Elm::HPtr::fromBits(hpBits(alloc::emptyBytes()));
    }

    // `arr->length` is a `u32`, so `n * 8` cannot wrap 64-bit `size_t`, and
    // `allocByteBufferBlank` rejects widths above `UINT32_MAX` in every build.
    auto dst = alloc::allocByteBufferBlank(n * 8);
    arr = static_cast<ElmArray*>(Allocator::resolveFast(arrHP));
    const u8 kind = arr->header.unboxed & 0x3u;
    const bool le = Elm::boolValueBits(isLE.toBits()) != 0;

    if (kind == 2) {
        if (le) {
            std::memcpy(dst.bytes, arr->elements, n * 8);
        } else {
            for (size_t i = 0; i < n; ++i) {
                uint64_t bits;
                std::memcpy(&bits, &arr->elements[i].f, 8);
                bits = __builtin_bswap64(bits);
                std::memcpy(dst.bytes + i * 8, &bits, 8);
            }
        }
    } else {
        assert(kind == 0 && "Eco_Kernel_FlatArray_encodeFloat64Array: expected Float or boxed ElmArray");
        // Defensive fallback if a generic caller ever passed a boxed Float array.
        for (size_t i = 0; i < n; ++i) {
            auto* fobj = static_cast<ElmFloat*>(Allocator::resolveFast(arr->elements[i].p));
            uint64_t bits;
            std::memcpy(&bits, &fobj->value, 8);
            if (!le) bits = __builtin_bswap64(bits);
            std::memcpy(dst.bytes + i * 8, &bits, 8);
        }
    }
    return Elm::HPtr::fromBits(hpBits(dst.hp));
}
