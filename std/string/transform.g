import std.prelude;
import std.container.list;
import std.unicode;
import std.unicode.utf8;
import std.binary.core;
import std.binary.transform;
import std.string.core;
import std.string.search;

/// Report whether `value` is a Unicode whitespace character.
bool is_whitespace(char value) =>
    std::unicode::is_space(value);

/// Report whether the rune at byte `offset` is Unicode whitespace.
bool rune_is_space(std::string value, int offset) =>
    is_whitespace(rune_value(value, offset));

/// Remove leading Unicode whitespace from `value`.
std::string trim_left(std::string value) {
    int start = 0;
    while (start < value.length) {
        int b0 = value[start] as int;
        if (b0 < 128) {
            if (!std::unicode::is_ascii_space(b0 as char)) {
                break;
            }
            start += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune_at(value, start);
            if (!std::unicode::is_space(d.0)) {
                break;
            }
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            start += step;
        }
    }
    return value[start..value.length];
}

/// Remove trailing Unicode whitespace from `value`.
std::string trim_right(std::string value) {
    int end = value.length;
    while (end > 0) {
        int b_last = value[end - 1] as int;
        if (b_last < 128) {
            if (!std::unicode::is_ascii_space(b_last as char)) {
                break;
            }
            end -= 1;
        } else {
            auto d = std::unicode::utf8::decode_last_rune_in_string(value[0..end]);
            if (!std::unicode::is_space(d.0)) {
                break;
            }
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            end -= step;
        }
    }
    return value[0..end];
}

/// Remove leading and trailing Unicode whitespace from `value`.
std::string trim(std::string value) =>
    trim_right(trim_left(value));

/// Remove leading and trailing runes belonging to `cutset` from `value`.
std::string trim_chars(std::string value, std::string cutset) {
    if (value.length == 0 || cutset.length == 0) {
        return value;
    }
    int start = 0;
    while (start < value.length) {
        auto d = std::unicode::utf8::decode_rune_at(value, start);
        if (!contains_rune(cutset, d.0)) {
            break;
        }
        int step = d.1;
        if (step <= 0) {
            step = 1;
        }
        start += step;
    }
    int end = value.length;
    while (end > start) {
        auto d = std::unicode::utf8::decode_last_rune_in_string(value[start..end]);
        if (!contains_rune(cutset, d.0)) {
            break;
        }
        int step = d.1;
        if (step <= 0) {
            step = 1;
        }
        end -= step;
    }
    return value[start..end];
}

/// Convert every Unicode letter in `value` to lower case.
std::string to_lower(std::string value) {
    std::List<uchar> out = std::List<uchar>::new();
    int i = 0;
    while (i < value.length) {
        int b0 = value[i] as int;
        if (b0 < 128) {
            if (b0 >= 65 && b0 <= 90) {
                push(&out, (b0 + 32) as uchar);
            } else {
                push(&out, b0 as uchar);
            }
            i += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune_at(value, i);
            std::unicode::utf8::append_rune(&out, std::unicode::to_lower(d.0));
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            i += step;
        }
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// Convert every Unicode letter in `value` to upper case.
std::string to_upper(std::string value) {
    std::List<uchar> out = std::List<uchar>::new();
    int i = 0;
    while (i < value.length) {
        int b0 = value[i] as int;
        if (b0 < 128) {
            if (b0 >= 97 && b0 <= 122) {
                push(&out, (b0 - 32) as uchar);
            } else {
                push(&out, b0 as uchar);
            }
            i += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune_at(value, i);
            std::unicode::utf8::append_rune(&out, std::unicode::to_upper(d.0));
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            i += step;
        }
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// Convert every Unicode letter in `value` to title case.
std::string to_title(std::string value) {
    std::List<uchar> out = std::List<uchar>::new();
    int i = 0;
    while (i < value.length) {
        auto d = std::unicode::utf8::decode_rune_at(value, i);
        std::unicode::utf8::append_rune(&out, std::unicode::to_title(d.0));
        int step = d.1;
        if (step <= 0) {
            step = 1;
        }
        i += step;
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// Report whether `s` and `t` interpreted as UTF-8 strings are equal under Unicode simple case folding.
bool equal_fold(std::string s, std::string t) =>
    std::binary::equal_fold(std::binary::to_bytes(s), std::binary::to_bytes(t));

/// Replace up to `n` non-overlapping occurrences of `oldValue` with `newValue` (or all when `n < 0`).
std::string replace_n(std::string value, std::string oldValue, std::string newValue, int n) {
    if (oldValue == newValue || n == 0) {
        return value;
    }
    uchar[] res = std::binary::replace(
        std::binary::to_bytes(value),
        std::binary::to_bytes(oldValue),
        std::binary::to_bytes(newValue),
        n
    );
    return std::binary::from_bytes(res);
}

/// Replace every occurrence of `oldValue` in `value` with `newValue`.
///
/// Returns `value` unchanged when `oldValue` is empty.
std::string replace(std::string value, std::string oldValue, std::string newValue) {
    if (oldValue.length == 0) {
        return value;
    }
    return replace_n(value, oldValue, newValue, -1);
}

/// Return a string consisting of `count` copies of `value`.
std::string repeat(std::string value, int count) {
    if (count <= 0 || value.length == 0) {
        return "";
    }
    uchar[] out = std::binary::repeat(std::binary::to_bytes(value), count);
    return std::binary::from_bytes(out);
}

/// Left-pad `value` using `pad_char` until its rune count reaches at least `width`.
std::string pad_left(std::string value, int width, char pad_char) {
    int current = rune_count(value);
    if (current >= width) {
        return value;
    }
    return repeat(from_rune(pad_char), width - current) + value;
}

/// Right-pad `value` using `pad_char` until its rune count reaches at least `width`.
std::string pad_right(std::string value, int width, char pad_char) {
    int current = rune_count(value);
    if (current >= width) {
        return value;
    }
    return value + repeat(from_rune(pad_char), width - current);
}

/// Return a new string with the Unicode runes of `value` in reverse order.
std::string reverse(std::string value) {
    char[] runes = to_runes(value);
    std::List<uchar> out = std::List<uchar>::new();
    int i = runes.length - 1;
    while (i >= 0) {
        std::unicode::utf8::append_rune(&out, runes[i]);
        i -= 1;
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// `std::string`-scoped aliases.
std::string std::string::trim(std::string value) => trim(value);
std::string std::string::trim_left(std::string value) => trim_left(value);
std::string std::string::trim_right(std::string value) => trim_right(value);
std::string std::string::to_lower(std::string value) => to_lower(value);
std::string std::string::to_upper(std::string value) => to_upper(value);
std::string std::string::to_title(std::string value) => to_title(value);
std::string std::string::replace(std::string value, std::string oldValue, std::string newValue) => replace(value, oldValue, newValue);
std::string std::string::replace_n(std::string value, std::string oldValue, std::string newValue, int n) => replace_n(value, oldValue, newValue, n);
std::string std::string::repeat(std::string value, int count) => repeat(value, count);
bool std::string::equal_fold(std::string s, std::string t) => equal_fold(s, t);
