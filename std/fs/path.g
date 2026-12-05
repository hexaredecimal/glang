import std.fs.prelude;
import std.string.string;
import std.string.builder;
import std.string.search;
import std.string.len;

/// A dynamically sized filesystem path backed by `String` (`Ref<char>` + SSO),
/// with no fixed length limit. Value copies are cheap via copy-on-write.
struct Path {
    String data;
}

/// Construct a Path from a C string. `null` produces an empty path.
Path Path::new(const char* text) => Path{String::from(text)};

Path Path::from(String text) => Path{text.clone()};

Path make_path(const char* text) => Path::new(text);
Path to_path(const char* text) => Path::new(text);
Path std::fs::make_path(const char* text) => Path::new(text);
Path std::fs::to_path(const char* text) => Path::new(text);

/// Pointer to the Path's NUL-terminated buffer. The pointer is valid while
/// the Path value remains alive and unmodified.
const char* path_c_str(Path* path) {
    if (path == nullptr) {
        return "";
    }
    return path.data.c_str();
}

const char* c_str(Path* path) => path_c_str(path);
const char* to_string(Path* path) => path_c_str(path);
const char* std::fs::c_str(Path* path) => path_c_str(path);
String to_owned(Path* path) {
    if (path == nullptr) {
        return String::new();
    }
    return path.data.clone();
}

int path_length(Path path) => path.data.size();
int len(Path path) => path.data.size();
int length(Path path) => path.data.size();

bool path_is_empty(Path path) => path.data.is_empty();
bool is_empty(Path path) => path.data.is_empty();

bool path_ends_with_separator(Path path) {
    int n = path.data.size();
    if (n == 0) {
        return false;
    }
    const char* raw = path.data.c_str();
    char last = raw[n - 1];
    return last == '/' || last == '\\';
}

bool path_starts_with_separator(const char* text) {
    if (text == nullptr || text[0] == '\0') {
        return false;
    }
    return text[0] == '/' || text[0] == '\\';
}

/// Append `text` without inserting a separator.
Path append_path(Path path, const char* text) {
    if (text == nullptr) {
        return path;
    }
    Path result = Path{path.data.clone()};
    result.data.push(text);
    return result;
}

Path std::fs::append_path(Path path, const char* text) => append_path(path, text);

/// Join two path components with a single separator. A separator is omitted
/// when the left side already ends with one or the right side starts with one.
Path join_path(const char* left, const char* right) {
    Path result = Path::new(left);
    if (right == nullptr || right[0] == '\0') {
        return result;
    }
    bool needSeparator =
        !result.data.is_empty() && !path_ends_with_separator(result) &&
        !path_starts_with_separator(right);
    if (needSeparator) {
        result.data.push('/');
    }
    result.data.push(right);
    return result;
}

Path std::fs::join_path(const char* left, const char* right) => join_path(left, right);
Path Path::join(Path* self, const char* right) => join_path(path_c_str(self), right);

/// Remove the last component. Roots such as "/" and "C:/" are preserved.
Path parent_path(Path path) {
    int n = path.data.size();
    const char* raw = path.data.c_str();
    int end = n - 1;
    while (end >= 0 && (raw[end] == '/' || raw[end] == '\\')) {
        end = end - 1;
    }
    int split = end;
    while (split >= 0 && raw[split] != '/' && raw[split] != '\\') {
        split = split - 1;
    }
    if (split < 0) {
        if (n >= 2 && raw[1] == ':') {
            return Path{String::from(raw, 2)};
        }
        return Path{String::new()};
    }
    if (split == 0) {
        return Path{String::from(raw, 1)};
    }
    if (split == 2 && raw[1] == ':') {
        return Path{String::from(raw, 3)};
    }
    return Path{String::from(raw, split as ulong)};
}

Path std::fs::parent_path(Path path) => parent_path(path);
Path parent(Path path) => parent_path(path);

/// Collapse repeated separators and convert backslashes to forward slashes.
Path normalize_path(Path path) {
    int n = path.data.size();
    const char* raw = path.data.c_str();
    StringBuilder sb = StringBuilder::with_capacity(n);
    bool prevSlash = false;
    for (int i = 0; i < n; i = i + 1) {
        char current = raw[i];
        if (current == '\\') {
            current = '/';
        }
        if (current == '/' && prevSlash) {
            continue;
        }
        sb.push(current);
        prevSlash = current == '/';
    }
    return Path{sb.build()};
}

Path std::fs::normalize_path(Path path) => normalize_path(path);
Path normalize(Path path) => normalize_path(path);

