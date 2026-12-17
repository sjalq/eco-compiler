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
constexpr size_t maxWidth = 65536;
// Quantize all but the largest coordinate. A single shared high-magnitude
// coordinate otherwise sets a coarse scale for every one of the other
// dimensions. The SQ8 dot omits it, then restores both rows' contributions.
// Layout: normalized scale, padded error, normalized peak (binary64), peak index (u32).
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

// A single packed row, normally the query, uses signed 16-bit codes. Every
// multi-row slab stays at 8 bits. Since a 16-bit row is shorter than two
// 8-bit rows, the buffer length identifies the layout without a header.
int codeAt(const u8* data, size_t index, bool wide) {
    if (wide) {
        int16_t value;
        std::memcpy(&value, data + 2 * index, sizeof(value));
        return value;
    }
    return reinterpret_cast<const int8_t*>(data)[index];
}

int64_t dotCodes(const u8* x, const u8* y, size_t n, bool wide) {
    int64_t sum = 0;
    if (wide) {
        for (size_t i = 0; i < n; ++i)
            sum += codeAt(x, i, true) * codeAt(y, i, true);
        return sum;
    }

    size_t i = 0;
    // At most 512 products per 32-bit lane, each <= 32767 * 127.
    // Reduce chunks into a 64-bit total before any lane can overflow.
    while (i + 16 <= n) {
        const size_t end = i + std::min<size_t>(2048, (n - i) & ~size_t(15));
#if defined(__AVX2__)
        __m256i lanes = _mm256_setzero_si256();
        for (; i < end; i += 16) {
            const auto a = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(x + 2 * i));
            const auto b = _mm256_cvtepi8_epi16(_mm_loadu_si128(reinterpret_cast<const __m128i*>(y + i)));
            lanes = _mm256_add_epi32(lanes, _mm256_madd_epi16(a, b));
        }
        int32_t parts[8];
#elif defined(__SSE2__)
        __m128i lanes = _mm_setzero_si128();
        for (; i < end; i += 8) {
            const auto a = _mm_loadu_si128(reinterpret_cast<const __m128i*>(x + 2 * i));
            const auto b = _mm_loadl_epi64(reinterpret_cast<const __m128i*>(y + i));
            const auto sign = _mm_cmpgt_epi8(_mm_setzero_si128(), b);
            lanes = _mm_add_epi32(lanes, _mm_madd_epi16(a, _mm_unpacklo_epi8(b, sign)));
        }
        int32_t parts[4];
#elif defined(__ARM_NEON)
        // Keep eight independent multiply-add chains in flight. Every chunk
        // holds a multiple of 16 codes, so at most one half-block remains.
        int32x4_t lo[4] = {}, hi[4] = {};
        auto add16 = [&](size_t k) {
            const auto bytes = vld1q_s8(reinterpret_cast<const int8_t*>(y + i));
            for (size_t j = 0; j < 2; ++j) {
                const auto a = vreinterpretq_s16_u8(vld1q_u8(x + 2 * i));
                const auto b = vmovl_s8(j ? vget_high_s8(bytes) : vget_low_s8(bytes));
                lo[k + j] = vmlal_s16(lo[k + j], vget_low_s16(a), vget_low_s16(b));
                hi[k + j] = vmlal_s16(hi[k + j], vget_high_s16(a), vget_high_s16(b));
                i += 8;
            }
        };
        while (i + 32 <= end) {
            add16(0);
            add16(2);
        }
        if (i < end) add16(0);
        // Widen before combining the halves, including for raw -32768 and -128.
        const auto low = vaddq_s32(vaddq_s32(lo[0], lo[1]), vaddq_s32(lo[2], lo[3]));
        const auto high = vaddq_s32(vaddq_s32(hi[0], hi[1]), vaddq_s32(hi[2], hi[3]));
        const auto lanes = vpadalq_s32(vpaddlq_s32(low), high);
        int64_t parts[2];
#else
        for (; i < end; ++i) sum += codeAt(x, i, true) * codeAt(y, i, false);
#endif
#if defined(__AVX2__) || defined(__SSE2__) || defined(__ARM_NEON)
        std::memcpy(parts, &lanes, sizeof(parts));
        for (auto part : parts) sum += part;
#endif
    }
    for (; i < n; ++i) sum += codeAt(x, i, true) * codeAt(y, i, false);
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
    const bool wide = rows == 1;
    const int limit = wide ? 32767 : 127;
    const size_t stride = metadata + n * (wide ? 2 : 1);
    if (!rows || len % n || rows > UINT32_MAX / stride) return empty();

    auto out = alloc::allocByteBufferBlank(rows * stride);
    const auto* a = static_cast<ElmArray*>(Allocator::resolveFast(hp));
    for (size_t r = 0; r < rows; ++r) {
        u8* row = out.bytes + r * stride;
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
        const double scale = std::max(second / limit, std::numeric_limits<double>::min());
        const double inv = 1.0 / scale;
        double residualSq = 0.0;
        int64_t codeNormSq = 0;
        for (size_t i = 0; i < n; ++i) {
            const double v = at(a, r * n + i);
            const int code = i == peak ? 0
                : std::clamp(static_cast<int>(std::floor(v * inv + 0.5)), -limit, limit);
            if (wide) {
                const auto word = static_cast<int16_t>(code);
                std::memcpy(row + metadata + 2 * i, &word, sizeof(word));
            } else {
                row[metadata + i] = static_cast<u8>(code);
            }
            codeNormSq += code * code;
            if (i != peak) {
                const double error = v - scale * code;
                residualSq += error * error;
            }
        }
        // Normalize the reconstruction, keeping the peak outside the integer
        // dot. Its displacement is bounded by the residual plus |1 - norm|.
        const double value = at(a, r * n + peak);
        const double norm = std::sqrt(value * value + scale * scale * codeNormSq);
        putDouble(row, scale / norm);
        putDouble(row + 8, std::sqrt(residualSq) + std::abs(1.0 - norm) + 1e-6);
        putDouble(row + 16, value / norm);
        std::memcpy(row + 24, &peak, sizeof(peak));
    }
    return HPtr::fromBits(hpBits(out.hp));
}

