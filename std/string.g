import std.prelude;
import std.iter;
import std.low;
import std.any;
import std.option;
import std.unicode.utf8;
import std.unicode;
import std.binary;
import std.container.list;

/// Alias for `std::string`.
type string = std::string;

/// Concatenate two strings.
[[infix_operator]]
std::string `+`(std::string left, std::string right) =>
    std::low::asm<std::string>("left + right");

/// Append `suffix` to a string in place.
[[assign_operator]]
void `+=`(std::string* self, std::string suffix) {
    *self = *self + suffix;
}

/// Return the number of bytes in `value`.
///
/// For UTF-8 text this is not necessarily the number of characters; use
/// `rune_count` or `std.iter` to count or iterate Unicode code points.
int length(std::string value) =>
    value.length;

/// Return the number of bytes in `value`.
int len(std::string value) =>
    value.length;

/// Return the number of UTF-8 Unicode code points in `value`.
int rune_count(std::string value) =>
    std::unicode::utf8::rune_count_in_string(value);

/// Report whether `value` contains no bytes.
bool is_empty(std::string value) =>
    value.length == 0;

/// Lexicographically compare two strings by byte order, returning `-1`, `0`, or `1`.
int compare(std::string a, std::string b) {
    if (a == b) {
        return 0;
    }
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
    return 1;
}

/// Return the byte at `index`, or `None` if `index` is out of bounds.
std::Option<uchar> byte_at(std::string value, int index) {
    if (index < 0 || index >= value.length) {
        return none<uchar>();
    }
    return some(value[index]);
}

/// Return the UTF-8 encoded width in bytes of the rune starting at byte `offset`.
int rune_size(std::string value, int offset) =>
    std::unicode::utf8::decode_rune_at(value, offset).1;

/// Return the code point of the UTF-8 rune starting at byte `offset`.
char rune_value(std::string value, int offset) =>
    std::unicode::utf8::decode_rune_at(value, offset).0;

/// Return the `index`-th Unicode rune in `value`, or `None` when out of bounds.
std::Option<char> rune_at(std::string value, int index) {
    if (index < 0) {
        return none<char>();
    }
    int pos = 0;
    int count = 0;
    while (pos < value.length) {
        auto d = std::unicode::utf8::decode_rune_at(value, pos);
        if (count == index) {
            return some(d.0);
        }
        int step = d.1;
        if (step <= 0) {
            step = 1;
        }
        pos += step;
        count += 1;
    }
    return none<char>();
}

/// Convert a byte slice to a `std::string`.
std::string from_bytes(uchar[] data) =>
    std::binary::from_bytes(data);

/// Copy the bytes of `value` into a byte slice.
uchar[] to_bytes(std::string value) =>
    std::binary::to_bytes(value);

/// Encode a single Unicode rune `r` as a UTF-8 `std::string`.
std::string from_rune(char r) {
    uchar[] buf = [];
    buf = std::unicode::utf8::append_rune(buf, r);
    return std::binary::from_bytes(buf);
}

/// Encode a slice of Unicode runes into a UTF-8 `std::string`.
std::string from_runes(char[] runes) {
    uchar[] buf = [];
    for (int i = 0; i < runes.length; i += 1) {
        buf = std::unicode::utf8::append_rune(buf, runes[i]);
    }
    return std::binary::from_bytes(buf);
}

/// Decode `value` into a slice of Unicode code points (`char[]`).
char[] to_runes(std::string value) {
    char[] runes = [];
    int pos = 0;
    while (pos < value.length) {
        int b0 = value[pos] as int;
        if (b0 < 128) {
            runes = __go_append(runes, b0 as char);
            pos += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune_at(value, pos);
            runes = __go_append(runes, d.0);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            pos += step;
        }
    }
    return runes;
}

/// Return the byte index of the first occurrence of `part` in `value`, or `None`.
std::Option<int> index(std::string value, std::string part) {
    int partLen = part.length;
    if (partLen == 0) {
        return some(0);
    }
    if (partLen > value.length) {
        return none<int>();
    }
    if (partLen == 1) {
        uchar target = part[0];
        for (int i = 0; i < value.length; i += 1) {
            if (value[i] == target) {
                return some(i);
            }
        }
        return none<int>();
    }
    uchar first = part[0];
    int limit = value.length - partLen;
    for (int i = 0; i <= limit; i += 1) {
        if (value[i] == first && value[i..i + partLen] == part) {
            return some(i);
        }
    }
    return none<int>();
}

