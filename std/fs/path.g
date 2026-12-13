import std.prelude;
import std.string;
import std.low;

/// Portable path manipulation helpers.
struct std::fs::path {}

/// Return the shortest clean representation of `path`.
std::string std::fs::path::clean(std::string path) =>
    std::low::asm<std::string>("filepath.Clean(path)");

/// Join `left` and `right` with the platform path separator.
std::string std::fs::path::join(std::string left, std::string right) =>
    std::low::asm<std::string>("filepath.Join(left, right)");

/// Return the final element of `path`.
///
/// The result is `"."` for an empty path and the separator for a root path.
std::string std::fs::path::file_name(std::string path) =>
    std::low::asm<std::string>("filepath.Base(path)");

/// Return all but the final element of `path`.
std::string std::fs::path::parent(std::string path) =>
    std::low::asm<std::string>("filepath.Dir(path)");

/// Return the filename extension of `path`, including the leading dot.
std::string std::fs::path::extension(std::string path) =>
    std::low::asm<std::string>("filepath.Ext(path)");

/// Report whether `path` is absolute.
bool std::fs::path::is_absolute(std::string path) =>
    std::low::asm<bool>("filepath.IsAbs(path)");

/// Join two paths: `left / right`.
[[infix_operator]]
std::string `/`(std::string left, std::string right) =>
    std::fs::path::join(left, right);
