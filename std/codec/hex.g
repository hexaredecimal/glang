import std.prelude;
import std.result;
import std.binary;
import std.string;
import std.container.list;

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
    std::List<uchar> dst = std::List<uchar>::new();
    for (int i = 0; i < src.length; i += 1) {
        int b = src[i] as int;
        push_back(&dst, hex_char_lower((b >> 4) & 15));
        push_back(&dst, hex_char_lower(b & 15));
    }
    return as_slice(&dst);
}

/// Encode byte slice `src` as a lowercase hexadecimal string.
std::string std::codec::hex::encode_to_string(uchar[] src) =>
    std::binary::from_bytes(std::codec::hex::encode(src));

/// Encode byte slice `src` as an uppercase hexadecimal string.
std::string std::codec::hex::encode_upper_to_string(uchar[] src) {
    std::List<uchar> dst = std::List<uchar>::new();
    for (int i = 0; i < src.length; i += 1) {
        int b = src[i] as int;
        push_back(&dst, hex_char_upper((b >> 4) & 15));
        push_back(&dst, hex_char_upper(b & 15));
    }
    return std::binary::from_bytes(as_slice(&dst));
}

/// Decode hexadecimal ASCII bytes `src` into raw bytes.
std::Result<uchar[]> std::codec::hex::decode(uchar[] src) {
    if ((src.length % 2) != 0) {
        return err<uchar[]>("codec::hex: odd length hex input");
    }
    std::List<uchar> dst = std::List<uchar>::new();
    for (int i = 0; i < src.length; i += 2) {
        int hi = parse_hex_nibble(src[i] as int);
        int lo = parse_hex_nibble(src[i + 1] as int);
        if (hi < 0 || lo < 0) {
            return err<uchar[]>("codec::hex: invalid hex character");
        }
        push_back(&dst, ((hi << 4) | lo) as uchar);
    }
    return ok(as_slice(&dst));
}

/// Decode hexadecimal string `s` into raw bytes.
std::Result<uchar[]> std::codec::hex::decode_string(std::string s) =>
    std::codec::hex::decode(std::binary::to_bytes(s));

/// Format a canonical hex dump of `data` (like Go's `hex.Dump`).
std::string std::codec::hex::dump(uchar[] data) {
    if (data.length == 0) {
        return "";
    }
    std::List<uchar> out = std::List<uchar>::new();
    int n = data.length;
    for (int offset = 0; offset < n; offset += 16) {
        // 8 hex digits for offset
        int shift = 28;
        while (shift >= 0) {
            push_back(&out, hex_char_lower((offset >> shift) & 15));
            shift -= 4;
        }
        push_back(&out, 32 as uchar);
        push_back(&out, 32 as uchar);

        for (int j = 0; j < 16; j += 1) {
            if (j == 8) {
                push_back(&out, 32 as uchar);
            }
            if (offset + j < n) {
                int b = data[offset + j] as int;
                push_back(&out, hex_char_lower((b >> 4) & 15));
                push_back(&out, hex_char_lower(b & 15));
                push_back(&out, 32 as uchar);
            } else {
                push_back(&out, 32 as uchar);
                push_back(&out, 32 as uchar);
                push_back(&out, 32 as uchar);
            }
        }
        push_back(&out, 32 as uchar);
        push_back(&out, 124 as uchar); // '|'
        for (int j = 0; j < 16 && offset + j < n; j += 1) {
            int b = data[offset + j] as int;
            if (b >= 32 && b <= 126) {
                push_back(&out, b as uchar);
            } else {
                push_back(&out, 46 as uchar); // '.'
            }
        }
        push_back(&out, 124 as uchar);
        push_back(&out, 10 as uchar);
    }
    return std::binary::from_bytes(as_slice(&out));
}