/// Return the byte index of the last occurrence of `part` in `value`, or `None`.
std::Option<int> last_index(std::string value, std::string part) {
    int partLen = part.length;
    if (partLen == 0) {
        return some(value.length);
    }
    if (partLen > value.length) {
        return none<int>();
    }
    if (partLen == 1) {
        uchar target = part[0];
        int i = value.length - 1;
        while (i >= 0) {
            if (value[i] == target) {
                return some(i);
            }
            i -= 1;
        }
        return none<int>();
    }
    uchar first = part[0];
    int i = value.length - partLen;
    while (i >= 0) {
        if (value[i] == first && value[i..i + partLen] == part) {
            return some(i);
        }
        i -= 1;
    }
    return none<int>();
}

/// Return the byte index of the first occurrence of byte `b` in `value`, or `None`.
std::Option<int> index_byte(std::string value, uchar b) {
    for (int i = 0; i < value.length; i += 1) {
        if (value[i] == b) {
            return some(i);
        }
    }
    return none<int>();
}

/// Return the byte index of the last occurrence of byte `b` in `value`, or `None`.
std::Option<int> last_index_byte(std::string value, uchar b) {
    int i = value.length - 1;
    while (i >= 0) {
        if (value[i] == b) {
            return some(i);
        }
        i -= 1;
    }
    return none<int>();
}

/// Return the byte index of the first occurrence of rune `r` in `value`, or `None`.
std::Option<int> index_rune(std::string value, char r) {
    int code = r as int;
    if (code >= 0 && code < 128) {
        return index_byte(value, code as uchar);
    }
    if (!std::unicode::utf8::valid_rune(r)) {
        r = std::unicode::utf8::rune_error();
    }
    return index(value, from_rune(r));
}

/// Report whether `value` contains `part`.
///
/// An empty `part` is considered present in every string.
bool contains(std::string value, std::string part) =>
    is_some(index(value, part));

/// Report whether `value` contains any Unicode code point present in `chars`.
bool contains_any(std::string value, std::string chars) {
    if (value.length == 0 || chars.length == 0) {
        return false;
    }
    int pos = 0;
    while (pos < chars.length) {
        auto d = std::unicode::utf8::decode_rune_at(chars, pos);
        if (is_some(index_rune(value, d.0))) {
            return true;
        }
        int step = d.1;
        if (step <= 0) {
            step = 1;
        }
        pos += step;
    }
    return false;
}

/// Report whether `value` contains the Unicode code point `r`.
bool contains_rune(std::string value, char r) =>
    is_some(index_rune(value, r));

/// Count the number of non-overlapping instances of `part` in `value`.
int count(std::string value, std::string part) {
    if (part.length == 0) {
        return rune_count(value) + 1;
    }
    int n = 0;
    int pos = 0;
    while (pos <= value.length) {
        std::Option<int> idx = index(value[pos..value.length], part);
        if (is_none(idx)) {
            break;
        }
        n += 1;
        pos += unwrap_option(idx) + part.length;
    }
    return n;
}

/// Report whether `value` starts with `prefix`.
bool has_prefix(std::string value, std::string prefix) {
    int prefixLength = prefix.length;
    return prefixLength <= value.length &&
           value[0..prefixLength] == prefix;
}

/// Report whether `value` ends with `suffix`.
bool has_suffix(std::string value, std::string suffix) {
    int suffixLength = suffix.length;
    int valueLength = value.length;
    return suffixLength <= valueLength &&
           value[valueLength - suffixLength..valueLength] == suffix;
}

/// Remove `prefix` from `value`, returning `None` if `value` does not begin with `prefix`.
std::Option<std::string> strip_prefix(std::string value, std::string prefix) {
    if (!has_prefix(value, prefix)) {
        return none<std::string>();
    }
    return some(value[prefix.length..value.length]);
}

/// Remove `suffix` from `value`, returning `None` if `value` does not end with `suffix`.
std::Option<std::string> strip_suffix(std::string value, std::string suffix) {
    if (!has_suffix(value, suffix)) {
        return none<std::string>();
    }
    return some(value[0..value.length - suffix.length]);
}

