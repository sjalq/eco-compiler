/*

*/

// Crypto.Hash for the JavaScript backend: FIPS 180-4 SHA-256 over a Bytes DataView
// using Node's crypto module. The native kernel is src/eco-system/Crypto/CryptoExports.cpp.

function _Crypto_sha256(bytes) {
    var view = new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    var digest = require('crypto').createHash('sha256').update(view).digest();
    return new DataView(digest.buffer, digest.byteOffset, digest.byteLength);
}

function _Crypto_sha256Hex(bytes) {
    var view = new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    return require('crypto').createHash('sha256').update(view).digest('hex');
}
