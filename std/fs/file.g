import std.prelude;
import std.string;
import std.result;
import std.low;

/// Low-level filesystem operations.
///
/// Prefer the wrappers in `std.fs`; this module contains the implementation
/// functions and exposes them directly as well.
struct std::fs::file {}

/// Internal response shape used by `read_file` to cross the Go boundary.
struct std::fs::file::ReadResponse {
    /// File contents on success.
    std::string value;

    /// Error message on failure.
    std::string error;
}

/// Internal response shape used by `path_kind` to cross the Go boundary.
struct std::fs::file::PathInfoResponse {
    /// Path kind: 0 for missing, 1 for a regular file, 2 for a directory.
    int value;

    /// Error message on failure.
    std::string error;
}

/// Read the entire contents of a file as a string.
///
/// Returns `Ok` with the contents, or `Err` with the operating-system error
/// message.
std::Result<std::string> std::fs::file::read_file(std::string path) {
    auto response = std::low::asm<std::fs::file::ReadResponse>(
        "func() std__fs__file__ReadResponse { data, err := os.ReadFile(path); if err != nil { return std__fs__file__ReadResponse{error: err.Error()} }; return std__fs__file__ReadResponse{value: string(data)} }()");
    if (!is_empty(response.error)) {
        return std::err<std::string>(response.error);
    }
    return std::ok(response.value);
}

/// Create or replace a file with `content`.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::file::write_file(std::string path,
                                             std::string content) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.WriteFile(path, []byte(content), 0644); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return std::ok(true);
}

/// Append `content` to a file, creating it when necessary.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::file::append_file(std::string path,
                                              std::string content) {
    std::string error = std::low::asm<std::string>(
        "func() string { file, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644); if err != nil { return err.Error() }; _, err = file.Write([]byte(content)); closeErr := file.Close(); if err != nil { return err.Error() }; if closeErr != nil { return closeErr.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return std::ok(true);
}

/// Remove a file or empty directory.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::file::remove_file(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Remove(path); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return std::ok(true);
}

/// Create a directory and any missing parent directories.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::file::create_dir(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.MkdirAll(path, 0755); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return std::ok(true);
}

/// Classify `path` as missing, a file, or a directory.
///
/// Returns `Ok(0)` when the path does not exist, `Ok(1)` for a regular file,
/// and `Ok(2)` for a directory. Returns `Err` when the path cannot be
/// inspected.
std::Result<int> std::fs::file::path_kind(std::string path) {
    auto response = std::low::asm<std::fs::file::PathInfoResponse>(
        "func() std__fs__file__PathInfoResponse { info, err := os.Stat(path); if os.IsNotExist(err) { return std__fs__file__PathInfoResponse{} }; if err != nil { return std__fs__file__PathInfoResponse{error: err.Error()} }; if info.IsDir() { return std__fs__file__PathInfoResponse{value: 2} }; return std__fs__file__PathInfoResponse{value: 1} }()");
    if (!is_empty(response.error)) {
        return std::err<int>(response.error);
    }
    return std::ok(response.value);
}

/// Report whether `path` exists.
///
/// Missing paths produce `Ok(false)`; inspection errors produce `Err`.
std::Result<bool> std::fs::file::exists(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> std::ok(info.value != 0)
        case std::Err failure -> std::err<bool>(failure.message)
    };

/// Report whether `path` exists and is a regular file.
std::Result<bool> std::fs::file::is_file(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> std::ok(info.value == 1)
        case std::Err failure -> std::err<bool>(failure.message)
    };

/// Report whether `path` exists and is a directory.
std::Result<bool> std::fs::file::is_dir(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> std::ok(info.value == 2)
        case std::Err failure -> std::err<bool>(failure.message)
    };

/// Read a file and split its contents into lines on `"\n"`.
///
/// A trailing newline produces a final empty line.
std::Result<std::string[]> std::fs::file::read_lines(std::string path) {
    std::Result<std::string> response = std::fs::file::read_file(path);
    return switch (response) {
        case std::Ok<std::string> success ->
            std::ok(std::string::split(success.value, "\n").items)
        case std::Err failure -> std::err<std::string[]>(failure.message)
    };
}

/// Write `lines` to a file, separating them with `"\n"`.
///
/// The file is created or replaced.
std::Result<bool> std::fs::file::write_lines(std::string path,
                                              std::string[] lines) =>
    std::fs::file::write_file(path, std::string::join(lines, "\n"));
