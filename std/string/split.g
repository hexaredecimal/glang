import std.prelude;
import std.option;
import std.container.list;
import std.unicode;
import std.unicode.utf8;
import std.binary.core;
import std.string.core;
import std.string.search;

/// Split `value` into at most `n` substrings separated by `separator`.
std::string[] split_n(std::string value, std::string separator, int n) {
    std::List<std::string> result = std::List<std::string>::new();
    if (n == 0) {
        return as_slice(&result);
    }
    int separatorLength = separator.length;
    if (separatorLength == 0) {
        int i = 0;
        while (i < value.length) {
            if (n > 0 && length(&result) + 1 == n) {
                push(&result, value[i..value.length]);
                return as_slice(&result);
            }
            auto d = std::unicode::utf8::decode_char_at(value, i);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            push(&result, value[i..i + step]);
            i += step;
        }
        return as_slice(&result);
    }
    int start = 0;
    while (true) {
        if (n > 0 && length(&result) + 1 == n) {
            push(&result, value[start..value.length]);
            break;
        }
        std::Option<int> found = index(value[start..value.length], separator);
        if (is_none(found)) {
            push(&result, value[start..value.length]);
            break;
        }
        int offset = unwrap_option(found);
        push(&result, value[start..start + offset]);
        start += offset + separatorLength;
    }
    return as_slice(&result);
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
    std::List<std::string> result = std::List<std::string>::new();
    int i = 0;
    while (i < value.length) {
        while (i < value.length) {
            int b0 = value[i] as int;
            if (b0 < 128) {
                if (!std::unicode::is_ascii_space(b0 as char)) {
                    break;
                }
                i += 1;
            } else {
                auto d = std::unicode::utf8::decode_char_at(value, i);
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
                auto d = std::unicode::utf8::decode_char_at(value, i);
                if (std::unicode::is_space(d.0)) {
                    break;
                }
                i += d.1;
            }
        }
        push(&result, value[start..i]);
    }
    return as_slice(&result);
}

/// Split `value` into lines, normalizing `\r\n` and omitting a single trailing newline.
std::string[] lines(std::string value) {
    std::List<std::string> result = std::List<std::string>::new();
    if (value.length == 0) {
        return as_slice(&result);
    }
    int start = 0;
    for (int i = 0; i < value.length; i += 1) {
        if ((value[i] as int) == 10) {
            int end = i;
            if (end > start && (value[end - 1] as int) == 13) {
                end -= 1;
            }
            push(&result, value[start..end]);
            start = i + 1;
        }
    }
    if (start < value.length) {
        int end = value.length;
        if (end > start && (value[end - 1] as int) == 13) {
            end -= 1;
        }
        push(&result, value[start..end]);
    }
    return as_slice(&result);
}

/// Join `values` into one string, inserting `separator` between elements.
std::string join(std::string[] values, std::string separator) {
    std::List<uchar> out = std::List<uchar>::new();
    for (int i = 0; i < values.length; i += 1) {
        if (i > 0) {
            for (int j = 0; j < separator.length; j += 1) {
                push(&out, separator[j]);
            }
        }
        std::string item = values[i];
        for (int j = 0; j < item.length; j += 1) {
            push(&out, item[j]);
        }
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// `std::string`-scoped aliases.
std::string[] std::string::split(std::string value, std::string separator) => split(value, separator);
std::string[] std::string::split_n(std::string value, std::string separator, int n) => split_n(value, separator, n);
std::List<std::string> std::string::split_list(std::string value, std::string separator) => split_list(value, separator);
std::string std::string::join(std::string[] values, std::string separator) => join(values, separator);
std::string[] std::string::fields(std::string value) => fields(value);
std::string[] std::string::lines(std::string value) => lines(value);
