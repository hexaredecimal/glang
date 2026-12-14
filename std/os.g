import std.prelude;
import std.low;
import std.option;
import std.result;
import std.string;
import std.env;

/// Cross-platform operating-system process and host utilities modeled on Go's `os`.
struct std::os {}

struct std::os::HostResponse {
    std::string value;
    std::string error;
}

/// Return the process ID of the caller.
int std::os::pid() =>
    std::low::asm<int>("int32(os.Getpid())");

/// Return the numeric ID of the caller's parent process.
int std::os::ppid() =>
    std::low::asm<int>("int32(os.Getppid())");

/// Return the host name reported by the kernel.
std::Result<std::string> std::os::hostname() {
    auto res = std::low::asm<std::os::HostResponse>(
        "func() std__os__HostResponse { h, err := os.Hostname(); if err != nil { return std__os__HostResponse{error: err.Error()} }; return std__os__HostResponse{value: h} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Terminate the current process immediately with status `code`.
void std::os::exit(int code) {
    __go_exit(code);
}

/// Return the command-line arguments passed to the process.
std::string[] std::os::args() =>
    std::env::args();

/// Return the current working directory.
std::Result<std::string> std::os::cwd() =>
    std::env::cwd();

/// Change the current working directory.
std::Result<bool> std::os::chdir(std::string dir) =>
    std::env::chdir(dir);

/// Look up environment variable `key`.
std::Option<std::string> std::os::getenv(std::string key) =>
    std::env::get_var(key);

/// Set environment variable `key`.
std::Result<bool> std::os::setenv(std::string key, std::string value) =>
    std::env::set_var(key, value);

/// Unset environment variable `key`.
std::Result<bool> std::os::unsetenv(std::string key) =>
    std::env::unset_var(key);
