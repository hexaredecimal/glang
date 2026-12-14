import std.prelude;
import std.option;
import std.result;

/// UTF-8 encoding and decoding primitives modeled on Go's `unicode/utf8`.
struct std::unicode::utf8 {}

/// Unicode replacement character (`U+FFFD`), returned for invalid UTF-8 sequences.
char std::unicode::utf8::rune_error() => 65533 as char;

/// Characters below `rune_self` (`0x80`) represent themselves as a single UTF-8 byte.
int std::unicode::utf8::rune_self() => 128;

/// Maximum valid Unicode code point (`U+10FFFF`).
char std::unicode::utf8::max_rune() => 1114111 as char;

/// Maximum number of bytes in a UTF-8 encoded Unicode character.
int std::unicode::utf8::utf_max() => 4;

bool is_cont(int b) => b >= 128 && b <= 191;

/// Report whether `b` can be the first byte of a UTF-8 encoded rune.
bool std::unicode::utf8::rune_start(uchar b) => ((b as int) & 192) != 128;

/// Report whether `r` can be legally encoded as UTF-8.
///
/// Code points out of range (`< 0` or `> U+10FFFF`) and UTF-16 surrogates
/// (`U+D800..U+DFFF`) are invalid.
bool std::unicode::utf8::valid_rune(char r) {
    int code = r as int;
    if (code >= 0 && code < 55296) {
        return true;
    }
    if (code > 57343 && code <= 1114111) {
        return true;
    }
    return false;
}

/// Return the number of bytes required to encode `r` in UTF-8.
///
/// Returns `-1` if `r` is not a valid Unicode code point.
int std::unicode::utf8::rune_len(char r) {
    int code = r as int;
    if (code < 0) {
        return -1;
    }
    if (code <= 127) {
        return 1;
    }
    if (code <= 2047) {
        return 2;
    }
    if (code >= 55296 && code <= 57343) {
        return -1;
    }
    if (code <= 65535) {
        return 3;
    }
    if (code <= 1114111) {
        return 4;
    }
    return -1;
}

