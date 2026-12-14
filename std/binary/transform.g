import std.prelude;
import std.option;
import std.container.list;
import std.unicode.utf8;
import std.unicode;
import std.binary.core;
import std.binary.search;

/// Split `s` into at most `n` subslices separated by `sep`.
///
/// If `n < 0`, all subslices are returned. If `n == 0`, an empty slice is returned.
uchar[][] std::binary::split_n(uchar[] s, uchar[] sep, int n) {
    std::List<uchar[]> parts = std::List<uchar[]>::new();
    if (n == 0) {
        return as_slice(&parts);
    }
    if (sep.length == 0) {
        int i = 0;
        while (i < s.length) {
            if (n > 0 && length(&parts) + 1 == n) {
                push(&parts, s[i..s.length]);
                return as_slice(&parts);
            }
            auto d = std::unicode::utf8::decode_rune(s[i..s.length]);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            push(&parts, s[i..i + step]);
            i += step;
        }
        return as_slice(&parts);
    }
    int start = 0;
    while (true) {
        if (n > 0 && length(&parts) + 1 == n) {
            push(&parts, s[start..s.length]);
            break;
        }
        std::Option<int> idx = std::binary::index(s[start..s.length], sep);
        if (is_none(idx)) {
            push(&parts, s[start..s.length]);
            break;
        }
        int offset = unwrap_option(idx);
        push(&parts, s[start..start + offset]);
        start += offset + sep.length;
    }
    return as_slice(&parts);
}

/// Split `s` into all subslices separated by `sep`.
uchar[][] std::binary::split(uchar[] s, uchar[] sep) =>
    std::binary::split_n(s, sep, -1);

/// Concatenate `parts` with `sep` placed between adjacent elements.
uchar[] std::binary::join(uchar[][] parts, uchar[] sep) {
    std::List<uchar> out = std::List<uchar>::new();
    for (int i = 0; i < parts.length; i += 1) {
        if (i > 0) {
            extend(&out, sep);
        }
        extend(&out, parts[i]);
    }
    return as_slice(&out);
}

/// Return a new byte slice consisting of `count` copies of `b`.
uchar[] std::binary::repeat(uchar[] b, int count) {
    std::List<uchar> out = std::List<uchar>::new();
    if (count <= 0 || b.length == 0) {
        return as_slice(&out);
    }
    for (int c = 0; c < count; c += 1) {
        extend(&out, b);
    }
    return as_slice(&out);
}

/// Replace up to `n` non-overlapping occurrences of `old_b` with `new_b` (or all if `n < 0`).
uchar[] std::binary::replace(uchar[] s, uchar[] old_b, uchar[] new_b, int n) {
    if (std::binary::equal(old_b, new_b) || n == 0) {
        return std::binary::clone(s);
    }
    std::List<uchar> out = std::List<uchar>::new();
    if (old_b.length == 0) {
        int i = 0;
        int replaced = 0;
        while (true) {
            if (n < 0 || replaced < n) {
                extend(&out, new_b);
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
            extend(&out, s[i..i + step]);
            i += step;
        }
        return as_slice(&out);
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
        extend(&out, s[start..start + offset]);
        extend(&out, new_b);
        start += offset + old_b.length;
        count += 1;
    }
    extend(&out, s[start..s.length]);
    return as_slice(&out);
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

/// Return a reversed copy of byte slice view `b`.
uchar[] std::binary::reverse(uchar[] b) {
    std::List<uchar> out = std::List<uchar>::new();
    int i = b.length - 1;
    while (i >= 0) {
        push(&out, b[i]);
        i -= 1;
    }
    return as_slice(&out);
}
