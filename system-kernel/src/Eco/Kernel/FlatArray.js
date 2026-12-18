/*

*/

// FlatArray.fromBytesFloat64 and FlatArray.toBytesFloat64 for the JavaScript backend: bulk
// conversion between raw IEEE-754 Float64 values in Bytes (a DataView) and a FlatArray Float
// (a plain JS array). The native kernel is src/eco-system/FlatArray/FlatArrayExports.cpp.

var _FlatArray_decodeFloat64Array = F4(function(isLE, offset, count, bytes) {
    if (offset < 0 || count <= 0 || offset > bytes.byteLength || count > Math.floor((bytes.byteLength - offset) / 8)) {
        return [];
    }
    var out = new Array(count);
    var le = !!isLE;
    for (var i = 0; i < count; i++) {
        out[i] = bytes.getFloat64(offset + i * 8, le);
    }
    return out;
});

var _FlatArray_encodeFloat64Array = F2(function(isLE, arr) {
    var n = arr.length;
    var buf = new ArrayBuffer(n * 8);
    var view = new DataView(buf);
    var le = !!isLE;
    for (var i = 0; i < n; i++) {
        view.setFloat64(i * 8, arr[i], le);
    }
    return view;
});

var _FlatArray_dotFloat64Slice = F4(function(a, offset, b, count) {
    if (offset < 0 || count < 0 || offset > a.length - count || count > b.length) return NaN;
    var i = 0, x = 0, y = 0, z = 0, w = 0;
    for (; i + 4 <= count; i += 4) {
        x += a[offset + i] * b[i];
        y += a[offset + i + 1] * b[i + 1];
        z += a[offset + i + 2] * b[i + 2];
        w += a[offset + i + 3] * b[i + 3];
    }
    var dot = (x + y) + (z + w);
    for (; i < count; ++i) dot += a[offset + i] * b[i];
    return dot;
});

var _FlatArray_packSq8 = F2(function(width, a) {
    var wide = a.length === width, limit = wide ? 32767 : 127;
    var stride = width * (wide ? 2 : 1) + 28;
    if (width <= 0 || width > 65536 || a.length % width || a.length / width * stride > 4294967295) {
        return new DataView(new ArrayBuffer(0));
    }
    var out = new DataView(new ArrayBuffer(a.length / width * stride));
    for (var r = 0, pos = 0; r < a.length; r += width, pos += stride) {
        var maximum = 0, second = 0, peak = 0, norm = 0, error = 0, codeNormSq = 0;
        for (var i = 0; i < width; ++i) {
            var v = a[r + i];
            if (Math.abs(v) > maximum) {
                second = maximum;
                maximum = Math.abs(v);
                peak = i;
            } else {
                second = Math.max(second, Math.abs(v));
            }
            norm += v * v;
        }
        if (!(Math.abs(norm - 1) <= 1e-8)) return new DataView(new ArrayBuffer(0));
        var scale = Math.max(second / limit, 2.2250738585072014e-308), inv = 1 / scale;
        for (var j = 0; j < width; ++j) {
            if (j === peak) continue;
            var x = a[r + j];
            var code = Math.max(-limit, Math.min(limit, Math.floor(x * inv + 0.5)));
            if (wide) out.setInt16(pos + 28 + 2 * j, code, true);
            else out.setInt8(pos + 28 + j, code);
            codeNormSq += code * code;
            var diff = x - code * scale;
            error += diff * diff;
        }
        var value = a[r + peak];
        var length = Math.sqrt(value * value + scale * scale * codeNormSq);
        out.setFloat64(pos, scale / length, true);
        out.setFloat64(pos + 8, Math.sqrt(error) + Math.abs(1 - length) + 1e-6, true);
        out.setFloat64(pos + 16, value / length, true);
        out.setUint32(pos + 24, peak, true);
    }
    return out;
});

var _FlatArray_maxSq8Dot = F3(function(width, q, m) {
    var single = 2 * width + 28, wide = m.byteLength === single;
    var stride = wide ? single : width + 28;
    if (width <= 0 || width > 65536 || q.byteLength !== single || !m.byteLength || m.byteLength % stride) return Infinity;
    var qs = q.getFloat64(0, true), qe = q.getFloat64(8, true);
    var qi = q.getUint32(24, true), qp = q.getFloat64(16, true);
    var result = -Infinity;
    for (var pos = 0; pos < m.byteLength; pos += stride) {
        var vs = m.getFloat64(pos, true), ve = m.getFloat64(pos + 8, true);
        var vi = m.getUint32(pos + 24, true), vp = m.getFloat64(pos + 16, true);
        var vq = wide ? m.getInt16(pos + 28 + 2 * qi, true) : m.getInt8(pos + 28 + qi);
        var peaks = qi === vi ? qp * vp
            : qp * (vs * vq) + vp * (qs * q.getInt16(28 + 2 * vi, true));
        var dot = 0;
        for (var i = 0; i < width; ++i) {
            var code = wide ? m.getInt16(pos + 28 + 2 * i, true) : m.getInt8(pos + 28 + i);
            dot += q.getInt16(28 + 2 * i, true) * code;
        }
        var cosine = qs * vs * dot + peaks;
        var chord = Math.sqrt(Math.max(0, 2 - 2 * cosine - 1e-10));
        var gap = Math.max(0, chord - qe - ve);
        result = Math.max(result, 1 + 1e-5 - 0.5 * gap * gap);
    }
    return result;
});
