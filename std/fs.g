import std.fs.file;
import std.fs.path;

struct std::fs {}

std::Result<std::string> std::fs::read_file(std::string path) =>
    std::fs::file::read_file(path);

std::Result<bool> std::fs::write_file(std::string path,
                                      std::string content) =>
    std::fs::file::write_file(path, content);

std::Result<bool> std::fs::append_file(std::string path,
                                       std::string content) =>
    std::fs::file::append_file(path, content);

std::Result<bool> std::fs::remove_file(std::string path) =>
    std::fs::file::remove_file(path);

std::Result<bool> std::fs::create_dir(std::string path) =>
    std::fs::file::create_dir(path);

std::Result<bool> std::fs::exists(std::string path) =>
    std::fs::file::exists(path);

std::Result<bool> std::fs::is_file(std::string path) =>
    std::fs::file::is_file(path);

std::Result<bool> std::fs::is_dir(std::string path) =>
    std::fs::file::is_dir(path);

std::Result<std::string[]> std::fs::read_lines(std::string path) =>
    std::fs::file::read_lines(path);

std::Result<bool> std::fs::write_lines(std::string path,
                                       std::string[] lines) =>
    std::fs::file::write_lines(path, lines);
