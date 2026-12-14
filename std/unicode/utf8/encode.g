import std.prelude;
import std.container.list;
import std.unicode.utf8.types;
import std.unicode.utf8.decode;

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

/// Append the UTF-8 encoding of `r` to dynamic byte list `dst`.
void std::unicode::utf8::append_rune(std::List<uchar>* dst, char r) {
    int code = r as int;
    if (code < 0 || (code >= 55296 && code <= 57343) || code > 1114111) {
        code = 65533;
    }
    if (code <= 127) {
        push(dst, code as uchar);
        return;
    }
    if (code <= 2047) {
        push(dst, (192 | (code >> 6)) as uchar);
        push(dst, (128 | (code & 63)) as uchar);
        return;
    }
    if (code <= 65535) {
        push(dst, (224 | (code >> 12)) as uchar);
        push(dst, (128 | ((code >> 6) & 63)) as uchar);
        push(dst, (128 | (code & 63)) as uchar);
        return;
    }
    push(dst, (240 | (code >> 18)) as uchar);
    push(dst, (128 | ((code >> 12) & 63)) as uchar);
    push(dst, (128 | ((code >> 6) & 63)) as uchar);
    push(dst, (128 | (code & 63)) as uchar);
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
        return std::unicode::utf8::is_continuation(p[1] as int);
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
        if (!std::unicode::utf8::is_continuation(b1)) {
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
        if (!std::unicode::utf8::is_continuation(b1)) {
            return true;
        }
        if (n < 3) {
            return false;
        }
        if (!std::unicode::utf8::is_continuation(p[2] as int)) {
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
        if (!std::unicode::utf8::is_continuation(b1)) {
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
        if (!std::unicode::utf8::is_continuation(b1)) {
            return true;
        }
        if (n < 3) {
            return false;
        }
        if (!std::unicode::utf8::is_continuation(s[2] as int)) {
            return true;
        }
        return n >= 4;
    }
    return true;
}

/// Count the number of runes in byte slice view `p`.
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
