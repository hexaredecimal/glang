import std.prelude;
import std.option;
import std.string.string;

struct std::env {}

[[extern, c_abi]]
char* getenv(const char* name);

[[extern, c_abi]]
int setenv(const char* name, const char* value, int overwrite);

[[extern, c_abi]]
int unsetenv(const char* name);

/// Read an environment variable as an owned `String` (Box-managed).
/// Returns `std::none()` if `name` is null or unset.
std::Option<String> std::env::get(const char* name) {
    if (name == nullptr) {
        return std::none();
    }
    const char* raw = getenv(name);
    if (raw == nullptr) {
        return std::none();
    }
    return std::some(String::from(raw));
}

/// Read an environment variable or return `fallback` when unset.
String std::env::get_or(const char* name, const char* fallback) {
    auto res = std::env::get(name);
    if (res.is_none()) {
        return String::from(fallback);
    }
    return res.unwrap();
}

/// True when `name` is set in the process environment.
bool std::env::has(const char* name) {
    if (name == nullptr) {
        return false;
    }
    return getenv(name) != nullptr;
}

/// Set or overwrite an environment variable. Returns true on success.
bool std::env::set(const char* name, const char* value) {
    if (name == nullptr || value == nullptr) {
        return false;
    }
    return setenv(name, value, 1) == 0;
}

bool std::env::set(const char* name, String value) =>
    std::env::set(name, value.c_str());

/// Remove an environment variable. Returns true on success.
bool std::env::unset(const char* name) {
    if (name == nullptr) {
        return false;
    }
    return unsetenv(name) == 0;
}
