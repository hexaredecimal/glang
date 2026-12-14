import std.prelude;
import std.option;
import std.unicode.utf8;
import std.string.core;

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

/// `std::string`-scoped aliases.
bool std::string::contains(std::string value, std::string part) => contains(value, part);
bool std::string::has_prefix(std::string value, std::string prefix) => has_prefix(value, prefix);
bool std::string::has_suffix(std::string value, std::string suffix) => has_suffix(value, suffix);
std::Option<(std::string, std::string)> std::string::cut(std::string value, std::string sep) => cut(value, sep);
std::Option<std::string> std::string::strip_prefix(std::string value, std::string prefix) => strip_prefix(value, prefix);
std::Option<std::string> std::string::strip_suffix(std::string value, std::string suffix) => strip_suffix(value, suffix);
std::Option<int> std::string::index(std::string value, std::string part) => index(value, part);
std::Option<int> std::string::last_index(std::string value, std::string part) => last_index(value, part);
int std::string::count(std::string value, std::string part) => count(value, part);
