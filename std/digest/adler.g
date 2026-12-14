import std.prelude;
import std.digest.types;
import std.binary;
import std.string;

/// Compute Adler-32 checksum of `data`.
uint std::digest::adler32(uchar[] data) {
    uint mod_adler = 65521 as uint;
    uint s1 = 1 as uint;
    uint s2 = 0 as uint;
    for (int i = 0; i < data.length; i += 1) {
        s1 = (s1 + (data[i] as uint)) % mod_adler;
        s2 = (s2 + s1) % mod_adler;
    }
    return (s2 << 16) | s1;
}

/// Compute Adler-32 checksum of string `s`.
uint std::digest::adler32_str(std::string s) =>
    std::digest::adler32(std::binary::to_bytes(s));
