import std.fs.file;
import std.fs.path;

/// Cross-platform filesystem namespace.
///
/// All fallible helpers report failures via `std::Result<T>` rather than panicking.
struct std::fs {}

/// Read the entire contents of a file as a string.
std::Result<std::string> std::fs::read_file(std::string path) =>
    std::fs::file::read_file(path);

/// Read the entire contents of a file as raw bytes.
std::Result<uchar[]> std::fs::read_bytes(std::string path) =>
    std::fs::file::read_bytes(path);

/// Create or replace a file with `content`.
std::Result<bool> std::fs::write_file(std::string path,
                                      std::string content) =>
    std::fs::file::write_file(path, content);

/// Create or replace a file with raw bytes `data`.
std::Result<bool> std::fs::write_bytes(std::string path, uchar[] data) =>
    std::fs::file::write_bytes(path, data);

/// Append `content` to a file, creating the file when it does not exist.
std::Result<bool> std::fs::append_file(std::string path,
                                       std::string content) =>
    std::fs::file::append_file(path, content);

/// Remove a file or empty directory.
std::Result<bool> std::fs::remove_file(std::string path) =>
    std::fs::file::remove_file(path);

/// Remove `path` and any children it contains.
std::Result<bool> std::fs::remove_all(std::string path) =>
    std::fs::file::remove_all(path);

/// Create a directory and any missing parent directories.
std::Result<bool> std::fs::create_dir(std::string path) =>
    std::fs::file::create_dir(path);

/// Rename or move `old_path` to `new_path`.
std::Result<bool> std::fs::rename(std::string old_path, std::string new_path) =>
    std::fs::file::rename(old_path, new_path);

/// Copy `src` to `dst`, returning the number of bytes copied.
std::Result<long> std::fs::copy_file(std::string src, std::string dst) =>
    std::fs::file::copy_file(src, dst);

/// Inspect file or directory metadata.
std::Result<std::fs::file::FileInfo> std::fs::stat(std::string path) =>
    std::fs::file::stat(path);

/// Read entries in directory `path`.
std::Result<std::fs::file::DirEntry[]> std::fs::read_dir(std::string path) =>
    std::fs::file::read_dir(path);

/// Return sorted entry names inside directory `path`.
std::Result<std::string[]> std::fs::list_dir(std::string path) =>
    std::fs::file::list_dir(path);

/// Walk directory tree starting at `root`.
std::Result<bool> std::fs::walk_dir(std::string root,
                                    bool (*visit)(std::string, std::fs::file::DirEntry)) =>
    std::fs::file::walk_dir(root, visit);

/// Report whether `path` exists.
std::Result<bool> std::fs::exists(std::string path) =>
    std::fs::file::exists(path);

/// Report whether `path` exists and is a regular file.
std::Result<bool> std::fs::is_file(std::string path) =>
    std::fs::file::is_file(path);

/// Report whether `path` exists and is a directory.
std::Result<bool> std::fs::is_dir(std::string path) =>
    std::fs::file::is_dir(path);

/// Read a file and split its contents into lines on `"\n"`.
std::Result<std::string[]> std::fs::read_lines(std::string path) =>
    std::fs::file::read_lines(path);

/// Write `lines` to a file, separating them with `"\n"`.
std::Result<bool> std::fs::write_lines(std::string path,
                                       std::string[] lines) =>
    std::fs::file::write_lines(path, lines);

/// Open an existing file for reading.
std::Result<std::fs::file::File> std::fs::open(std::string path) =>
    std::fs::file::File::open(path);

/// Create or truncate a file for writing.
std::Result<std::fs::file::File> std::fs::create(std::string path) =>
    std::fs::file::File::create(path);
