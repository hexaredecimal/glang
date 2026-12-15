import std.prelude;
import std.iter;
import std.low;
import std.option;
import std.unicode.utf8;
import std.binary.core;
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
/// `char_count` or `std.iter` to count or iterate Unicode code points.
int length(std::string value) =>
    value.length;

/// Return the number of bytes in `value`.
int len(std::string value) =>
    value.length;

/// Return the number of UTF-8 Unicode code points in `value`.
int char_count(std::string value) =>
    std::unicode::utf8::char_count_in_string(value);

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

/// `std::string`-scoped alias for `compare`.
int std::string::compare(std::string a, std::string b) =>
    compare(a, b);

/// Return the byte at `index`, or `None` if `index` is out of bounds.
std::Option<uchar> byte_at(std::string value, int index) {
    if (index < 0 || index >= value.length) {
        return none<uchar>();
    }
    return some(value[index]);
}

/// Return the UTF-8 encoded width in bytes of the char starting at byte `offset`.
int char_size(std::string value, int offset) =>
    std::unicode::utf8::decode_char_at(value, offset).1;

/// Return the code point of the UTF-8 char starting at byte `offset`.
char char_value(std::string value, int offset) =>
    std::unicode::utf8::decode_char_at(value, offset).0;

/// Return the `index`-th Unicode char in `value`, or `None` when out of bounds.
std::Option<char> char_at(std::string value, int index) {
    if (index < 0) {
        return none<char>();
    }
    int pos = 0;
    int count = 0;
    while (pos < value.length) {
        auto d = std::unicode::utf8::decode_char_at(value, pos);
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

/// Convert a byte slice view to a `std::string`.
std::string from_bytes(uchar[] data) =>
    std::binary::from_bytes(data);

/// Copy the bytes of `value` into a byte slice.
uchar[] to_bytes(std::string value) =>
    std::binary::to_bytes(value);

/// Encode a single Unicode char `r` as a UTF-8 `std::string`.
std::string from_char(char r) {
    std::List<uchar> buf = std::List<uchar>::new();
    std::unicode::utf8::append_char(&buf, r);
    return std::binary::from_bytes(as_slice(&buf));
}

/// Encode a slice view of Unicode chars into a UTF-8 `std::string`.
std::string from_chars(char[] chars) {
    std::List<uchar> buf = std::List<uchar>::new();
    for (int i = 0; i < chars.length; i += 1) {
        std::unicode::utf8::append_char(&buf, chars[i]);
    }
    return std::binary::from_bytes(as_slice(&buf));
}

/// Decode `value` into a slice of Unicode code points (`char[]`).
char[] to_chars(std::string value) {
    std::List<char> chars = std::List<char>::new();
    int pos = 0;
    while (pos < value.length) {
        int b0 = value[pos] as int;
        if (b0 < 128) {
            push(&chars, b0 as char);
            pos += 1;
        } else {
            auto d = std::unicode::utf8::decode_char_at(value, pos);
            push(&chars, d.0);
            int step = d.1;
            if (step <= 0) {
                step = 1;
            }
            pos += step;
        }
    }
    return as_slice(&chars);
}

/// Iterate the Unicode code points of `value`.
///
/// The returned iterator yields `char` values (Unicode code points) rather than raw bytes.
std::Iterator<char> iter(std::string value) =>
    iter(to_chars(value));
