import std.prelude;
import std.result;
import std.binary;
import std.unicode;
import std.unicode.utf8;
import std.string;
import std.convert.prelude;

uchar upper_hex_char(int nibble) {
    if (nibble < 10) {
        return (48 + nibble) as uchar;
    }
    return (65 + nibble - 10) as uchar;
}

uchar lower_hex_char(int nibble) {
    if (nibble < 10) {
        return (48 + nibble) as uchar;
    }
    return (97 + nibble - 10) as uchar;
}

uchar[] append_quoted_rune(uchar[] out, char r, bool ascii_only, uchar quote_byte) {
    int code = r as int;
    if (r == (quote_byte as char) || code == 92) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, code as uchar);
    }
    if (code == 7) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 97 as uchar);
    }
    if (code == 8) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 98 as uchar);
    }
    if (code == 12) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 102 as uchar);
    }
    if (code == 10) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 110 as uchar);
    }
    if (code == 13) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 114 as uchar);
    }
    if (code == 9) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 116 as uchar);
    }
    if (code == 11) {
        out = __go_append(out, 92 as uchar);
        return __go_append(out, 118 as uchar);
    }
    bool printable = std::unicode::is_print(r);
    if (ascii_only && code >= 128) {
        printable = false;
    }
    if (printable) {
        return std::unicode::utf8::append_rune(out, r);
    }
    if (code < 256) {
        out = __go_append(out, 92 as uchar);
        out = __go_append(out, 120 as uchar);
        out = __go_append(out, lower_hex_char((code >> 4) & 15));
        return __go_append(out, lower_hex_char(code & 15));
    }
    if (code <= 65535) {
        out = __go_append(out, 92 as uchar);
        out = __go_append(out, 117 as uchar);
        out = __go_append(out, lower_hex_char((code >> 12) & 15));
        out = __go_append(out, lower_hex_char((code >> 8) & 15));
        out = __go_append(out, lower_hex_char((code >> 4) & 15));
        return __go_append(out, lower_hex_char(code & 15));
    }
    out = __go_append(out, 92 as uchar);
    out = __go_append(out, 85 as uchar);
    int shift = 28;
    while (shift >= 0) {
        out = __go_append(out, lower_hex_char((code >> shift) & 15));
        shift -= 4;
    }
    return out;
}

std::string quote_with(std::string s, bool ascii_only) {
    uchar[] out = [];
    out = __go_append(out, 34 as uchar);
    int pos = 0;
    while (pos < s.length) {
        int b0 = s[pos] as int;
        if (b0 < 128) {
            out = append_quoted_rune(out, b0 as char, ascii_only, 34 as uchar);
            pos += 1;
            continue;
        }
        auto d = std::unicode::utf8::decode_rune_at(s, pos);
        if (d.1 == 1) {
            out = __go_append(out, 92 as uchar);
            out = __go_append(out, 120 as uchar);
            out = __go_append(out, lower_hex_char((b0 >> 4) & 15));
            out = __go_append(out, lower_hex_char(b0 & 15));
            pos += 1;
            continue;
        }
        out = append_quoted_rune(out, d.0, ascii_only, 34 as uchar);
        pos += d.1;
    }
    out = __go_append(out, 34 as uchar);
    return std::binary::from_bytes(out);
}

/// Return a double-quoted Go/Glang string literal representing `s`.
std::string std::convert::quote(std::string s) =>
    quote_with(s, false);

/// Return a double-quoted ASCII-only string literal representing `s`.
std::string std::convert::quote_ascii(std::string s) =>
    quote_with(s, true);

/// Return a single-quoted character literal representing `r`.
std::string std::convert::quote_rune(char r) {
    uchar[] out = [];
    out = __go_append(out, 39 as uchar);
    out = append_quoted_rune(out, r, false, 39 as uchar);
    out = __go_append(out, 39 as uchar);
    return std::binary::from_bytes(out);
}

int hex_nibble(int ch) {
    if (ch >= 48 && ch <= 57) {
        return ch - 48;
    }
    if (ch >= 97 && ch <= 102) {
        return ch - 97 + 10;
    }
    if (ch >= 65 && ch <= 70) {
        return ch - 65 + 10;
    }
    return -1;
}

