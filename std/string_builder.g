import std.prelude;
import std.string;
import std.container.list;

/// A mutable string accumulator.
///
/// Appending to a `StringBuilder` amortizes concatenation costs. Call
/// `to_string()` to obtain the accumulated text.
struct std::StringBuilder {
    /// Accumulated text.
    std::List<std::string> value;
}

/// Create an empty builder.
std::StringBuilder std::StringBuilder::new() =>
    std::StringBuilder{};

/// Append `value` to the builder.
void append(std::StringBuilder* self, std::string value) {
    push_back(&self.value, value);
}

/// Append `value` followed by a newline to the builder.
void append_line(std::StringBuilder* self, std::string value) {
    push_back(&self.value, value);
    push_back(&self.value, "\n");
}

/// Remove all accumulated text.
void clear(std::StringBuilder* self) {
    self.value.clear();
}

/// Return the number of bytes currently accumulated.
int length(const std::StringBuilder* self) =>
    self.value.size();

/// Report whether the builder contains no text.
bool is_empty(const std::StringBuilder* self) =>
    length(self) == 0;

/// Return the accumulated text.
std::string to_string(const std::StringBuilder* self) =>
    join(self.value.items, "");