/// Return `value` without the provided leading `prefix` (or unchanged if absent).
std::string trim_prefix(std::string value, std::string prefix) {
    if (has_prefix(value, prefix)) {
        return value[prefix.length..value.length];
    }
    return value;
}

/// Return `value` without the provided trailing `suffix` (or unchanged if absent).
std::string trim_suffix(std::string value, std::string suffix) {
    if (has_suffix(value, suffix)) {
        return value[0..value.length - suffix.length];
    }
    return value;
}

/// Slice `value` around the first occurrence of `sep`, returning `(before, after)` or `None`.
std::Option<(std::string, std::string)> cut(std::string value, std::string sep) {
    std::Option<int> idx = index(value, sep);
    if (is_none(idx)) {
        return none<(std::string, std::string)>();
    }
    int pos = unwrap_option(idx);
    return some((value[0..pos], value[pos + sep.length..value.length]));
}

/// Rust-style alias for `cut`: split once around the first occurrence of `sep`.
std::Option<(std::string, std::string)> split_once(std::string value, std::string sep) =>
    cut(value, sep);

/// Split once around the last occurrence of `sep`, returning `(before, after)` or `None`.
std::Option<(std::string, std::string)> rsplit_once(std::string value, std::string sep) {
    std::Option<int> idx = last_index(value, sep);
    if (is_none(idx)) {
        return none<(std::string, std::string)>();
    }
    int pos = unwrap_option(idx);
    return some((value[0..pos], value[pos + sep.length..value.length]));
}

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
    uchar[] out = [];
    int i = 0;
    while (i < value.length) {
        int b0 = value[i] as int;
        if (b0 < 128) {
            if (b0 >= 65 && b0 <= 90) {
                out = __go_append(out, (b0 + 32) as uchar);
            } else {
                out = __go_append(out, b0 as uchar);
            }
            i += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune_at(value, i);
            char mapped = std::unicode::to_lower(d.0);
            out = std::unicode::utf8::append_rune(out, mapped);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            i += step;
        }
    }
    return std::binary::from_bytes(out);
}

/// Convert every Unicode letter in `value` to upper case.
std::string to_upper(std::string value) {
    uchar[] out = [];
    int i = 0;
    while (i < value.length) {
        int b0 = value[i] as int;
        if (b0 < 128) {
            if (b0 >= 97 && b0 <= 122) {
                out = __go_append(out, (b0 - 32) as uchar);
            } else {
                out = __go_append(out, b0 as uchar);
            }
            i += 1;
        } else {
            auto d = std::unicode::utf8::decode_rune_at(value, i);
            char mapped = std::unicode::to_upper(d.0);
            out = std::unicode::utf8::append_rune(out, mapped);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            i += step;
        }
    }
    return std::binary::from_bytes(out);
}

