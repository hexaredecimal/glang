import std.prelude;
import std.result;
import std.binary;
import std.string;

/// Pure Glang hexadecimal encoding and decoding modeled on Go's `encoding/hex`.
struct std::codec::hex {}

uchar hex_char_lower(int v) {
    if (v < 10) {
        return (48 + v) as uchar;
    }
    return (97 + v - 10) as uchar;
}

uchar hex_char_upper(int v) {
    if (v < 10) {
        return (48 + v) as uchar;
    }
    return (65 + v - 10) as uchar;
}

int parse_hex_nibble(int ch) {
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

/// Encode byte slice `src` into lowercase hexadecimal ASCII bytes.
uchar[] std::codec::hex::encode(uchar[] src) {
    uchar[] dst = [];
    for (int i = 0; i < src.length; i += 1) {
        int b = src[i] as int;
        dst = __go_append(dst, hex_char_lower((b >> 4) & 15));
        dst = __go_append(dst, hex_char_lower(b & 15));
    }
    return dst;
}

/// Encode byte slice `src` as a lowercase hexadecimal string.
std::string std::codec::hex::encode_to_string(uchar[] src) =>
    std::binary::from_bytes(std::codec::hex::encode(src));

/// Encode byte slice `src` as an uppercase hexadecimal string.
std::string std::codec::hex::encode_upper_to_string(uchar[] src) {
    uchar[] dst = [];
    for (int i = 0; i < src.length; i += 1) {
        int b = src[i] as int;
        dst = __go_append(dst, hex_char_upper((b >> 4) & 15));
        dst = __go_append(dst, hex_char_upper(b & 15));
    }
    return std::binary::from_bytes(dst);
}

/// Decode hexadecimal ASCII bytes `src` into raw bytes.
std::Result<uchar[]> std::codec::hex::decode(uchar[] src) {
    if ((src.length % 2) != 0) {
        return err<uchar[]>("codec::hex: odd length hex input");
    }
    uchar[] dst = [];
    for (int i = 0; i < src.length; i += 2) {
        int hi = parse_hex_nibble(src[i] as int);
        int lo = parse_hex_nibble(src[i + 1] as int);
        if (hi < 0 || lo < 0) {
            return err<uchar[]>("codec::hex: invalid hex character");
        }
        dst = __go_append(dst, ((hi << 4) | lo) as uchar);
    }
    return ok(dst);
}

/// Decode hexadecimal string `s` into raw bytes.
std::Result<uchar[]> std::codec::hex::decode_string(std::string s) =>
    std::codec::hex::decode(std::binary::to_bytes(s));

/// Format a canonical hex dump of `data` (like Go's `hex.Dump`).
std::string std::codec::hex::dump(uchar[] data) {
    if (data.length == 0) {
        return "";
    }
    uchar[] out = [];
    int n = data.length;
    for (int offset = 0; offset < n; offset += 16) {
        // 8 hex digits for offset
        int shift = 28;
        while (shift >= 0) {
            out = __go_append(out, hex_char_lower((offset >> shift) & 15));
            shift -= 4;
        }
        out = __go_append(out, 32 as uchar);
        out = __go_append(out, 32 as uchar);

        for (int j = 0; j < 16; j += 1) {
            if (j == 8) {
                out = __go_append(out, 32 as uchar);
            }
            if (offset + j < n) {
                int b = data[offset + j] as int;
                out = __go_append(out, hex_char_lower((b >> 4) & 15));
                out = __go_append(out, hex_char_lower(b & 15));
                out = __go_append(out, 32 as uchar);
            } else {
                out = __go_append(out, 32 as uchar);
                out = __go_append(out, 32 as uchar);
                out = __go_append(out, 32 as uchar);
            }
        }
        out = __go_append(out, 32 as uchar);
        out = __go_append(out, 124 as uchar); // '|'
        for (int j = 0; j < 16 && offset + j < n; j += 1) {
            int b = data[offset + j] as int;
            if (b >= 32 && b <= 126) {
                out = __go_append(out, b as uchar);
            } else {
                out = __go_append(out, 46 as uchar); // '.'
            }
        }
        out = __go_append(out, 124 as uchar);
        out = __go_append(out, 10 as uchar);
    }
    return std::binary::from_bytes(out);
}
