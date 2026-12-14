import std.prelude;
import std.any;

/// Low-level cross-platform filesystem operations backed by OS syscalls (`os.*`).
///
/// All fallible operations return `std::Result<T>` instead of panicking.
struct std::fs::file {}

/// Metadata describing a file or directory.
struct std::fs::file::FileInfo {
    std::string name;
    long size;
    uint mode;
    long mod_time_unix;
    bool is_dir;
}

/// A directory entry returned by `read_dir`.
struct std::fs::file::DirEntry {
    std::string name;
    bool is_dir;
}

/// An open operating-system file handle.
struct std::fs::file::File {
    std::any raw;
    bool open;
}

struct std::fs::file::ReadResponse {
    std::string value;
    std::string error;
}

struct std::fs::file::BytesResponse {
    uchar[] value;
    std::string error;
}

struct std::fs::file::PathInfoResponse {
    int value;
    std::string error;
}

struct std::fs::file::StatResponse {
    std::fs::file::FileInfo info;
    std::string error;
}

struct std::fs::file::DirResponse {
    std::fs::file::DirEntry[] entries;
    std::string error;
}

struct std::fs::file::OpenResponse {
    std::any raw;
    std::string error;
}

struct std::fs::file::IntResponse {
    int value;
    std::string error;
}

struct std::fs::file::LongResponse {
    long value;
    std::string error;
}
