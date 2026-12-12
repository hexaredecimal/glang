import std.prelude;
import std.string;
import std.low;

struct std::fs::path {}

std::string std::fs::path::clean(std::string path) =>
    std::low::asm<std::string>("filepath.Clean(path)");

std::string std::fs::path::join(std::string left, std::string right) =>
    std::low::asm<std::string>("filepath.Join(left, right)");

std::string std::fs::path::file_name(std::string path) =>
    std::low::asm<std::string>("filepath.Base(path)");

std::string std::fs::path::parent(std::string path) =>
    std::low::asm<std::string>("filepath.Dir(path)");

std::string std::fs::path::extension(std::string path) =>
    std::low::asm<std::string>("filepath.Ext(path)");

bool std::fs::path::is_absolute(std::string path) =>
    std::low::asm<bool>("filepath.IsAbs(path)");

[[infix_operator]]
std::string `/`(std::string left, std::string right) =>
    std::fs::path::join(left, right);
