import std.prelude;
import std.string;

struct std::StringBuilder {
    std::string value;
}

std::StringBuilder std::StringBuilder::new() =>
    std::StringBuilder{};

void append(std::StringBuilder* self, std::string value) {
    self.value += value;
}

void append_line(std::StringBuilder* self, std::string value) {
    self.value += value;
    self.value += "\n";
}

void clear(std::StringBuilder* self) {
    self.value = "";
}

int length(const std::StringBuilder* self) =>
    self.value.length;

bool is_empty(const std::StringBuilder* self) =>
    length(self) == 0;

std::string to_string(const std::StringBuilder* self) =>
    self.value;
