import std.prelude;
import std.low;
import std.option;
import std.result;
import std.string;
import std.container.map;

/// Cross-platform process environment, arguments, and platform queries modeled on
/// Go's `os` and Rust's `std::env`.
struct std::env {}

struct std::env::LookupResponse {
    std::string value;
    bool found;
}

struct std::env::StringResponse {
    std::string value;
    std::string error;
}

/// Report whether the current operating system uses Windows path conventions (`\\` separator).
bool std::env::is_windows() =>
    std::low::asm<bool>("os.PathSeparator == '\\\\'");

/// Return `"windows"` on Windows or `"unix"` on POSIX-like platforms.
std::string std::env::family() {
    if (std::env::is_windows()) {
        return "windows";
    }
    return "unix";
}

/// Return the platform-native path separator (`'\\'` on Windows, `'/'` elsewhere).
char std::env::path_separator() =>
    std::low::asm<char>("os.PathSeparator");

/// Return the platform-native path separator as a one-character string.
std::string std::env::path_separator_str() {
    if (std::env::is_windows()) {
        return "\\";
    }
    return "/";
}

/// Return the platform-native path list separator (`';'` on Windows, `':'` elsewhere).
char std::env::list_separator() =>
    std::low::asm<char>("os.PathListSeparator");

/// Return the platform-native line ending (`"\r\n"` on Windows, `"\n"` elsewhere).
std::string std::env::newline() {
    if (std::env::is_windows()) {
        return "\r\n";
    }
    return "\n";
}

/// Return the command-line arguments passed to the program (starting with the program name).
std::string[] std::env::args() =>
    std::low::asm<std::string[]>("append([]string(nil), os.Args...)");

/// Return the `index`-th command-line argument, or `None` if out of bounds.
std::Option<std::string> std::env::arg(int index) {
    std::string[] argv = std::env::args();
    if (index < 0 || index >= argv.length) {
        return none<std::string>();
    }
    return some(argv[index]);
}

/// Look up environment variable `key`, returning `Some(value)` if set or `None` if unset.
std::Option<std::string> std::env::get_var(std::string key) {
    auto res = std::low::asm<std::env::LookupResponse>(
        "func() std__env__LookupResponse { v, ok := os.LookupEnv(key); return std__env__LookupResponse{value: v, found: ok} }()");
    if (!res.found) {
        return none<std::string>();
    }
    return some(res.value);
}

/// Return the value of environment variable `key`, or `fallback` if unset.
std::string std::env::var_or(std::string key, std::string fallback) =>
    unwrap_or(std::env::get_var(key), fallback);

/// Set environment variable `key` to `value`.
std::Result<bool> std::env::set_var(std::string key, std::string value) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Setenv(key, value); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return err<bool>(error);
    }
    return ok(true);
}

/// Remove environment variable `key`.
std::Result<bool> std::env::unset_var(std::string key) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Unsetenv(key); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return err<bool>(error);
    }
    return ok(true);
}

/// Return all environment entries as `"KEY=VALUE"` strings.
std::string[] std::env::environ() =>
    std::low::asm<std::string[]>("os.Environ()");

/// Return all environment variables as a `std::string[std::string]` map.
std::string[std::string] std::env::vars() {
    std::string[std::string] result = [:];
    std::string[] raw = std::env::environ();
    for (int i = 0; i < raw.length; i += 1) {
        std::Option<(std::string, std::string)> parts = cut(raw[i], "=");
        if (is_some(parts)) {
            auto kv = unwrap_option(parts);
            set(&result, kv.0, kv.1);
        }
    }
    return result;
}

/// Return the current working directory.
std::Result<std::string> std::env::cwd() {
    auto res = std::low::asm<std::env::StringResponse>(
        "func() std__env__StringResponse { d, err := os.Getwd(); if err != nil { return std__env__StringResponse{error: err.Error()} }; return std__env__StringResponse{value: d} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Change the current working directory to `dir`.
std::Result<bool> std::env::chdir(std::string dir) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Chdir(dir); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return err<bool>(error);
    }
    return ok(true);
}

/// Return the default directory for temporary files.
std::string std::env::temp_dir() =>
    std::low::asm<std::string>("os.TempDir()");

/// Return the current user's home directory.
std::Result<std::string> std::env::home_dir() {
    auto res = std::low::asm<std::env::StringResponse>(
        "func() std__env__StringResponse { d, err := os.UserHomeDir(); if err != nil { return std__env__StringResponse{error: err.Error()} }; return std__env__StringResponse{value: d} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Return the current user's configuration directory.
std::Result<std::string> std::env::config_dir() {
    auto res = std::low::asm<std::env::StringResponse>(
        "func() std__env__StringResponse { d, err := os.UserConfigDir(); if err != nil { return std__env__StringResponse{error: err.Error()} }; return std__env__StringResponse{value: d} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Return the current user's cache directory.
std::Result<std::string> std::env::cache_dir() {
    auto res = std::low::asm<std::env::StringResponse>(
        "func() std__env__StringResponse { d, err := os.UserCacheDir(); if err != nil { return std__env__StringResponse{error: err.Error()} }; return std__env__StringResponse{value: d} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Return the path of the currently executing binary.
std::Result<std::string> std::env::executable() {
    auto res = std::low::asm<std::env::StringResponse>(
        "func() std__env__StringResponse { p, err := os.Executable(); if err != nil { return std__env__StringResponse{error: err.Error()} }; return std__env__StringResponse{value: p} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}