/// Convert every Unicode letter in `value` to title case.
std::string to_title(std::string value) {
    uchar[] out = [];
    int i = 0;
    while (i < value.length) {
        auto d = std::unicode::utf8::decode_rune_at(value, i);
        out = std::unicode::utf8::append_rune(out, std::unicode::to_title(d.0));
        int step = d.1;
        if (step <= 0) {
            step = 1;
        }
        i += step;
    }
    return std::binary::from_bytes(out);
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

/// Split `value` into at most `n` substrings separated by `separator`.
std::string[] split_n(std::string value, std::string separator, int n) {
    std::string[] result = [];
    if (n == 0) {
        return result;
    }
    int separatorLength = separator.length;
    if (separatorLength == 0) {
        int i = 0;
        while (i < value.length) {
            if (n > 0 && result.length + 1 == n) {
                result = __go_append(result, value[i..value.length]);
                return result;
            }
            auto d = std::unicode::utf8::decode_rune_at(value, i);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            result = __go_append(result, value[i..i + step]);
            i += step;
        }
        return result;
    }
    int start = 0;
    while (true) {
        if (n > 0 && result.length + 1 == n) {
            result = __go_append(result, value[start..value.length]);
            break;
        }
        std::Option<int> found = index(value[start..value.length], separator);
        if (is_none(found)) {
            result = __go_append(result, value[start..value.length]);
            break;
        }
        int offset = unwrap_option(found);
        result = __go_append(result, value[start..start + offset]);
        start += offset + separatorLength;
    }
    return result;
}

/// Split `value` into substrings separated by `separator`.
///
/// A trailing separator produces a final empty string.
std::string[] split(std::string value, std::string separator) =>
    split_n(value, separator, -1);

/// Split `value` into a `List<std::string>` separated by `separator`.
std::List<std::string> split_list(std::string value, std::string separator) {
    std::string[] parts = split(value, separator);
    return std::List<std::string>{items: parts};
}

/// Split `value` around runs of one or more consecutive Unicode whitespace characters.
std::string[] fields(std::string value) {
    std::string[] result = [];
    int i = 0;
    while (i < value.length) {
        // Skip whitespace
        while (i < value.length) {
            int b0 = value[i] as int;
            if (b0 < 128) {
                if (!std::unicode::is_ascii_space(b0 as char)) {
                    break;
                }
                i += 1;
            } else {
                auto d = std::unicode::utf8::decode_rune_at(value, i);
                if (!std::unicode::is_space(d.0)) {
                    break;
                }
                i += d.1;
            }
        }
        if (i >= value.length) {
            break;
        }
        int start = i;
        while (i < value.length) {
            int b0 = value[i] as int;
            if (b0 < 128) {
                if (std::unicode::is_ascii_space(b0 as char)) {
                    break;
                }
                i += 1;
            } else {
                auto d = std::unicode::utf8::decode_rune_at(value, i);
                if (std::unicode::is_space(d.0)) {
                    break;
                }
                i += d.1;
            }
        }
        result = __go_append(result, value[start..i]);
    }
    return result;
}

/// Split `value` into lines, normalizing `\r\n` and omitting a single trailing newline.
std::string[] lines(std::string value) {
    std::string[] result = [];
    if (value.length == 0) {
        return result;
    }
    int start = 0;
    for (int i = 0; i < value.length; i += 1) {
        if ((value[i] as int) == 10) {
            int end = i;
            if (end > start && (value[end - 1] as int) == 13) {
                end -= 1;
            }
            result = __go_append(result, value[start..end]);
            start = i + 1;
        }
    }
    if (start < value.length) {
        int end = value.length;
        if (end > start && (value[end - 1] as int) == 13) {
            end -= 1;
        }
        result = __go_append(result, value[start..end]);
    }
    return result;
}

/// Join `values` into one string, inserting `separator` between elements.
std::string join(std::string[] values, std::string separator) {
    uchar[] out = [];
    for (int i = 0; i < values.length; i += 1) {
        if (i > 0) {
            for (int j = 0; j < separator.length; j += 1) {
                out = __go_append(out, separator[j]);
            }
        }
        std::string item = values[i];
        for (int j = 0; j < item.length; j += 1) {
            out = __go_append(out, item[j]);
        }
    }
    return std::binary::from_bytes(out);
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
    uchar[] out = [];
    int i = runes.length - 1;
    while (i >= 0) {
        out = std::unicode::utf8::append_rune(out, runes[i]);
        i -= 1;
    }
    return std::binary::from_bytes(out);
}

std::string any_to_string(std::any v) =>
    std::low::asm<std::string>("fmt.Sprint(v)");

/// Format `pattern` by replacing each `{}` with the next value in `args`.
///
/// Escaped `{{` and `}}` emit literal `{` and `}`. Placeholders without a
/// matching argument are left in the output as literal `{}`.
std::string std::format(std::string pattern, std::any ... args) {
    uchar[] out = [];
    int argIndex = 0;
    int cursor = 0;
    int n = pattern.length;
    while (cursor < n) {
        int b = pattern[cursor] as int;
        if (b == 123 && cursor + 1 < n) {
            int nextB = pattern[cursor + 1] as int;
            if (nextB == 125) {
                if (argIndex < args.length) {
                    std::string rendered = any_to_string(args[argIndex]);
                    for (int k = 0; k < rendered.length; k += 1) {
                        out = __go_append(out, rendered[k]);
                    }
                    argIndex += 1;
                } else {
                    out = __go_append(out, 123 as uchar);
                    out = __go_append(out, 125 as uchar);
                }
                cursor += 2;
                continue;
            }
            if (nextB == 123) {
                out = __go_append(out, 123 as uchar);
                cursor += 2;
                continue;
            }
        }
        if (b == 125 && cursor + 1 < n && (pattern[cursor + 1] as int) == 125) {
            out = __go_append(out, 125 as uchar);
            cursor += 2;
            continue;
        }
        out = __go_append(out, pattern[cursor]);
        cursor += 1;
    }
    return std::binary::from_bytes(out);
}

/// Iterate the Unicode code points of `value`.
///
/// The returned iterator yields `char` values (Unicode code points) rather than raw bytes.
std::Iterator<char> iter(std::string value) =>
    iter(to_runes(value));

/// `std::string`-scoped alias for `split`.
std::string[] std::string::split(std::string value, std::string separator) =>
    split(value, separator);

/// `std::string`-scoped alias for `split_n`.
std::string[] std::string::split_n(std::string value, std::string separator, int n) =>
    split_n(value, separator, n);

/// `std::string`-scoped alias for `split_list`.
std::List<std::string> std::string::split_list(std::string value, std::string separator) =>
    split_list(value, separator);

/// `std::string`-scoped alias for `join`.
std::string std::string::join(std::string[] values, std::string separator) =>
    join(values, separator);

/// `std::string`-scoped alias for `contains`.
bool std::string::contains(std::string value, std::string part) =>
    contains(value, part);

/// `std::string`-scoped alias for `has_prefix`.
bool std::string::has_prefix(std::string value, std::string prefix) =>
    has_prefix(value, prefix);

/// `std::string`-scoped alias for `has_suffix`.
bool std::string::has_suffix(std::string value, std::string suffix) =>
    has_suffix(value, suffix);

/// `std::string`-scoped alias for `trim`.
std::string std::string::trim(std::string value) =>
    trim(value);

/// `std::string`-scoped alias for `trim_left`.
std::string std::string::trim_left(std::string value) =>
    trim_left(value);

/// `std::string`-scoped alias for `trim_right`.
std::string std::string::trim_right(std::string value) =>
    trim_right(value);

/// `std::string`-scoped alias for `to_lower`.
std::string std::string::to_lower(std::string value) =>
    to_lower(value);

/// `std::string`-scoped alias for `to_upper`.
std::string std::string::to_upper(std::string value) =>
    to_upper(value);

/// `std::string`-scoped alias for `to_title`.
std::string std::string::to_title(std::string value) =>
    to_title(value);

/// `std::string`-scoped alias for `replace`.
std::string std::string::replace(std::string value, std::string oldValue, std::string newValue) =>
    replace(value, oldValue, newValue);

/// `std::string`-scoped alias for `replace_n`.
std::string std::string::replace_n(std::string value, std::string oldValue, std::string newValue, int n) =>
    replace_n(value, oldValue, newValue, n);

/// `std::string`-scoped alias for `fields`.
std::string[] std::string::fields(std::string value) =>
    fields(value);

/// `std::string`-scoped alias for `lines`.
std::string[] std::string::lines(std::string value) =>
    lines(value);

/// `std::string`-scoped alias for `repeat`.
std::string std::string::repeat(std::string value, int count) =>
    repeat(value, count);

/// `std::string`-scoped alias for `cut`.
std::Option<(std::string, std::string)> std::string::cut(std::string value, std::string sep) =>
    cut(value, sep);

/// `std::string`-scoped alias for `strip_prefix`.
std::Option<std::string> std::string::strip_prefix(std::string value, std::string prefix) =>
    strip_prefix(value, prefix);

/// `std::string`-scoped alias for `strip_suffix`.
std::Option<std::string> std::string::strip_suffix(std::string value, std::string suffix) =>
    strip_suffix(value, suffix);

/// `std::string`-scoped alias for `equal_fold`.
bool std::string::equal_fold(std::string s, std::string t) =>
    equal_fold(s, t);

/// `std::string`-scoped alias for `index`.
std::Option<int> std::string::index(std::string value, std::string part) =>
    index(value, part);

/// `std::string`-scoped alias for `last_index`.
std::Option<int> std::string::last_index(std::string value, std::string part) =>
    last_index(value, part);

/// `std::string`-scoped alias for `count`.
int std::string::count(std::string value, std::string part) =>
    count(value, part);

/// `std::string`-scoped alias for `compare`.
int std::string::compare(std::string a, std::string b) =>
    compare(a, b);
