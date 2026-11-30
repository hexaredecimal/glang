import std.time.prelude;
import std.string.string;
import std.string.builder;

/// Append `value` padded with leading zeroes to at least `width` characters.
StringBuilder std::time::append_padded_int(StringBuilder builder, int value,
                                           int width) {
    char[32] buffer;
    snprintf(&buffer[0], 32, "%0*d", width, value);
    return builder_append_text(builder, &buffer[0]);
}

/// Append a signed value without padding.
StringBuilder std::time::append_int(StringBuilder builder, int value) =>
    builder_append_int(builder, value);

/// Append an unsigned 64-bit value without padding.
StringBuilder std::time::append_size_t(StringBuilder builder, size_t value) {
    char[32] buffer;
    snprintf(&buffer[0], 32, "%zu", value);
    return builder_append_text(builder, &buffer[0]);
}

/// Convert a builder's contents into an owned `String`.
String std::time::from_builder(StringBuilder builder) =>
    String::from(builder_c_str(&builder));
