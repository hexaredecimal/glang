import std.prelude;
import std.result;
import std.binary;
import std.string;
import std.container.list;

/// Pure Glang Base64 encoding and decoding modeled on Go's `encoding/base64`.
///
/// Supports Standard (`+`, `/`), URL-safe (`-`, `_`), padded, and raw (unpadded) variants.
struct std::codec::base64 {}

uchar encode_6bit(int v, bool url_safe) {
    if (v < 26) {
        return (65 + v) as uchar; // A-Z
    }
    if (v < 52) {
        return (97 + (v - 26)) as uchar; // a-z
    }
    if (v < 62) {
        return (48 + (v - 52)) as uchar; // 0-9
    }
    if (v == 62) {
        if (url_safe) {
            return 45 as uchar; // '-'
        }
        return 43 as uchar; // '+'
    }
    if (url_safe) {
        return 95 as uchar; // '_'
    }
    return 47 as uchar; // '/'
}

int decode_6bit(int ch, bool url_safe) {
    if (ch >= 65 && ch <= 90) {
        return ch - 65;
    }
    if (ch >= 97 && ch <= 122) {
        return ch - 97 + 26;
    }
    if (ch >= 48 && ch <= 57) {
        return ch - 48 + 52;
    }
    if (url_safe) {
        if (ch == 45) { return 62; }
        if (ch == 95) { return 63; }
    } else {
        if (ch == 43) { return 62; }
        if (ch == 47) { return 63; }
    }
    return -1;
}

std::string encode_internal(uchar[] src, bool url_safe, bool pad) {
    std::List<uchar> out = std::List<uchar>::new();
    int n = src.length;
    int i = 0;
    while (i + 3 <= n) {
        int b0 = src[i] as int;
        int b1 = src[i + 1] as int;
        int b2 = src[i + 2] as int;
        int triple = (b0 << 16) | (b1 << 8) | b2;
        push_back(&out, encode_6bit((triple >> 18) & 63, url_safe));
        push_back(&out, encode_6bit((triple >> 12) & 63, url_safe));
        push_back(&out, encode_6bit((triple >> 6) & 63, url_safe));
        push_back(&out, encode_6bit(triple & 63, url_safe));
        i += 3;
    }
    int rem = n - i;
    if (rem == 1) {
        int b0 = src[i] as int;
        push_back(&out, encode_6bit((b0 >> 2) & 63, url_safe));
        push_back(&out, encode_6bit((b0 & 3) << 4, url_safe));
        if (pad) {
            push_back(&out, 61 as uchar);
            push_back(&out, 61 as uchar);
        }
    } else if (rem == 2) {
        int b0 = src[i] as int;
        int b1 = src[i + 1] as int;
        int pair = (b0 << 8) | b1;
        push_back(&out, encode_6bit((pair >> 10) & 63, url_safe));
        push_back(&out, encode_6bit((pair >> 4) & 63, url_safe));
        push_back(&out, encode_6bit((pair & 15) << 2, url_safe));
        if (pad) {
            push_back(&out, 61 as uchar);
        }
    }
    return std::binary::from_bytes(as_slice(&out));
}

