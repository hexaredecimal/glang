import std.fs.file;
import std.fs.path;

/// Filesystem namespace.
///
/// These helpers delegate to `std::fs::file` and report failures through
/// `std::Result` values instead of panicking.
struct std::fs {}

/// Read the entire contents of a file as a string.
///
/// Returns `Ok` with the file contents, or `Err` with the operating-system
/// error message.
std::Result<std::string> std::fs::read_file(std::string path) =>
    std::fs::file::read_file(path);

/// Create or replace a file with `content`.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::write_file(std::string path,
                                      std::string content) =>
    std::fs::file::write_file(path, content);

/// Append `content` to a file, creating the file when it does not exist.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::append_file(std::string path,
                                       std::string content) =>
    std::fs::file::append_file(path, content);

/// Remove a file or empty directory.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::remove_file(std::string path) =>
    std::fs::file::remove_file(path);

/// Create a directory and any missing parent directories.
///
/// Returns `Ok(true)` on success, or `Err` with the operating-system error
/// message.
std::Result<bool> std::fs::create_dir(std::string path) =>
    std::fs::file::create_dir(path);

/// Report whether `path` exists.
///
/// Returns `Ok(false)` when the path does not exist and `Err` only when the
/// path cannot be inspected.
std::Result<bool> std::fs::exists(std::string path) =>
    std::fs::file::exists(path);

/// Report whether `path` exists and is a regular file.
std::Result<bool> std::fs::is_file(std::string path) =>
    std::fs::file::is_file(path);

/// Report whether `path` exists and is a directory.
std::Result<bool> std::fs::is_dir(std::string path) =>
    std::fs::file::is_dir(path);

/// Read a file and split its contents into lines on `"\n"`.
///
/// A trailing newline produces a final empty line.
std::Result<std::string[]> std::fs::read_lines(std::string path) =>
    std::fs::file::read_lines(path);

/// Write `lines` to a file, separating them with `"\n"`.
///
/// The file is created or replaced.
std::Result<bool> std::fs::write_lines(std::string path,
                                       std::string[] lines) =>
    std::fs::file::write_lines(path, lines);