/// Interpret `s` as a single-quoted, double-quoted, or backquoted literal and return the unquoted string.
std::Result<std::string> std::convert::unquote(std::string s) {
    int n = s.length;
    if (n < 2) {
        return err<std::string>("convert::unquote: invalid quoted string");
    }
    uchar q = s[0];
    if (q != s[n - 1]) {
        return err<std::string>("convert::unquote: mismatched quotes");
    }
    if (q == '`') {
        std::string inner = s[1..n - 1];
        if (contains(inner, "`")) {
            return err<std::string>("convert::unquote: backtick inside raw literal");
        }
        return ok(inner);
    }
    if (q != '"' && q != '\'') {
        return err<std::string>("convert::unquote: invalid quote delimiter");
    }

    uchar[] out = [];
    int i = 1;
    int end = n - 1;
    while (i < end) {
        int b = s[i] as int;
        if (b == 10 || b == 13) {
            return err<std::string>("convert::unquote: newline in quoted string");
        }
        if (b != 92) {
            if (b < 128) {
                out = __go_append(out, b as uchar);
                i += 1;
            } else {
                auto d = std::unicode::utf8::decode_rune_at(s, i);
                out = std::unicode::utf8::append_rune(out, d.0);
                i += d.1;
            }
            continue;
        }
        i += 1;
        if (i >= end) {
            return err<std::string>("convert::unquote: trailing backslash");
        }
        int esc = s[i] as int;
        i += 1;
        if (esc == 97) { out = __go_append(out, 7 as uchar); continue; }
        if (esc == 98) { out = __go_append(out, 8 as uchar); continue; }
        if (esc == 102) { out = __go_append(out, 12 as uchar); continue; }
        if (esc == 110) { out = __go_append(out, 10 as uchar); continue; }
        if (esc == 114) { out = __go_append(out, 13 as uchar); continue; }
        if (esc == 116) { out = __go_append(out, 9 as uchar); continue; }
        if (esc == 118) { out = __go_append(out, 11 as uchar); continue; }
        if (esc == 92 || esc == 34 || esc == 39) {
            out = __go_append(out, esc as uchar);
            continue;
        }
        if (esc == 120) {
            if (i + 2 > end) {
                return err<std::string>("convert::unquote: truncated \\x escape");
            }
            int h0 = hex_nibble(s[i] as int);
            int h1 = hex_nibble(s[i + 1] as int);
            if (h0 < 0 || h1 < 0) {
                return err<std::string>("convert::unquote: invalid hex escape");
            }
            out = __go_append(out, ((h0 << 4) | h1) as uchar);
            i += 2;
            continue;
        }
        if (esc == 117 || esc == 85) {
            int count = 4;
            if (esc == 85) {
                count = 8;
            }
            if (i + count > end) {
                return err<std::string>("convert::unquote: truncated unicode escape");
            }
            int cp = 0;
            for (int k = 0; k < count; k += 1) {
                int h = hex_nibble(s[i + k] as int);
                if (h < 0) {
                    return err<std::string>("convert::unquote: invalid unicode escape");
                }
                cp = (cp << 4) | h;
            }
            char r = cp as char;
            if (!std::unicode::utf8::valid_rune(r)) {
                return err<std::string>("convert::unquote: invalid Unicode code point");
            }
            out = std::unicode::utf8::append_rune(out, r);
            i += count;
            continue;
        }
        if (esc >= 48 && esc <= 55) {
            int val = esc - 48;
            for (int k = 0; k < 2; k += 1) {
                if (i >= end) {
                    return err<std::string>("convert::unquote: truncated octal escape");
                }
                int oct = s[i] as int;
                if (oct < 48 || oct > 55) {
                    return err<std::string>("convert::unquote: invalid octal escape");
                }
                val = val * 8 + (oct - 48);
                i += 1;
            }
            if (val > 255) {
                return err<std::string>("convert::unquote: octal escape > 255");
            }
            out = __go_append(out, val as uchar);
            continue;
        }
        return err<std::string>("convert::unquote: unknown escape sequence");
    }

    if (q == '\'') {
        if (std::unicode::utf8::rune_count(out) != 1) {
            return err<std::string>("convert::unquote: single-quoted literal must contain one rune");
        }
    }
    return ok(std::binary::from_bytes(out));
}
