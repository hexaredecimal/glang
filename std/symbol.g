import std.prelude;
import std.string;
import std.option;
import std.container.list;

struct std::symbol {
    std::List<std::string> parts;
}

int size(const std::symbol* self) =>
    self.parts.size();

int length(const std::symbol* self) =>
    size(self);

bool is_empty(const std::symbol* self) =>
    size(self) == 0;

std::string part(const std::symbol* self, int index) =>
    self.parts.get(index);

bool contains(const std::symbol* self, std::string value) {
    for (int i = 0; i < size(self); i++) {
        if (part(self, i) == value) {
            return true;
        }
    }
    return false;
}

std::string to_string(const std::symbol* self) =>
    std::string::join(self.parts.items, " ");

std::Option<std::string> first(const std::symbol* self) {
    if (is_empty(self)) {
        return none<std::string>();
    }
    return some(part(self, 0));
}

std::Option<std::string> last(const std::symbol* self) {
    if (is_empty(self)) {
        return none<std::string>();
    }
    return some(part(self, size(self) - 1));
}
