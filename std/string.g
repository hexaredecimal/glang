import std.prelude;
import std.iter;
import std.low;
import std.any;
import std.container.list;


type string = std::string;

[[infix_operator]]
std::string `+`(std::string left, std::string right) =>
    std::low::asm<std::string>("left + right");

[[assign_operator]]
void `+=`(std::string* self, std::string suffix) {
    *self = *self + suffix;
}

int length(std::string value) =>
    value.length;

bool is_empty(std::string value) =>
    length(value) == 0;

bool contains(std::string value, std::string part) {
    int valueLength = length(value);
    int partLength = length(part);
    if (partLength == 0) {
        return true;
    }
    if (partLength > valueLength) {
        return false;
    }
    for (int i = 0; i <= valueLength - partLength; i++) {
        if (value[i..i + partLength] == part) {
            return true;
        }
    }
    return false;
}

bool has_prefix(std::string value, std::string prefix) {
    int prefixLength = length(prefix);
    return prefixLength <= length(value) &&
           value[0..prefixLength] == prefix;
}

bool has_suffix(std::string value, std::string suffix) {
    int suffixLength = length(suffix);
    int valueLength = length(value);
    return suffixLength <= valueLength &&
           value[valueLength - suffixLength..valueLength] == suffix;
}

int rune_size(std::string value, int offset) =>
    std::low::asm<int>(
        "func() int32 { _, width := utf8.DecodeRuneInString(value[offset:]); return int32(width) }()");

char rune_value(std::string value, int offset) =>
    std::low::asm<char>(
        "func() rune { current, _ := utf8.DecodeRuneInString(value[offset:]); return current }()");

bool is_whitespace(char value) =>
    (value >= 9 && value <= 13) || value == 32 || value == 133 ||
    value == 160 || value == 5760 || (value >= 8192 && value <= 8202) ||
    value == 8232 || value == 8233 || value == 8239 || value == 8287 ||
    value == 12288;

bool rune_is_space(std::string value, int offset) =>
    is_whitespace(rune_value(value, offset));

std::string trim(std::string value) {
    int start = 0;
    int cursor = 0;
    int end = 0;
    bool leading = true;
    while (cursor < length(value)) {
        int width = rune_size(value, cursor);
        bool whitespace = rune_is_space(value, cursor);
        if (leading && whitespace) {
            start = cursor + width;
        } else {
            leading = false;
            if (!whitespace) {
                end = cursor + width;
            }
        }
        cursor += width;
    }
    if (end < start) {
        end = start;
    }
    return value[start..end];
}

std::string to_lower(std::string value) {
    std::string result = "";
    int i = 0;
    while (i < length(value)) {
        int width = rune_size(value, i);
        result += std::low::asm<std::string>(
            "func() string { current, _ := utf8.DecodeRuneInString(value[i:]); return string(unicode.ToLower(current)) }()");
        i += width;
    }
    return result;
}

std::string to_upper(std::string value) {
    std::string result = "";
    int i = 0;
    while (i < length(value)) {
        int width = rune_size(value, i);
        result += std::low::asm<std::string>(
            "func() string { current, _ := utf8.DecodeRuneInString(value[i:]); return string(unicode.ToUpper(current)) }()");
        i += width;
    }
    return result;
}

std::string replace(std::string value, std::string oldValue,
                    std::string newValue) {
    int oldLength = length(oldValue);
    if (oldLength == 0) {
        return value;
    }
    std::string result = "";
    int start = 0;
    int i = 0;
    while (i + oldLength <= length(value)) {
        if (value[i..i + oldLength] == oldValue) {
            result += value[start..i];
            result += newValue;
            i += oldLength;
            start = i;
        } else {
            i++;
        }
    }
    result += value[start..length(value)];
    return result;
}

std::List<std::string> split(std::string value, std::string separator) {
    std::List<std::string> result = std::List<std::string>::new();
    int separatorLength = length(separator);
    if (separatorLength == 0) {
        result.push_back(value);
        return result;
    }
    int start = 0;
    int i = 0;
    while (i + separatorLength <= length(value)) {
        if (value[i..i + separatorLength] == separator) {
            result.push_back(value[start..i]);
            i += separatorLength;
            start = i;
        } else {
            i++;
        }
    }
    result.push_back(value[start..length(value)]);
    return result;
}

std::string join(std::string[] values, std::string separator) {
    std::string result = "";
    for (int i = 0; i < values.length; i++) {
        if (i > 0) {
            result += separator;
        }
        result += values[i];
    }
    return result;
}

std::string std::format(std::string pattern, std::any ... args) {
    std::string result = "";
    int argIndex = 0;
    int cursor = 0;
    while (cursor < pattern.length) {
        if (cursor + 1 < pattern.length && pattern[cursor] == '{' &&
            pattern[cursor + 1] == '}') {
            if (argIndex < args.length) {
                result += std::low::asm<std::string>(
                    "fmt.Sprint(args[argIndex])");
                argIndex += 1;
            } else {
                result += "{}";
            }
            cursor += 2;
        } else {
            result += pattern[cursor..cursor + 1];
            cursor += 1;
        }
    }
    return result;
}


std::Iterator<char> iter(std::string value) =>
    iter(std::low::asm<char[]>("[]rune(value)"));

std::List<std::string> std::string::split(std::string value,
                                  std::string separator) =>
    split(value, separator);

std::string std::string::join(std::string[] values,
                              std::string separator) =>
    join(values, separator);

bool std::string::contains(std::string value, std::string part) =>
    contains(value, part);

bool std::string::has_prefix(std::string value, std::string prefix) =>
    has_prefix(value, prefix);

bool std::string::has_suffix(std::string value, std::string suffix) =>
    has_suffix(value, suffix);

std::string std::string::trim(std::string value) =>
    trim(value);

std::string std::string::to_lower(std::string value) =>
    to_lower(value);

std::string std::string::to_upper(std::string value) =>
    to_upper(value);

std::string std::string::replace(std::string value, std::string oldValue,
                                 std::string newValue) =>
    replace(value, oldValue, newValue);