/// True for "/root", "\\server", or "C:..." style paths.
bool path_is_absolute(Path path) {
    int n = path.data.size();
    if (n == 0) {
        return false;
    }
    const char* raw = path.data.c_str();
    if (raw[0] == '/' || raw[0] == '\\') {
        return true;
    }
    return n >= 2 && raw[1] == ':';
}

bool std::fs::is_absolute(Path path) => path_is_absolute(path);
bool is_absolute(Path path) => path_is_absolute(path);

/// Replace the extension of the final component. `extension` may include the
/// leading dot or omit it; an empty extension removes the existing suffix.
Path with_extension(Path path, const char* extension) {
    int n = path.data.size();
    const char* raw = path.data.c_str();
    int nameStart = n - 1;
    while (nameStart >= 0 && raw[nameStart] != '/' && raw[nameStart] != '\\') {
        nameStart = nameStart - 1;
    }
    nameStart = nameStart + 1;

    int dot = -1;
    for (int index = nameStart; index < n; index = index + 1) {
        if (raw[index] == '.') {
            dot = index;
        }
    }
    int baseLen = n;
    if (dot > nameStart) {
        baseLen = dot;
    }

    String out = String::from(raw, baseLen as ulong);
    if (extension != nullptr && extension[0] != '\0') {
        if (extension[0] != '.') {
            out.push('.');
        }
        out.push(extension);
    }
    return Path{out};
}

Path std::fs::with_extension(Path path, const char* extension) =>
    with_extension(path, extension);

/// Final component of a Path. The returned pointer aliases the Path buffer.
const char* path_file_name(Path* path) => std::fs::file_name(path_c_str(path));

const char* path_extension(Path* path) => std::fs::extension(path_c_str(path));

bool path_has_extension(Path* path, const char* extension) =>
    std::fs::has_extension(path_c_str(path), extension);

const char* file_name(Path* path) => path_file_name(path);
const char* extension(Path* path) => path_extension(path);
bool has_extension(Path* path, const char* extension) =>
    path_has_extension(path, extension);

// Path composition: `"C:" / "Users" / "name"`.

[[infix_operator]]
Path `/`(const char* left, const char* right) => join_path(left, right);

[[infix_operator]]
Path `/`(Path left, const char* right) => join_path(path_c_str(&left), right);

[[infix_operator]]
Path `/`(const char* left, Path right) => join_path(left, path_c_str(&right));

[[infix_operator]]
Path `/`(Path left, Path right) =>
    join_path(path_c_str(&left), path_c_str(&right));

// Path suffix concatenation without an implicit separator.

[[infix_operator]]
Path `+`(Path left, const char* suffix) => append_path(left, suffix);

[[infix_operator]]
Path `+`(Path left, Path suffix) =>
    append_path(left, path_c_str(&suffix));

[[infix_operator]]
bool `==`(Path left, Path right) =>
    std::string::equals(left.data.c_str(), right.data.c_str());

[[infix_operator]]
bool `!=`(Path left, Path right) =>
    !std::string::equals(left.data.c_str(), right.data.c_str());

/// Final component of a path. The result points into `path`; it is not a
/// newly allocated string.
const char* std::fs::file_name(const char* path) {
    if (path == nullptr) {
        return "";
    }
    int lastSeparator = -1;
    int index = 0;
    while (path[index] != '\0') {
        if (path[index] == '/' || path[index] == '\\') {
            lastSeparator = index;
        }
        index = index + 1;
    }
    if (lastSeparator < 0) {
        return path;
    }
    return path + lastSeparator + 1;
}

/// Extension including the leading dot, or an empty string when absent.
/// The result points into `path`.
const char* std::fs::extension(const char* path) {
    const char* name = std::fs::file_name(path);
    int lastDot = -1;
    int index = 0;
    while (name[index] != '\0') {
        if (name[index] == '.') {
            lastDot = index;
        }
        index = index + 1;
    }
    if (lastDot < 0 || lastDot == 0) {
        return "";
    }
    return name + lastDot;
}

/// True when `path` ends with `extension` (including the leading dot).
bool std::fs::has_extension(const char* path, const char* extension) {
    const char* actual = std::fs::extension(path);
    return std::string::equals(actual, extension);
}

const char* file_name(const char* path) => std::fs::file_name(path);
const char* extension(const char* path) => std::fs::extension(path);
bool has_extension(const char* path, const char* extension) =>
    std::fs::has_extension(path, extension);