/// Decode the first UTF-8 rune in `s` starting at byte `offset`.
///
/// Returns `(rune_error, 0)` if `offset < 0` or `offset >= s.length`, and
/// `(rune_error, 1)` on an invalid UTF-8 byte sequence.
(char, int) std::unicode::utf8::decode_rune_at(std::string s, int offset) {
    int n = s.length;
    if (offset < 0 || offset >= n) {
        return (std::unicode::utf8::rune_error(), 0);
    }
    int b0 = s[offset] as int;
    if (b0 < 128) {
        return (b0 as char, 1);
    }
    int avail = n - offset;

    // 2-byte sequences: 0xC2..0xDF (194..223)
    if (b0 >= 194 && b0 <= 223) {
        if (avail < 2) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b1 = s[offset + 1] as int;
        if (!is_cont(b1)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int cp = ((b0 & 31) << 6) | (b1 & 63);
        return (cp as char, 2);
    }

    // 3-byte sequences: 0xE0..0xEF (224..239)
    if (b0 >= 224 && b0 <= 239) {
        if (avail < 2) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b1 = s[offset + 1] as int;
        if (b0 == 224) {
            if (b1 < 160 || b1 > 191) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else if (b0 == 237) {
            if (b1 < 128 || b1 > 159) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else {
            if (!is_cont(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (avail < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = s[offset + 2] as int;
        if (!is_cont(b2)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int cp = ((b0 & 15) << 12) | ((b1 & 63) << 6) | (b2 & 63);
        return (cp as char, 3);
    }

    // 4-byte sequences: 0xF0..0xF4 (240..244)
    if (b0 >= 240 && b0 <= 244) {
        if (avail < 2) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b1 = s[offset + 1] as int;
        if (b0 == 240) {
            if (b1 < 144 || b1 > 191) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else if (b0 == 244) {
            if (b1 < 128 || b1 > 143) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else {
            if (!is_cont(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (avail < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = s[offset + 2] as int;
        if (!is_cont(b2)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        if (avail < 4) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b3 = s[offset + 3] as int;
        if (!is_cont(b3)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int cp = ((b0 & 7) << 18) | ((b1 & 63) << 12) | ((b2 & 63) << 6) | (b3 & 63);
        return (cp as char, 4);
    }

    return (std::unicode::utf8::rune_error(), 1);
}

/// Decode the first UTF-8 rune in `s`.
(char, int) std::unicode::utf8::decode_rune_in_string(std::string s) =>
    std::unicode::utf8::decode_rune_at(s, 0);

/// Decode the first UTF-8 rune in byte slice `p`.
(char, int) std::unicode::utf8::decode_rune(uchar[] p) {
    int n = p.length;
    if (n < 1) {
        return (std::unicode::utf8::rune_error(), 0);
    }
    int b0 = p[0] as int;
    if (b0 < 128) {
        return (b0 as char, 1);
    }
    if (b0 >= 194 && b0 <= 223) {
        if (n < 2) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b1 = p[1] as int;
        if (!is_cont(b1)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        return ((((b0 & 31) << 6) | (b1 & 63)) as char, 2);
    }
    if (b0 >= 224 && b0 <= 239) {
        if (n < 2) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b1 = p[1] as int;
        if (b0 == 224) {
            if (b1 < 160 || b1 > 191) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else if (b0 == 237) {
            if (b1 < 128 || b1 > 159) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else {
            if (!is_cont(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (n < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = p[2] as int;
        if (!is_cont(b2)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        return ((((b0 & 15) << 12) | ((b1 & 63) << 6) | (b2 & 63)) as char, 3);
    }
    if (b0 >= 240 && b0 <= 244) {
        if (n < 2) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b1 = p[1] as int;
        if (b0 == 240) {
            if (b1 < 144 || b1 > 191) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else if (b0 == 244) {
            if (b1 < 128 || b1 > 143) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        } else {
            if (!is_cont(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (n < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = p[2] as int;
        if (!is_cont(b2)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        if (n < 4) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b3 = p[3] as int;
        if (!is_cont(b3)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        return ((((b0 & 7) << 18) | ((b1 & 63) << 12) | ((b2 & 63) << 6) | (b3 & 63)) as char, 4);
    }
    return (std::unicode::utf8::rune_error(), 1);
}

/// Decode the last UTF-8 rune in `s`.
(char, int) std::unicode::utf8::decode_last_rune_in_string(std::string s) {
    int end = s.length;
    if (end == 0) {
        return (std::unicode::utf8::rune_error(), 0);
    }
    int start = end - 1;
    int lastByte = s[start] as int;
    if (lastByte < 128) {
        return (lastByte as char, 1);
    }
    int lim = end - 4;
    if (lim < 0) {
        lim = 0;
    }
    start -= 1;
    while (start >= lim) {
        if (std::unicode::utf8::rune_start(s[start])) {
            break;
        }
        start -= 1;
    }
    if (start < 0) {
        start = 0;
    }
    auto decoded = std::unicode::utf8::decode_rune_at(s, start);
    if (start + decoded.1 != end) {
        return (std::unicode::utf8::rune_error(), 1);
    }
    return decoded;
}

/// Decode the last UTF-8 rune in byte slice `p`.
(char, int) std::unicode::utf8::decode_last_rune(uchar[] p) {
    int end = p.length;
    if (end == 0) {
        return (std::unicode::utf8::rune_error(), 0);
    }
    int start = end - 1;
    int lastByte = p[start] as int;
    if (lastByte < 128) {
        return (lastByte as char, 1);
    }
    int lim = end - 4;
    if (lim < 0) {
        lim = 0;
    }
    start -= 1;
    while (start >= lim) {
        if (std::unicode::utf8::rune_start(p[start])) {
            break;
        }
        start -= 1;
    }
    if (start < 0) {
        start = 0;
    }
    auto decoded = std::unicode::utf8::decode_rune(p[start..end]);
    if (start + decoded.1 != end) {
        return (std::unicode::utf8::rune_error(), 1);
    }
    return decoded;
}

/// Encode `r` into `dst` (which must have length >= `rune_len(r)`) and return bytes written.
///
/// Invalid runes encode as `U+FFFD`.
int std::unicode::utf8::encode_rune(uchar[] dst, char r) {
    int code = r as int;
    if (code < 0 || (code >= 55296 && code <= 57343) || code > 1114111) {
        code = 65533;
    }
    if (code <= 127) {
        dst[0] = code as uchar;
        return 1;
    }
    if (code <= 2047) {
        dst[0] = (192 | (code >> 6)) as uchar;
        dst[1] = (128 | (code & 63)) as uchar;
        return 2;
    }
    if (code <= 65535) {
        dst[0] = (224 | (code >> 12)) as uchar;
        dst[1] = (128 | ((code >> 6) & 63)) as uchar;
        dst[2] = (128 | (code & 63)) as uchar;
        return 3;
    }
    dst[0] = (240 | (code >> 18)) as uchar;
    dst[1] = (128 | ((code >> 12) & 63)) as uchar;
    dst[2] = (128 | ((code >> 6) & 63)) as uchar;
    dst[3] = (128 | (code & 63)) as uchar;
    return 4;
}

/// Append the UTF-8 encoding of `r` to `dst` and return the extended slice.
uchar[] std::unicode::utf8::append_rune(uchar[] dst, char r) {
    int code = r as int;
    if (code < 0 || (code >= 55296 && code <= 57343) || code > 1114111) {
        code = 65533;
    }
    if (code <= 127) {
        return __go_append(dst, code as uchar);
    }
    if (code <= 2047) {
        dst = __go_append(dst, (192 | (code >> 6)) as uchar);
        return __go_append(dst, (128 | (code & 63)) as uchar);
    }
    if (code <= 65535) {
        dst = __go_append(dst, (224 | (code >> 12)) as uchar);
        dst = __go_append(dst, (128 | ((code >> 6) & 63)) as uchar);
        return __go_append(dst, (128 | (code & 63)) as uchar);
    }
    dst = __go_append(dst, (240 | (code >> 18)) as uchar);
    dst = __go_append(dst, (128 | ((code >> 12) & 63)) as uchar);
    dst = __go_append(dst, (128 | ((code >> 6) & 63)) as uchar);
    return __go_append(dst, (128 | (code & 63)) as uchar);
}

/// Report whether `p` begins with a full UTF-8 encoding of a rune.
bool std::unicode::utf8::full_rune(uchar[] p) {
    int n = p.length;
    if (n == 0) {
        return false;
    }
    int b0 = p[0] as int;
    if (b0 < 128) {
        return true;
    }
    if (b0 >= 194 && b0 <= 223) {
        if (n < 2) {
            return false;
        }
        return is_cont(p[1] as int);
    }
    if (b0 >= 224 && b0 <= 239) {
        if (n < 2) {
            return false;
        }
        int b1 = p[1] as int;
        if (b0 == 224 && (b1 < 160 || b1 > 191)) {
            return true;
        }
        if (b0 == 237 && (b1 < 128 || b1 > 159)) {
            return true;
        }
        if (!is_cont(b1)) {
            return true;
        }
        if (n < 3) {
            return false;
        }
        return true;
    }
    if (b0 >= 240 && b0 <= 244) {
        if (n < 2) {
            return false;
        }
        int b1 = p[1] as int;
        if (b0 == 240 && (b1 < 144 || b1 > 191)) {
            return true;
        }
        if (b0 == 244 && (b1 < 128 || b1 > 143)) {
            return true;
        }
        if (!is_cont(b1)) {
            return true;
        }
        if (n < 3) {
            return false;
        }
        if (!is_cont(p[2] as int)) {
            return true;
        }
        if (n < 4) {
            return false;
        }
        return true;
    }
    return true;
}

/// Report whether `s` begins with a full UTF-8 encoding of a rune.
bool std::unicode::utf8::full_rune_in_string(std::string s) {
    int n = s.length;
    if (n == 0) {
        return false;
    }
    int b0 = s[0] as int;
    if (b0 < 128) {
        return true;
    }
    if (b0 >= 194 && b0 <= 223) {
        return n >= 2;
    }
    if (b0 >= 224 && b0 <= 239) {
        if (n < 2) {
            return false;
        }
        int b1 = s[1] as int;
        if (b0 == 224 && (b1 < 160 || b1 > 191)) {
            return true;
        }
        if (b0 == 237 && (b1 < 128 || b1 > 159)) {
            return true;
        }
        if (!is_cont(b1)) {
            return true;
        }
        return n >= 3;
    }
    if (b0 >= 240 && b0 <= 244) {
        if (n < 2) {
            return false;
        }
        int b1 = s[1] as int;
        if (b0 == 240 && (b1 < 144 || b1 > 191)) {
            return true;
        }
        if (b0 == 244 && (b1 < 128 || b1 > 143)) {
            return true;
        }
        if (!is_cont(b1)) {
            return true;
        }
        if (n < 3) {
            return false;
        }
        if (!is_cont(s[2] as int)) {
            return true;
        }
        return n >= 4;
    }
    return true;
}

/// Count the number of runes in byte slice `p`.
///
/// Invalid sequences are counted as single-byte runes of `U+FFFD`.
int std::unicode::utf8::rune_count(uchar[] p) {
    int np = p.length;
    int n = 0;
    int i = 0;
    while (i < np) {
        n += 1;
        int c = p[i] as int;
        if (c < 128) {
            i += 1;
            continue;
        }
        auto d = std::unicode::utf8::decode_rune(p[i..np]);
        i += d.1;
    }
    return n;
}

/// Count the number of runes in `s`.
int std::unicode::utf8::rune_count_in_string(std::string s) {
    int ns = s.length;
    int n = 0;
    int i = 0;
    while (i < ns) {
        n += 1;
        int c = s[i] as int;
        if (c < 128) {
            i += 1;
            continue;
        }
        auto d = std::unicode::utf8::decode_rune_at(s, i);
        i += d.1;
    }
    return n;
}

/// Report whether `p` consists entirely of valid UTF-8 encoded runes.
bool std::unicode::utf8::valid(uchar[] p) {
    int n = p.length;
    int i = 0;
    while (i < n) {
        int b0 = p[i] as int;
        if (b0 < 128) {
            i += 1;
            continue;
        }
        auto d = std::unicode::utf8::decode_rune(p[i..n]);
        if (d.1 == 1) {
            return false;
        }
        i += d.1;
    }
    return true;
}

/// Report whether `s` consists entirely of valid UTF-8 encoded runes.
bool std::unicode::utf8::valid_string(std::string s) {
    int n = s.length;
    int i = 0;
    while (i < n) {
        int b0 = s[i] as int;
        if (b0 < 128) {
            i += 1;
            continue;
        }
        auto d = std::unicode::utf8::decode_rune_at(s, i);
        if (d.1 == 1) {
            return false;
        }
        i += d.1;
    }
    return true;
}

/// Decode the rune at byte `offset` in `s`, returning `None` if `offset` is out
/// of bounds or the sequence is invalid UTF-8.
std::Option<(char, int)> std::unicode::utf8::decode_strict(std::string s, int offset) {
    if (offset < 0 || offset >= s.length) {
        return none<(char, int)>();
    }
    int b0 = s[offset] as int;
    if (b0 < 128) {
        return some((b0 as char, 1));
    }
    auto d = std::unicode::utf8::decode_rune_at(s, offset);
    if (d.1 == 1) {
        return none<(char, int)>();
    }
    return some(d);
}