extern "C" double Eco_Kernel_FlatArray_maxSq8Dot(int64_t width, HPtr qVal, HPtr matrixVal) {
    if (width <= 0 || width > static_cast<int64_t>(maxWidth)) return infinity;
    const auto q = alloc::byteBufferView(alloc::resolveBytesOrNull(qVal.toHPointer()));
    const auto m = alloc::byteBufferView(alloc::resolveBytesOrNull(matrixVal.toHPointer()));
    const size_t single = metadata + 2 * width;
    const bool wide = m.length == single;
    const size_t stride = wide ? single : metadata + width;
    if (q.length != single || !m.length || m.length % stride) return infinity;

    const double qs = getDouble(q.data);
    const double qe = getDouble(q.data + 8);
    const double qPeak = getDouble(q.data + 16);
    const auto* qc = q.data + metadata;
    uint32_t qi;
    std::memcpy(&qi, q.data + 24, sizeof(qi));
    if (qi >= static_cast<uint32_t>(width)) return infinity;
    double result = -infinity;
    for (size_t pos = 0; pos < m.length; pos += stride) {
        const u8* row = m.data + pos;
        const double vs = getDouble(row);
        const double ve = getDouble(row + 8);
        const double vPeak = getDouble(row + 16);
        const auto* vc = row + metadata;
        uint32_t vi;
        std::memcpy(&vi, row + 24, sizeof(vi));
        if (vi >= static_cast<uint32_t>(width)) return infinity;
        const int64_t dot = dotCodes(qc, vc, width, wide);
        const double peaks = qi == vi ? qPeak * vPeak
            : qPeak * (vs * codeAt(vc, qi, wide)) + vPeak * (qs * codeAt(qc, vi, true));
        const double cosine = qs * vs * dot + peaks;
        if (!std::isfinite(cosine)) return infinity;
        // Reverse triangle inequality: the true distance is at least the
        // reconstructed unit chord minus both error radii. Integer reductions
        // are exact. Subtract a squared-distance margin before sqrt, then add
        // 1e-5 to cover the 1e-8 input norm tolerances and binary64 roundoff.
        const double chord = std::sqrt(std::max(0.0, 2.0 - 2.0 * cosine - 1e-10));
        const double gap = std::max(0.0, chord - qe - ve);
        const double bound = 1.0 + 1e-5 - 0.5 * gap * gap;
        if (!std::isfinite(bound)) return infinity;
        result = std::max(result, bound);
    }
    return result;
}
