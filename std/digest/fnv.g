import std.prelude;
import std.digest.types;
import std.binary;
import std.string;

/// Compute 32-bit FNV-1a hash of byte slice `data`.
uint std::digest::fnv1a_32(uchar[] data) {
    uint h = 2166136261 as uint;
    uint prime = 16777619 as uint;
    for (int i = 0; i < data.length; i += 1) {
        h = (h ^ (data[i] as uint)) * prime;
    }
    return h;
}

/// Compute 32-bit FNV-1a hash of string `s`.
uint std::digest::fnv1a_32_str(std::string s) {
    uint h = 2166136261 as uint;
    uint prime = 16777619 as uint;
    for (int i = 0; i < s.length; i += 1) {
        h = (h ^ (s[i] as uint)) * prime;
    }
    return h;
}

/// Compute 64-bit FNV-1a hash of byte slice `data`.
ulong std::digest::fnv1a_64(uchar[] data) {
    ulong h = 14695981039346656037 as ulong;
    ulong prime = 1099511628211 as ulong;
    for (int i = 0; i < data.length; i += 1) {
        h = (h ^ (data[i] as ulong)) * prime;
    }
    return h;
}

/// Compute 64-bit FNV-1a hash of string `s`.
ulong std::digest::fnv1a_64_str(std::string s) {
    ulong h = 14695981039346656037 as ulong;
    ulong prime = 1099511628211 as ulong;
    for (int i = 0; i < s.length; i += 1) {
        h = (h ^ (s[i] as ulong)) * prime;
    }
    return h;
}
