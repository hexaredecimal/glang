import std.prelude;
import std.string;
import std.binary;
import std.unicode.utf8;
import std.convert;

/// A mutable, byte-buffered string accumulator modeled on Go's `strings.Builder`.
///
/// Appending to a `StringBuilder` amortizes allocation costs. Call
/// `to_string()` to obtain the accumulated UTF-8 string.
struct std::StringBuilder {
    /// Accumulated UTF-8 bytes.
    uchar[] buffer;
}

/// Create an empty builder.
std::StringBuilder std::StringBuilder::new() =>
    std::StringBuilder{buffer: []};

/// Create an empty builder with an initial internal buffer placeholder.
std::StringBuilder std::StringBuilder::with_capacity(int capacity) =>
    std::StringBuilder{buffer: []};

/// Append `value` to the builder.
void append(std::StringBuilder* self, std::string value) {
    for (int i = 0; i < value.length; i += 1) {
        self.buffer = __go_append(self.buffer, value[i]);
    }
}

/// Append `value` followed by `"\n"` to the builder.
void append_line(std::StringBuilder* self, std::string value) {
    append(self, value);
    self.buffer = __go_append(self.buffer, 10 as uchar);
}

/// Append a single byte `b` to the builder.
void append_byte(std::StringBuilder* self, uchar b) {
    self.buffer = __go_append(self.buffer, b);
}

/// Append a slice of bytes `data` to the builder.
void append_bytes(std::StringBuilder* self, uchar[] data) {
    for (int i = 0; i < data.length; i += 1) {
        self.buffer = __go_append(self.buffer, data[i]);
    }
}

/// Append a Unicode code point `r` encoded as UTF-8.
void append_char(std::StringBuilder* self, char r) {
    self.buffer = std::unicode::utf8::append_rune(self.buffer, r);
}

/// Append a formatted 32-bit integer `value` in base 10.
void append_int(std::StringBuilder* self, int value) {
    self.buffer = std::convert::append_int(self.buffer, value, 10);
}

/// Append a formatted 64-bit integer `value` in base 10.
void append_long(std::StringBuilder* self, long value) {
    self.buffer = std::convert::append_long(self.buffer, value, 10);
}

/// Append a formatted unsigned 64-bit integer `value` in base 10.
void append_ulong(std::StringBuilder* self, ulong value) {
    self.buffer = std::convert::append_ulong(self.buffer, value, 10);
}

/// Append a formatted `bool` (`"true"` or `"false"`).
void append_bool(std::StringBuilder* self, bool value) {
    self.buffer = std::convert::append_bool(self.buffer, value);
}

/// Append a formatted `double` value.
void append_double(std::StringBuilder* self, double value) {
    append(self, std::convert::format_float(value));
}

/// Append `value` repeated `count` times.
void append_repeat(std::StringBuilder* self, std::string value, int count) {
    for (int i = 0; i < count; i += 1) {
        append(self, value);
    }
}

/// Remove all accumulated bytes.
void clear(std::StringBuilder* self) {
    self.buffer = [];
}

/// Alias for `clear`.
void reset(std::StringBuilder* self) {
    clear(self);
}

/// Return the exact number of bytes currently accumulated.
int length(const std::StringBuilder* self) =>
    self.buffer.length;

/// Return the exact number of bytes currently accumulated.
int len(const std::StringBuilder* self) =>
    self.buffer.length;

/// Report whether the builder contains no bytes.
bool is_empty(const std::StringBuilder* self) =>
    self.buffer.length == 0;

/// Return a slice view of the accumulated bytes.
uchar[] as_bytes(const std::StringBuilder* self) =>
    self.buffer;

/// Return the accumulated text as a `std::string`.
std::string to_string(const std::StringBuilder* self) =>
    std::binary::from_bytes(self.buffer);
