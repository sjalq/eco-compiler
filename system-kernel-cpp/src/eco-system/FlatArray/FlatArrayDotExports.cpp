// FlatArray dot products on contiguous binary64 rows and on SQ8 unit vectors.
// These primitives have no index, persistence, filtering or ranking policy.
#include "allocator/Allocator.hpp"
#include "allocator/Heap.hpp"
#include "allocator/HeapHelpers.hpp"
#include "allocator/RuntimeExports.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <limits>
#if defined(__AVX2__)
#include <immintrin.h>
#elif defined(__SSE2__)
#include <emmintrin.h>
#elif defined(__ARM_NEON)
#include <arm_neon.h>
#endif

// Match the portable four-accumulator reduction, including on FMA machines.
#if defined(__clang__)
#pragma clang fp contract(off)
#elif defined(__GNUC__)
#pragma GCC optimize("fp-contract=off")
#endif

using namespace Elm;

namespace {
constexpr double infinity = std::numeric_limits<double>::infinity();
constexpr size_t maxWidth = 65536; // 128^2 * width fits signed 32-bit.
// Keep the largest coordinate lossless. A single shared high-magnitude
// coordinate otherwise sets a coarse scale for every one of the other
// dimensions. The SQ8 dot omits it, then restores both rows' contributions.
// Layout: scale, padded error, exact peak (binary64), peak index (u32).
constexpr size_t metadata = 28;
static_assert(sizeof(Unboxable) == sizeof(double));

double at(const ElmArray* a, size_t index) {
    if ((a->header.unboxed & 3) == 2) return a->elements[index].f;
    return static_cast<ElmFloat*>(Allocator::resolveFast(a->elements[index].p))->value;
}

void putDouble(u8* bytes, double value) {
    std::memcpy(bytes, &value, sizeof(value));
}

double getDouble(const u8* bytes) {
    double value;
    std::memcpy(&value, bytes, sizeof(value));
    return value;
}

int dot8(const int8_t* x, const int8_t* y, size_t n) {
    size_t i = 0;
    int sum = 0;
#if defined(__AVX2__)
    __m256i lanes = _mm256_setzero_si256();
    for (; i + 16 <= n; i += 16) {
        const __m256i a = _mm256_cvtepi8_epi16(_mm_loadu_si128(reinterpret_cast<const __m128i*>(x + i)));
        const __m256i b = _mm256_cvtepi8_epi16(_mm_loadu_si128(reinterpret_cast<const __m128i*>(y + i)));
        lanes = _mm256_add_epi32(lanes, _mm256_madd_epi16(a, b));
    }
    int parts[8];
    std::memcpy(parts, &lanes, sizeof(parts));
    for (int part : parts) sum += part;
#elif defined(__SSE2__)
    __m128i lanes = _mm_setzero_si128();
    for (; i + 16 <= n; i += 16) {
        const __m128i a = _mm_loadu_si128(reinterpret_cast<const __m128i*>(x + i));
        const __m128i b = _mm_loadu_si128(reinterpret_cast<const __m128i*>(y + i));
        const __m128i sa = _mm_cmpgt_epi8(_mm_setzero_si128(), a);
        const __m128i sb = _mm_cmpgt_epi8(_mm_setzero_si128(), b);
        lanes = _mm_add_epi32(lanes, _mm_madd_epi16(_mm_unpacklo_epi8(a, sa), _mm_unpacklo_epi8(b, sb)));
        lanes = _mm_add_epi32(lanes, _mm_madd_epi16(_mm_unpackhi_epi8(a, sa), _mm_unpackhi_epi8(b, sb)));
    }
    int parts[4];
    std::memcpy(parts, &lanes, sizeof(parts));
    for (int part : parts) sum += part;
#elif defined(__ARM_NEON)
    int32x4_t lanes = vdupq_n_s32(0);
    for (; i + 8 <= n; i += 8)
        lanes = vpadalq_s16(lanes, vmull_s8(vld1_s8(x + i), vld1_s8(y + i)));
    const int32x2_t halves = vadd_s32(vget_low_s32(lanes), vget_high_s32(lanes));
    sum = vget_lane_s32(halves, 0) + vget_lane_s32(halves, 1);
#endif
    for (; i < n; ++i) sum += x[i] * y[i];
    return sum;
}
} // namespace

extern "C" double Eco_Kernel_FlatArray_dotFloat64Slice(
    HPtr data, int64_t offset, HPtr query, int64_t count) {
    const auto* a = static_cast<ElmArray*>(Allocator::resolveFast(data.toHPointer()));
    const auto* b = static_cast<ElmArray*>(Allocator::resolveFast(query.toHPointer()));
    if (count < 0 || offset < 0 || offset > a->length || count > a->length - offset || count > b->length)
        return std::numeric_limits<double>::quiet_NaN();

    const size_t n = static_cast<size_t>(count);
    size_t i = 0;
    double lanes[4] = {};
    if ((a->header.unboxed & 3) == 2 && (b->header.unboxed & 3) == 2) {
        for (; i + 4 <= n; i += 4)
            for (size_t j = 0; j < 4; ++j)
                lanes[j] += a->elements[offset + i + j].f * b->elements[i + j].f;
    } else {
        for (; i + 4 <= n; i += 4)
            for (size_t j = 0; j < 4; ++j)
                lanes[j] += at(a, offset + i + j) * at(b, i + j);
    }
    double result = (lanes[0] + lanes[1]) + (lanes[2] + lanes[3]);
    for (; i < n; ++i) result += at(a, offset + i) * at(b, i);
    return result;
}

