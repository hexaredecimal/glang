import std.prelude;
import std.low;
import std.option;
import std.result;
import std.unicode.utf8;
import std.unicode;

/// Pure Glang byte-slice manipulation and buffered I/O utilities modeled on Go's `bytes`.
struct std::binary {}

/// Convert a byte slice `data` to a `std::string`.
///
/// This is the minimal compiler-boundary helper for converting `uchar[]` to `std::string`.
std::string std::binary::from_bytes(uchar[] data) =>
    std::low::asm<std::string>("string(data)");

/// Copy the raw bytes of `s` into a mutable byte slice.
uchar[] std::binary::to_bytes(std::string s) {
    uchar[] out = [];
    for (int i = 0; i < s.length; i += 1) {
        out = __go_append(out, s[i]);
    }
    return out;
}

/// Return a shallow copy of `b`.
uchar[] std::binary::clone(uchar[] b) {
    uchar[] out = [];
    for (int i = 0; i < b.length; i += 1) {
        out = __go_append(out, b[i]);
    }
    return out;
}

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

/// Return the index of the first occurrence of byte `b` in `s`, or `None`.
std::Option<int> std::binary::index_byte(uchar[] s, uchar b) {
    for (int i = 0; i < s.length; i += 1) {
        if (s[i] == b) {
            return some(i);
        }
    }
    return none<int>();
}

/// Return the index of the last occurrence of byte `b` in `s`, or `None`.
std::Option<int> std::binary::last_index_byte(uchar[] s, uchar b) {
    int i = s.length - 1;
    while (i >= 0) {
        if (s[i] == b) {
            return some(i);
        }
        i -= 1;
    }
    return none<int>();
}

/// Return the index of the first instance of `sep` in `s`, or `None`.
std::Option<int> std::binary::index(uchar[] s, uchar[] sep) {
    int n = sep.length;
    if (n == 0) {
        return some(0);
    }
    if (n == 1) {
        return std::binary::index_byte(s, sep[0]);
    }
    if (n > s.length) {
        return none<int>();
    }
    uchar first = sep[0];
    int limit = s.length - n;
    for (int i = 0; i <= limit; i += 1) {
        if (s[i] == first && std::binary::equal(s[i..i + n], sep)) {
            return some(i);
        }
    }
    return none<int>();
}

/// Return the index of the last instance of `sep` in `s`, or `None`.
std::Option<int> std::binary::last_index(uchar[] s, uchar[] sep) {
    int n = sep.length;
    if (n == 0) {
        return some(s.length);
    }
    if (n == 1) {
        return std::binary::last_index_byte(s, sep[0]);
    }
    if (n > s.length) {
        return none<int>();
    }
    uchar first = sep[0];
    int i = s.length - n;
    while (i >= 0) {
        if (s[i] == first && std::binary::equal(s[i..i + n], sep)) {
            return some(i);
        }
        i -= 1;
    }
    return none<int>();
}

/// Report whether `subslice` is within `b`.
bool std::binary::contains(uchar[] b, uchar[] subslice) =>
    is_some(std::binary::index(b, subslice));

/// Count the number of non-overlapping instances of `sep` in `s`.
int std::binary::count(uchar[] s, uchar[] sep) {
    if (sep.length == 0) {
        return std::unicode::utf8::rune_count(s) + 1;
    }
    int n = 0;
    int pos = 0;
    while (pos <= s.length) {
        std::Option<int> idx = std::binary::index(s[pos..s.length], sep);
        if (is_none(idx)) {
            break;
        }
        n += 1;
        pos += unwrap_option(idx) + sep.length;
    }
    return n;
}

/// Slice `s` around the first instance of `sep`, returning `(before, after)` or `None`.
std::Option<(uchar[], uchar[])> std::binary::cut(uchar[] s, uchar[] sep) {
    std::Option<int> idx = std::binary::index(s, sep);
    if (is_none(idx)) {
        return none<(uchar[], uchar[])>();
    }
    int pos = unwrap_option(idx);
    return some((s[0..pos], s[pos + sep.length..s.length]));
}

/// Strip `prefix` from `s`, returning `None` if `s` does not begin with `prefix`.
std::Option<uchar[]> std::binary::cut_prefix(uchar[] s, uchar[] prefix) {
    if (!std::binary::has_prefix(s, prefix)) {
        return none<uchar[]>();
    }
    return some(s[prefix.length..s.length]);
}

/// Strip `suffix` from `s`, returning `None` if `s` does not end with `suffix`.
std::Option<uchar[]> std::binary::cut_suffix(uchar[] s, uchar[] suffix) {
    if (!std::binary::has_suffix(s, suffix)) {
        return none<uchar[]>();
    }
    return some(s[0..s.length - suffix.length]);
}

/// Split `s` into at most `n` subslices separated by `sep`.
///
/// If `n < 0`, all subslices are returned. If `n == 0`, an empty slice is returned.
uchar[][] std::binary::split_n(uchar[] s, uchar[] sep, int n) {
    if (n == 0) {
        uchar[][] empty = [];
        return empty;
    }
    if (sep.length == 0) {
        uchar[][] parts = [];
        int i = 0;
        while (i < s.length) {
            if (n > 0 && parts.length + 1 == n) {
                parts = __go_append(parts, s[i..s.length]);
                return parts;
            }
            auto d = std::unicode::utf8::decode_rune(s[i..s.length]);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            parts = __go_append(parts, s[i..i + step]);
            i += step;
        }
        return parts;
    }
    uchar[][] parts = [];
    int start = 0;
    while (true) {
        if (n > 0 && parts.length + 1 == n) {
            parts = __go_append(parts, s[start..s.length]);
            break;
        }
        std::Option<int> idx = std::binary::index(s[start..s.length], sep);
        if (is_none(idx)) {
            parts = __go_append(parts, s[start..s.length]);
            break;
        }
        int offset = unwrap_option(idx);
        parts = __go_append(parts, s[start..start + offset]);
        start += offset + sep.length;
    }
    return parts;
}

