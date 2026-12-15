import std.prelude;

/// UTF-8 encoding and decoding primitives modeled on Go's `unicode/utf8`.
struct std::unicode::utf8 {}

/// Unicode replacement character (`U+FFFD`), returned for invalid UTF-8 sequences.
char std::unicode::utf8::char_error() => 0 as char; // 65533 as char;

/// Characters below `char_self` (`0x80`) represent themselves as a single UTF-8 byte.
int std::unicode::utf8::char_self() => 127 as char;

/// Maximum valid Unicode code point (`U+10FFFF`).
char std::unicode::utf8::max_char() => 0 as char; // 1114111 as char;

/// Maximum number of bytes in a UTF-8 encoded Unicode character.
int std::unicode::utf8::utf_max() => 4;

/// Report whether `b` is a UTF-8 continuation byte (`0x80..0xBF`).
bool std::unicode::utf8::is_continuation(int b) => b >= 128 && b <= 191;

/// Report whether `b` can be the first byte of a UTF-8 encoded char.
bool std::unicode::utf8::char_start(uchar b) => ((b as int) & 192) != 128;

/// Report whether `r` can be legally encoded as UTF-8.
///
/// Code points out of range (`< 0` or `> U+10FFFF`) and UTF-16 surrogates
/// (`U+D800..U+DFFF`) are invalid.
bool std::unicode::utf8::valid_char(char r) {
    int code = r as int;
    if (code >= 0 && code < 55296) {
        return true;
    }
    if (code > 57343 && code <= 1114111) {
        return true;
    }
    return false;
}

/// Return the number of bytes required to encode `r` in UTF-8.
///
/// Returns `-1` if `r` is not a valid Unicode code point.
int std::unicode::utf8::char_len(char r) {
    int code = r as int;
    if (code < 0) {
        return -1;
    }
    if (code <= 127) {
        return 1;
    }
    if (code <= 2047) {
        return 2;
    }
    if (code >= 55296 && code <= 57343) {
        return -1;
    }
    if (code <= 65535) {
        return 3;
    }
    if (code <= 1114111) {
        return 4;
    }
    return -1;
}