std::Result<uchar[]> decode_internal(std::string s, bool url_safe, bool require_pad) {
    // Strip optional '\r' and '\n' whitespace characters just like Go encoding/base64.
    std::List<uchar> clean_list = std::List<uchar>::new();
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (ch != 10 && ch != 13) {
            push_back(&clean_list, ch as uchar);
        }
    }
    uchar[] clean = as_slice(&clean_list);
    int n = clean.length;
    if (n == 0) {
        uchar[] empty = [];
        return ok(empty);
    }
    if (require_pad && (n % 4) != 0) {
        return err<uchar[]>("codec::base64: input length must be a multiple of 4");
    }

    int pad_count = 0;
    if (!require_pad) {
        while (n > 0 && (clean[n - 1] as int) == 61) {
            n -= 1;
        }
        int rem_raw = n % 4;
        if (rem_raw == 1) {
            return err<uchar[]>("codec::base64: corrupt base64 input");
        }
        if (rem_raw == 2) {
            pad_count = 2;
        } else if (rem_raw == 3) {
            pad_count = 1;
        }
    } else {
        bool last_eq = (clean[n - 1] as int) == 61;
        bool prev_eq = (clean[n - 2] as int) == 61;
        if (prev_eq && !last_eq) {
            return err<uchar[]>("codec::base64: corrupt base64 padding");
        }
        if (last_eq) {
            pad_count += 1;
        }
        if (prev_eq) {
            pad_count += 1;
        }
    }

    std::List<uchar> out = std::List<uchar>::new();
    int data_end = n;
    if (require_pad && pad_count > 0) {
        data_end = n - 4;
    } else if (!require_pad && pad_count > 0) {
        data_end = n - (4 - pad_count);
    }

    int idx = 0;
    while (idx + 4 <= data_end) {
        int c0 = decode_6bit(clean[idx] as int, url_safe);
        int c1 = decode_6bit(clean[idx + 1] as int, url_safe);
        int c2 = decode_6bit(clean[idx + 2] as int, url_safe);
        int c3 = decode_6bit(clean[idx + 3] as int, url_safe);
        if (c0 < 0 || c1 < 0 || c2 < 0 || c3 < 0) {
            return err<uchar[]>("codec::base64: illegal base64 character");
        }
        int val = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
        push_back(&out, ((val >> 16) & 255) as uchar);
        push_back(&out, ((val >> 8) & 255) as uchar);
        push_back(&out, (val & 255) as uchar);
        idx += 4;
    }

    if (pad_count == 1) {
        int c0 = decode_6bit(clean[idx] as int, url_safe);
        int c1 = decode_6bit(clean[idx + 1] as int, url_safe);
        int c2 = decode_6bit(clean[idx + 2] as int, url_safe);
        if (c0 < 0 || c1 < 0 || c2 < 0) {
            return err<uchar[]>("codec::base64: illegal base64 character");
        }
        int val = (c0 << 12) | (c1 << 6) | c2;
        push_back(&out, ((val >> 10) & 255) as uchar);
        push_back(&out, ((val >> 2) & 255) as uchar);
    } else if (pad_count == 2) {
        int c0 = decode_6bit(clean[idx] as int, url_safe);
        int c1 = decode_6bit(clean[idx + 1] as int, url_safe);
        if (c0 < 0 || c1 < 0) {
            return err<uchar[]>("codec::base64: illegal base64 character");
        }
        int val = (c0 << 6) | c1;
        push_back(&out, ((val >> 4) & 255) as uchar);
    }

    return ok(as_slice(&out));
}

/// Encode `src` using standard Base64 (`+`, `/`, `=` padding).
std::string std::codec::base64::encode_std(uchar[] src) =>
    encode_internal(src, false, true);

/// Encode string `s` using standard Base64.
std::string std::codec::base64::encode_std_str(std::string s) =>
    encode_internal(std::binary::to_bytes(s), false, true);

/// Encode `src` using URL-safe Base64 (`-`, `_`, `=` padding).
std::string std::codec::base64::encode_url(uchar[] src) =>
    encode_internal(src, true, true);

/// Encode `src` using unpadded standard Base64.
std::string std::codec::base64::encode_raw_std(uchar[] src) =>
    encode_internal(src, false, false);

/// Encode `src` using unpadded URL-safe Base64.
std::string std::codec::base64::encode_raw_url(uchar[] src) =>
    encode_internal(src, true, false);

/// Decode padded standard Base64 string `s`.
std::Result<uchar[]> std::codec::base64::decode_std(std::string s) =>
    decode_internal(s, false, true);

/// Decode padded standard Base64 string `s` directly into a UTF-8 string.
std::Result<std::string> std::codec::base64::decode_std_str(std::string s) {
    std::Result<uchar[]> res = decode_internal(s, false, true);
    if (is_error(res)) {
        return err<std::string>(unwrap_error(res));
    }
    return ok(std::binary::from_bytes(unwrap(res)));
}

/// Decode padded URL-safe Base64 string `s`.
std::Result<uchar[]> std::codec::base64::decode_url(std::string s) =>
    decode_internal(s, true, true);

/// Decode unpadded standard Base64 string `s`.
std::Result<uchar[]> std::codec::base64::decode_raw_std(std::string s) =>
    decode_internal(s, false, false);

/// Decode unpadded URL-safe Base64 string `s`.
std::Result<uchar[]> std::codec::base64::decode_raw_url(std::string s) =>
    decode_internal(s, true, false);