/// Split `s` into all subslices separated by `sep`.
uchar[][] std::binary::split(uchar[] s, uchar[] sep) =>
    std::binary::split_n(s, sep, -1);

/// Concatenate `parts` with `sep` placed between adjacent elements.
uchar[] std::binary::join(uchar[][] parts, uchar[] sep) {
    uchar[] out = [];
    for (int i = 0; i < parts.length; i += 1) {
        if (i > 0) {
            for (int j = 0; j < sep.length; j += 1) {
                out = __go_append(out, sep[j]);
            }
        }
        uchar[] part = parts[i];
        for (int j = 0; j < part.length; j += 1) {
            out = __go_append(out, part[j]);
        }
    }
    return out;
}

/// Return a new byte slice consisting of `count` copies of `b`.
uchar[] std::binary::repeat(uchar[] b, int count) {
    uchar[] out = [];
    if (count <= 0 || b.length == 0) {
        return out;
    }
    for (int c = 0; c < count; c += 1) {
        for (int i = 0; i < b.length; i += 1) {
            out = __go_append(out, b[i]);
        }
    }
    return out;
}

/// Replace up to `n` non-overlapping occurrences of `old_b` with `new_b` (or all if `n < 0`).
uchar[] std::binary::replace(uchar[] s, uchar[] old_b, uchar[] new_b, int n) {
    if (std::binary::equal(old_b, new_b) || n == 0) {
        return std::binary::clone(s);
    }
    uchar[] out = [];
    if (old_b.length == 0) {
        int i = 0;
        int replaced = 0;
        while (true) {
            if (n < 0 || replaced < n) {
                for (int j = 0; j < new_b.length; j += 1) {
                    out = __go_append(out, new_b[j]);
                }
                replaced += 1;
            }
            if (i >= s.length) {
                break;
            }
            auto d = std::unicode::utf8::decode_rune(s[i..s.length]);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            for (int j = 0; j < step; j += 1) {
                out = __go_append(out, s[i + j]);
            }
            i += step;
        }
        return out;
    }
    int start = 0;
    int count = 0;
    while (start <= s.length) {
        if (n >= 0 && count >= n) {
            break;
        }
        std::Option<int> idx = std::binary::index(s[start..s.length], old_b);
        if (is_none(idx)) {
            break;
        }
        int offset = unwrap_option(idx);
        for (int j = start; j < start + offset; j += 1) {
            out = __go_append(out, s[j]);
        }
        for (int j = 0; j < new_b.length; j += 1) {
            out = __go_append(out, new_b[j]);
        }
        start += offset + old_b.length;
        count += 1;
    }
    for (int j = start; j < s.length; j += 1) {
        out = __go_append(out, s[j]);
    }
    return out;
}

/// Replace every non-overlapping occurrence of `old_b` with `new_b`.
uchar[] std::binary::replace_all(uchar[] s, uchar[] old_b, uchar[] new_b) =>
    std::binary::replace(s, old_b, new_b, -1);

/// Strip leading UTF-8 runes satisfying `pred`.
uchar[] std::binary::trim_left_func(uchar[] s, bool (*pred)(char)) {
    int i = 0;
    while (i < s.length) {
        auto d = std::unicode::utf8::decode_rune(s[i..s.length]);
        if (!pred(d.0)) {
            break;
        }
        i += d.1;
    }
    return s[i..s.length];
}

/// Strip trailing UTF-8 runes satisfying `pred`.
uchar[] std::binary::trim_right_func(uchar[] s, bool (*pred)(char)) {
    int end = s.length;
    while (end > 0) {
        auto d = std::unicode::utf8::decode_last_rune(s[0..end]);
        if (!pred(d.0)) {
            break;
        }
        end -= d.1;
    }
    return s[0..end];
}

/// Strip leading and trailing UTF-8 runes satisfying `pred`.
uchar[] std::binary::trim_func(uchar[] s, bool (*pred)(char)) =>
    std::binary::trim_right_func(std::binary::trim_left_func(s, pred), pred);

/// Strip all leading and trailing Unicode whitespace from `s`.
uchar[] std::binary::trim_space(uchar[] s) {
    int start = 0;
    while (start < s.length) {
        int b0 = s[start] as int;
        if (b0 < 128) {
            if (!std::unicode::is_ascii_space(b0 as char)) {
                break;
            }
            start += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune(s[start..s.length]);
            if (!std::unicode::is_space(d.0)) {
                break;
            }
            start += d.1;
        }
    }
    int end = s.length;
    while (end > start) {
        int b_last = s[end - 1] as int;
        if (b_last < 128) {
            if (!std::unicode::is_ascii_space(b_last as char)) {
                break;
            }
            end -= 1;
        } else {
            auto d = std::unicode::utf8::decode_last_rune(s[start..end]);
            if (!std::unicode::is_space(d.0)) {
                break;
            }
            end -= d.1;
        }
    }
    return s[start..end];
}

/// Return a reversed copy of byte slice `b`.
uchar[] std::binary::reverse(uchar[] b) {
    uchar[] out = [];
    int i = b.length - 1;
    while (i >= 0) {
        out = __go_append(out, b[i]);
        i -= 1;
    }
    return out;
}
