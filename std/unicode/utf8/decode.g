import std.prelude;
import std.option;
import std.unicode.utf8.types;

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
        if (!std::unicode::utf8::is_continuation(b1)) {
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
            if (!std::unicode::utf8::is_continuation(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (avail < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = s[offset + 2] as int;
        if (!std::unicode::utf8::is_continuation(b2)) {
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
            if (!std::unicode::utf8::is_continuation(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (avail < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = s[offset + 2] as int;
        if (!std::unicode::utf8::is_continuation(b2)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        if (avail < 4) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b3 = s[offset + 3] as int;
        if (!std::unicode::utf8::is_continuation(b3)) {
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

/// Decode the first UTF-8 rune in byte slice view `p`.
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
        if (!std::unicode::utf8::is_continuation(b1)) {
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
            if (!std::unicode::utf8::is_continuation(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (n < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = p[2] as int;
        if (!std::unicode::utf8::is_continuation(b2)) {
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
            if (!std::unicode::utf8::is_continuation(b1)) {
                return (std::unicode::utf8::rune_error(), 1);
            }
        }
        if (n < 3) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b2 = p[2] as int;
        if (!std::unicode::utf8::is_continuation(b2)) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        if (n < 4) {
            return (std::unicode::utf8::rune_error(), 1);
        }
        int b3 = p[3] as int;
        if (!std::unicode::utf8::is_continuation(b3)) {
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

/// Decode the last UTF-8 rune in byte slice view `p`.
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