extern "C" HPtr Eco_Kernel_FlatArray_packSq8(int64_t width, HPtr source) {
    auto empty = [] { return HPtr::fromBits(hpBits(alloc::emptyBytes())); };
    if (width <= 0 || width > static_cast<int64_t>(maxWidth)) return empty();
    const size_t n = static_cast<size_t>(width);
    HPointer hp = source.toHPointer();
    StackRootGuard root(&hp);
    const auto len = static_cast<ElmArray*>(Allocator::resolveFast(hp))->length;
    const size_t rows = len / n;
    if (!rows || len % n || rows > UINT32_MAX / (metadata + n)) return empty();

    auto out = alloc::allocByteBufferBlank(rows * (metadata + n));
    const auto* a = static_cast<ElmArray*>(Allocator::resolveFast(hp));
    for (size_t r = 0; r < rows; ++r) {
        u8* row = out.bytes + r * (metadata + n);
        double maximum = 0.0;
        double second = 0.0;
        uint32_t peak = 0;
        double normSq = 0.0;
        for (size_t i = 0; i < n; ++i) {
            const double v = at(a, r * n + i);
            const double magnitude = std::abs(v);
            if (magnitude > maximum) {
                second = maximum;
                maximum = magnitude;
                peak = static_cast<uint32_t>(i);
            } else {
                second = std::max(second, magnitude);
            }
            normSq += v * v;
        }
        if (!(std::abs(normSq - 1.0) <= 1e-8)) return empty();
        // The floor prevents overflow of the reciprocal for subnormal
        // tails. Any loss from this is included in the measured residual.
        const double scale = std::max(second / 127.0, std::numeric_limits<double>::min());
        const double inv = 1.0 / scale;
        double residualSq = 0.0;
        for (size_t i = 0; i < n; ++i) {
            const double v = at(a, r * n + i);
            if (i == peak) {
                row[metadata + i] = 0;
                continue;
            }
            const int code = std::clamp(static_cast<int>(std::floor(v * inv + 0.5)), -127, 127);
            row[metadata + i] = static_cast<u8>(code);
            const double error = v - scale * code;
            residualSq += error * error;
        }
        putDouble(row, scale);
        putDouble(row + 8, std::sqrt(residualSq) + 1e-6);
        putDouble(row + 16, at(a, r * n + peak));
        std::memcpy(row + 24, &peak, sizeof(peak));
    }
    return HPtr::fromBits(hpBits(out.hp));
}

extern "C" double Eco_Kernel_FlatArray_maxSq8Dot(int64_t width, HPtr qVal, HPtr matrixVal) {
    if (width <= 0 || width > static_cast<int64_t>(maxWidth)) return infinity;
    const auto q = alloc::byteBufferView(alloc::resolveBytesOrNull(qVal.toHPointer()));
    const auto m = alloc::byteBufferView(alloc::resolveBytesOrNull(matrixVal.toHPointer()));
    const size_t stride = metadata + width;
    if (q.length != stride || !m.length || m.length % stride) return infinity;

    const double qs = getDouble(q.data);
    const double qe = getDouble(q.data + 8);
    const double qPeak = getDouble(q.data + 16);
    const auto* qc = reinterpret_cast<const int8_t*>(q.data + metadata);
    uint32_t qi;
    std::memcpy(&qi, q.data + 24, sizeof(qi));
    if (qi >= static_cast<uint32_t>(width)) return infinity;
    double result = -infinity;
    for (size_t pos = 0; pos < m.length; pos += stride) {
        const u8* row = m.data + pos;
        const double vs = getDouble(row);
        const double ve = getDouble(row + 8);
        const double vPeak = getDouble(row + 16);
        const auto* vc = reinterpret_cast<const int8_t*>(row + metadata);
        uint32_t vi;
        std::memcpy(&vi, row + 24, sizeof(vi));
        if (vi >= static_cast<uint32_t>(width)) return infinity;
        const int dot = dot8(qc, vc, width);
        const double peaks = qi == vi ? qPeak * vPeak
            : qPeak * (vs * vc[qi]) + vPeak * (qs * qc[vi]);
        // q.v = q'.v' + q.(v-v') + (q-q').v'. Norm validation bounds
        // ||q|| and ||v|| by 1+1e-8. The 1e-6 residual padding dominates
        // 65536 binary64 additions. The extra 1e-5 covers both norm errors
        // and the final binary64 products. Codes are never final scores.
        const double bound = qs * vs * dot + peaks + ve + qe * (1.0 + ve) + 1e-5;
        if (!std::isfinite(bound)) return infinity;
        result = std::max(result, bound);
    }
    return result;
}
