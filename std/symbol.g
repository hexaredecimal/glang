import std.prelude;
import std.string;
import std.option;
import std.container.list;

/// A symbol literal such as `:users, name, email:`.
///
/// Symbols are sequences of comma-separated string parts. They are useful for
/// lightweight tagged values and pattern matching.
struct std::symbol {
    /// The comma-separated parts of the symbol literal.
    std::List<std::string> parts;
}

/// Return the number of parts in the symbol.
int size(const std::symbol* self) =>
    self.parts.size();

/// Return the number of parts in the symbol.
int length(const std::symbol* self) =>
    size(self);

/// Report whether the symbol has no parts.
bool is_empty(const std::symbol* self) =>
    size(self) == 0;

/// Return the part at `index`.
///
/// Panics when `index` is out of bounds.
std::string part(const std::symbol* self, int index) =>
    self.parts.get(index);

/// Report whether any part equals `value`.
bool contains(const std::symbol* self, std::string value) {
    for (int i = 0; i < size(self); i++) {
        if (part(self, i) == value) {
            return true;
        }
    }
    return false;
}

/// Render the symbol as its parts joined by single spaces.
std::string to_string(const std::symbol* self) =>
    std::string::join(self.parts.items, " ");

/// Return the first part, or `None` when the symbol is empty.
std::Option<std::string> first(const std::symbol* self) {
    if (is_empty(self)) {
        return none<std::string>();
    }
    return some(part(self, 0));
}

/// Return the last part, or `None` when the symbol is empty.
std::Option<std::string> last(const std::symbol* self) {
    if (is_empty(self)) {
        return none<std::string>();
    }
    return some(part(self, size(self) - 1));
}
