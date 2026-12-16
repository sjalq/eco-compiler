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
