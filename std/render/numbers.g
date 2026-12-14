import std.prelude;
import std.render.types;
import std.string;
import std.convert;

/// Format `value` as a lowercase hexadecimal string without a `"0x"` prefix.
std::string std::render::hex(long value) =>
    std::convert::format_long_base(value, 16);

/// Format unsigned `value` as a lowercase hexadecimal string without a `"0x"` prefix.
std::string std::render::hex_u64(ulong value) =>
    std::convert::format_ulong_base(value, 16);

/// Format `value` as an uppercase hexadecimal string without a `"0x"` prefix.
std::string std::render::hex_upper(long value) =>
    to_upper(std::convert::format_long_base(value, 16));

/// Format `value` as a binary string without a `"0b"` prefix.
std::string std::render::bin(long value) =>
    std::convert::format_long_base(value, 2);

/// Format `value` as an octal string without a `"0o"` prefix.
std::string std::render::oct(long value) =>
    std::convert::format_long_base(value, 8);

/// Format a floating-point value with `decimals` digits after the decimal point.
std::string std::render::fixed(double value, int decimals) =>
    std::convert::format_double(value, decimals);

/// Format a floating-point value using compact decimal notation.
std::string std::render::float(double value) =>
    std::convert::format_float(value);

/// Format a signed integer with explicit `+` when positive.
std::string std::render::signed_int(long value) {
    if (value > (0 as long)) {
        return "+" + std::convert::format_long(value);
    }
    return std::convert::format_long(value);
}

/// Format an integer padded on the left with `0` up to `width` digits (preserving leading `-`).
std::string std::render::zero_pad(long value, int width) {
    if (value < (0 as long)) {
        std::string digits = std::convert::format_long(-value);
        if (digits.length + 1 >= width) {
            return "-" + digits;
        }
        return "-" + repeat("0", width - 1 - digits.length) + digits;
    }
    std::string digits = std::convert::format_long(value);
    if (digits.length >= width) {
        return digits;
    }
    return repeat("0", width - digits.length) + digits;
}
