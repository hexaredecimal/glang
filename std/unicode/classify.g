import std.prelude;
import std.unicode.types;
import std.unicode.tables_number;
import std.unicode.tables_casing;
import std.unicode.tables_letter;
import std.unicode.tables_mark;
import std.unicode.tables_punct;

/// Report whether `r` is an ASCII character (`0x00..0x7F`).
bool std::unicode::is_ascii(char r) {
    int code = r as int;
    return code >= 0 && code <= 127;
}

/// Report whether `r` is a Latin-1 character (`0x00..0xFF`).
bool std::unicode::is_latin1(char r) {
    int code = r as int;
    return code >= 0 && code <= 255;
}

/// Report whether `r` is an ASCII decimal digit (`0`..`9`).
bool std::unicode::is_ascii_digit(char r) => r >= '0' && r <= '9';

/// Report whether `r` is an ASCII hexadecimal digit.
bool std::unicode::is_ascii_hex_digit(char r) =>
    (r >= '0' && r <= '9') || (r >= 'a' && r <= 'f') || (r >= 'A' && r <= 'F');

/// Report whether `r` is an ASCII letter.
bool std::unicode::is_ascii_alpha(char r) =>
    (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z');

/// Report whether `r` is an ASCII letter or decimal digit.
bool std::unicode::is_ascii_alnum(char r) =>
    std::unicode::is_ascii_alpha(r) || std::unicode::is_ascii_digit(r);

/// Report whether `r` is an ASCII whitespace character (`\t`, `\n`, `\v`, `\f`, `\r`, ` `).
bool std::unicode::is_ascii_space(char r) {
    int code = r as int;
    return code == 32 || (code >= 9 && code <= 13);
}

/// Report whether `r` is a control character (`C` in Latin-1).
bool std::unicode::is_control(char r) {
    int code = r as int;
    if (code < 0 || code > 255) {
        return false;
    }
    return (latin1_prop(code) & 1) != 0;
}

/// Report whether `r` belongs to Unicode general category `C` (Other/Control/Surrogate/Format).
bool std::unicode::is_other(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    return range_contains(other_ranges(), code);
}

/// Report whether `r` is a Unicode letter (category `L`).
bool std::unicode::is_letter(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 96) != 0;
    }
    return range_contains(letter_ranges(), code);
}

/// Report whether `r` is an uppercase Unicode letter (category `Lu`).
bool std::unicode::is_upper(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 96) == 32;
    }
    return range_contains(upper_ranges(), code);
}

/// Report whether `r` is a lowercase Unicode letter (category `Ll`).
bool std::unicode::is_lower(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 96) == 64;
    }
    return range_contains(lower_ranges(), code);
}

/// Report whether `r` is a titlecase Unicode letter (category `Lt`).
bool std::unicode::is_title(char r) {
    int code = r as int;
    if (code <= 255 || code > 1114111) {
        return false;
    }
    return range_contains(title_ranges(), code);
}

/// Report whether `r` is a Unicode decimal digit (category `Nd`).
bool std::unicode::is_digit(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return code >= 48 && code <= 57;
    }
    return range_contains(nd_ranges(), code);
}

/// Report whether `r` is a Unicode number (category `N`).
bool std::unicode::is_number(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 4) != 0;
    }
    return range_contains(number_ranges(), code);
}

/// Report whether `r` is a Unicode mark character (category `M`).
bool std::unicode::is_mark(char r) {
    int code = r as int;
    if (code <= 255 || code > 1114111) {
        return false;
    }
    return range_contains(mark_ranges(), code);
}

/// Report whether `r` is a Unicode punctuation character (category `P`).
bool std::unicode::is_punct(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 2) != 0;
    }
    return range_contains(punct_ranges(), code);
}

/// Report whether `r` is a Unicode symbol character (category `S`).
bool std::unicode::is_symbol(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 8) != 0;
    }
    return range_contains(symbol_ranges(), code);
}

/// Report whether `r` is a Unicode White_Space character.
bool std::unicode::is_space(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return code == 32 || (code >= 9 && code <= 13) || code == 133 || code == 160;
    }
    return range_contains(white_space_ranges(), code);
}

/// Alias for `std::unicode::is_space`.
bool std::unicode::is_whitespace(char r) => std::unicode::is_space(r);

/// Report whether `r` is defined as printable by Go (`L`, `M`, `N`, `P`, `S`, or ASCII space).
bool std::unicode::is_print(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 128) != 0;
    }
    return range_contains(letter_ranges(), code) ||
           range_contains(mark_ranges(), code) ||
           range_contains(number_ranges(), code) ||
           range_contains(punct_ranges(), code) ||
           range_contains(symbol_ranges(), code);
}

/// Report whether `r` is defined as Graphic by Unicode (`L`, `M`, `N`, `P`, `S`, `Zs`).
bool std::unicode::is_graphic(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return false;
    }
    if (code <= 255) {
        return (latin1_prop(code) & 144) != 0;
    }
    return std::unicode::is_print(r) || range_contains(zs_ranges(), code);
}
