import std.prelude;
import std.low;
import std.container.list;
import std.unicode.utf8;
import std.unicode;

/// Pure Glang byte-slice manipulation and buffered I/O utilities modeled on Go's `bytes`.
struct std::binary {}

/// Convert a byte slice view `data` to a `std::string`.
///
/// This is the minimal compiler-boundary helper for converting `uchar[]` to `std::string`.
std::string std::binary::from_bytes(uchar[] data) =>
    std::low::asm<std::string>("string(data)");

/// Copy the raw bytes of `s` into a mutable byte slice.
uchar[] std::binary::to_bytes(std::string s) {
    std::List<uchar> out = std::List<uchar>::new();
    for (int i = 0; i < s.length; i += 1) {
        push(&out, s[i]);
    }
    return as_slice(&out);
}

/// Return a shallow copy of byte slice view `b`.
uchar[] std::binary::clone(uchar[] b) =>
    std::List<uchar>::from_slice(b).items;

/// Report whether `a` and `b` have the same length and contain the same bytes.
bool std::binary::equal(uchar[] a, uchar[] b) {
    if (a.length != b.length) {
        return false;
    }
    for (int i = 0; i < a.length; i += 1) {
        if (a[i] != b[i]) {
            return false;
        }
    }
    return true;
}

/// Lexicographically compare byte slices `a` and `b`, returning `-1`, `0`, or `1`.
int std::binary::compare(uchar[] a, uchar[] b) {
    int n = a.length;
    if (b.length < n) {
        n = b.length;
    }
    for (int i = 0; i < n; i += 1) {
        int ab = a[i] as int;
        int bb = b[i] as int;
        if (ab < bb) {
            return -1;
        }
        if (ab > bb) {
            return 1;
        }
    }
    if (a.length < b.length) {
        return -1;
    }
    if (a.length > b.length) {
        return 1;
    }
    return 0;
}

/// Report whether UTF-8 byte slices `s` and `t` are equal under Unicode simple case folding.
bool std::binary::equal_fold(uchar[] s, uchar[] t) {
    int i = 0;
    int j = 0;
    while (i < s.length && j < t.length) {
        char sr = 0 as char;
        int sw = 0;
        int sb0 = s[i] as int;
        if (sb0 < 128) {
            sr = sb0 as char;
            sw = 1;
        } else {
            auto ds = std::unicode::utf8::decode_rune(s[i..s.length]);
            sr = ds.0;
            sw = ds.1;
        }
        char tr = 0 as char;
        int tw = 0;
        int tb0 = t[j] as int;
        if (tb0 < 128) {
            tr = tb0 as char;
            tw = 1;
        } else {
            auto dt = std::unicode::utf8::decode_rune(t[j..t.length]);
            tr = dt.0;
            tw = dt.1;
        }
        i += sw;
        j += tw;
        if (sr == tr) {
            continue;
        }
        if (tr < sr) {
            char tmp = tr;
            tr = sr;
            sr = tmp;
        }
        int sc = sr as int;
        int tc = tr as int;
        if (tc < 128) {
            if (sc >= 65 && sc <= 90 && tc == sc + 32) {
                continue;
            }
            return false;
        }
        char r = std::unicode::simple_fold(sr);
        while (r != sr && (r as int) < tc) {
            r = std::unicode::simple_fold(r);
        }
        if (r == tr) {
            continue;
        }
        return false;
    }
    return i == s.length && j == t.length;
}

/// Report whether `s` starts with `prefix`.
bool std::binary::has_prefix(uchar[] s, uchar[] prefix) {
    if (prefix.length > s.length) {
        return false;
    }
    return std::binary::equal(s[0..prefix.length], prefix);
}

/// Report whether `s` ends with `suffix`.
bool std::binary::has_suffix(uchar[] s, uchar[] suffix) {
    if (suffix.length > s.length) {
        return false;
    }
    return std::binary::equal(s[s.length - suffix.length..s.length], suffix);
}
