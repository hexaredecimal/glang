import std.prelude;
import std.string;
import std.option;
import std.result;
import std.low;
import std.any;
import std.fs.path;
import std.algo.sort;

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

/// Read the entire contents of a file as a UTF-8 string.
std::Result<std::string> std::fs::file::read_file(std::string path) {
    auto response = std::low::asm<std::fs::file::ReadResponse>(
        "func() std__fs__file__ReadResponse { data, err := os.ReadFile(path); if err != nil { return std__fs__file__ReadResponse{error: err.Error()} }; return std__fs__file__ReadResponse{value: string(data)} }()");
    if (!is_empty(response.error)) {
        return std::error<std::string>(response.error);
    }
    return std::ok(response.value);
}

/// Read the entire contents of a file as raw bytes (`uchar[]`).
std::Result<uchar[]> std::fs::file::read_bytes(std::string path) {
    auto response = std::low::asm<std::fs::file::BytesResponse>(
        "func() std__fs__file__BytesResponse { data, err := os.ReadFile(path); if err != nil { return std__fs__file__BytesResponse{error: err.Error()} }; return std__fs__file__BytesResponse{value: data} }()");
    if (!is_empty(response.error)) {
        return std::error<uchar[]>(response.error);
    }
    return std::ok(response.value);
}

/// Create or replace a file with `content`.
std::Result<bool> std::fs::file::write_file(std::string path,
                                             std::string content) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.WriteFile(path, []byte(content), 0644); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Create or replace a file with raw bytes `data`.
std::Result<bool> std::fs::file::write_bytes(std::string path, uchar[] data) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.WriteFile(path, data, 0644); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Append `content` to a file, creating it when necessary.
std::Result<bool> std::fs::file::append_file(std::string path,
                                              std::string content) {
    std::string error = std::low::asm<std::string>(
        "func() string { file, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644); if err != nil { return err.Error() }; _, err = file.Write([]byte(content)); closeErr := file.Close(); if err != nil { return err.Error() }; if closeErr != nil { return closeErr.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Remove a file or empty directory.
std::Result<bool> std::fs::file::remove_file(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Remove(path); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Remove `path` and any children it contains.
std::Result<bool> std::fs::file::remove_all(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.RemoveAll(path); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Create a directory and any missing parent directories.
std::Result<bool> std::fs::file::create_dir(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.MkdirAll(path, 0755); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Rename (move) `old_path` to `new_path`.
std::Result<bool> std::fs::file::rename(std::string old_path, std::string new_path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Rename(old_path, new_path); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Inspect file or directory metadata (following symbolic links).
std::Result<std::fs::file::FileInfo> std::fs::file::stat(std::string path) {
    auto res = std::low::asm<std::fs::file::StatResponse>(
        "func() std__fs__file__StatResponse { info, err := os.Stat(path); if err != nil { return std__fs__file__StatResponse{error: err.Error()} }; return std__fs__file__StatResponse{info: std__fs__file__FileInfo{name: info.Name(), size: info.Size(), mode: uint32(info.Mode()), mod_time_unix: info.ModTime().Unix(), is_dir: info.IsDir()}} }()");
    if (!is_empty(res.error)) {
        return std::error<std::fs::file::FileInfo>(res.error);
    }
    return std::ok(res.info);
}

/// Inspect file or symlink metadata (without following symbolic links).
std::Result<std::fs::file::FileInfo> std::fs::file::lstat(std::string path) {
    auto res = std::low::asm<std::fs::file::StatResponse>(
        "func() std__fs__file__StatResponse { info, err := os.Lstat(path); if err != nil { return std__fs__file__StatResponse{error: err.Error()} }; return std__fs__file__StatResponse{info: std__fs__file__FileInfo{name: info.Name(), size: info.Size(), mode: uint32(info.Mode()), mod_time_unix: info.ModTime().Unix(), is_dir: info.IsDir()}} }()");
    if (!is_empty(res.error)) {
        return std::error<std::fs::file::FileInfo>(res.error);
    }
    return std::ok(res.info);
}

/// Read the entries in directory `path`, sorted by filename.
std::Result<std::fs::file::DirEntry[]> std::fs::file::read_dir(std::string path) {
    auto res = std::low::asm<std::fs::file::DirResponse>(
        "func() std__fs__file__DirResponse { list, err := os.ReadDir(path); if err != nil { return std__fs__file__DirResponse{error: err.Error()} }; out := make([]std__fs__file__DirEntry, 0, len(list)); for _, e := range list { out = append(out, std__fs__file__DirEntry{name: e.Name(), is_dir: e.IsDir()}) }; return std__fs__file__DirResponse{entries: out} }()");
    if (!is_empty(res.error)) {
        return std::error<std::fs::file::DirEntry[]>(res.error);
    }
    return std::ok(res.entries);
}

/// Return the sorted entry names inside directory `path`.
std::Result<std::string[]> std::fs::file::list_dir(std::string path) {
    std::Result<std::fs::file::DirEntry[]> entries = std::fs::file::read_dir(path);
    if (is_error(entries)) {
        return std::error<std::string[]>(unwrap_errorentries));
    }
    std::fs::file::DirEntry[] list = unwrap(entries);
    std::string[] names = [];
    for (int i = 0; i < list.length; i += 1) {
        names = __go_append(names, list[i].name);
    }
    sort_strings(names);
    return std::ok(names);
}

/// Recursively walk `root`, invoking `visit(full_path, entry)` for each entry.
///
/// Traversal stops early if `visit` returns `false`.
std::Result<bool> std::fs::file::walk_dir(std::string root,
                                          bool (*visit)(std::string, std::fs::file::DirEntry)) {
    std::Result<std::fs::file::FileInfo> info_res = std::fs::file::lstat(root);
    if (is_error(info_res)) {
        return std::error<bool>(unwrap_errorinfo_res));
    }
    std::fs::file::FileInfo info = unwrap(info_res);
    std::fs::file::DirEntry root_entry = std::fs::file::DirEntry{name: info.name, is_dir: info.is_dir};
    if (!visit(root, root_entry)) {
        return std::ok(true);
    }
    if (!info.is_dir) {
        return std::ok(true);
    }
    std::Result<std::fs::file::DirEntry[]> dir_res = std::fs::file::read_dir(root);
    if (is_error(dir_res)) {
        return std::error<bool>(unwrap_errordir_res));
    }
    std::fs::file::DirEntry[] entries = unwrap(dir_res);
    for (int i = 0; i < entries.length; i += 1) {
        std::string child_path = std::fs::path::join(root, entries[i].name);
        if (entries[i].is_dir) {
            std::Result<bool> sub = std::fs::file::walk_dir(child_path, visit);
            if (is_error(sub)) {
                return sub;
            }
        } else {
            if (!visit(child_path, entries[i])) {
                return std::ok(true);
            }
        }
    }
    return std::ok(true);
}

/// Classify `path` as missing (`0`), a regular file (`1`), or a directory (`2`).
std::Result<int> std::fs::file::path_kind(std::string path) {
    auto response = std::low::asm<std::fs::file::PathInfoResponse>(
        "func() std__fs__file__PathInfoResponse { info, err := os.Stat(path); if os.IsNotExist(err) { return std__fs__file__PathInfoResponse{} }; if err != nil { return std__fs__file__PathInfoResponse{error: err.Error()} }; if info.IsDir() { return std__fs__file__PathInfoResponse{value: 2} }; return std__fs__file__PathInfoResponse{value: 1} }()");
    if (!is_empty(response.error)) {
        return std::error<int>(response.error);
    }
    return std::ok(response.value);
}

/// Report whether `path` exists.
std::Result<bool> std::fs::file::exists(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> std::ok(info.value != 0)
        case std::Err failure -> std::error<bool>(failure.message)
    };

/// Report whether `path` exists and is a regular file.
std::Result<bool> std::fs::file::is_file(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> std::ok(info.value == 1)
        case std::Err failure -> std::error<bool>(failure.message)
    };

/// Report whether `path` exists and is a directory.
std::Result<bool> std::fs::file::is_dir(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> std::ok(info.value == 2)
        case std::Err failure -> std::error<bool>(failure.message)
    };

/// Read a file and split its contents into lines on `"\n"`.
std::Result<std::string[]> std::fs::file::read_lines(std::string path) {
    std::Result<std::string> response = std::fs::file::read_file(path);
    return switch (response) {
        case std::Ok<std::string> success ->
            std::ok(std::string::split(success.value, "\n"))
        case std::Err failure -> std::error<std::string[]>(failure.message)
    };
}

/// Write `lines` to a file, separating them with `"\n"`.
std::Result<bool> std::fs::file::write_lines(std::string path,
                                              std::string[] lines) =>
    std::fs::file::write_file(path, std::string::join(lines, "\n"));

/// Open an existing file for reading.
std::Result<std::fs::file::File> std::fs::file::File::open(std::string path) {
    auto res = std::low::asm<std::fs::file::OpenResponse>(
        "func() std__fs__file__OpenResponse { f, err := os.Open(path); if err != nil { return std__fs__file__OpenResponse{error: err.Error()} }; return std__fs__file__OpenResponse{raw: f} }()");
    if (!is_empty(res.error)) {
        return std::error<std::fs::file::File>(res.error);
    }
    return std::ok(std::fs::file::File{raw: res.raw, open: true});
}

/// Create or truncate a file for reading and writing.
std::Result<std::fs::file::File> std::fs::file::File::create(std::string path) {
    auto res = std::low::asm<std::fs::file::OpenResponse>(
        "func() std__fs__file__OpenResponse { f, err := os.Create(path); if err != nil { return std__fs__file__OpenResponse{error: err.Error()} }; return std__fs__file__OpenResponse{raw: f} }()");
    if (!is_empty(res.error)) {
        return std::error<std::fs::file::File>(res.error);
    }
    return std::ok(std::fs::file::File{raw: res.raw, open: true});
}

/// Open a file for appending, creating it if it does not exist.
std::Result<std::fs::file::File> std::fs::file::File::open_append(std::string path) {
    auto res = std::low::asm<std::fs::file::OpenResponse>(
        "func() std__fs__file__OpenResponse { f, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644); if err != nil { return std__fs__file__OpenResponse{error: err.Error()} }; return std__fs__file__OpenResponse{raw: f} }()");
    if (!is_empty(res.error)) {
        return std::error<std::fs::file::File>(res.error);
    }
    return std::ok(std::fs::file::File{raw: res.raw, open: true});
}

/// Read up to `max_bytes` from an open file. Returns an empty slice at EOF.
std::Result<uchar[]> read(std::fs::file::File* self, int max_bytes) {
    if (!self.open) {
        return std::error<uchar[]>("fs::file: file is closed");
    }
    if (max_bytes <= 0) {
        uchar[] empty = [];
        return std::ok(empty);
    }
    auto res = std::low::asm<std::fs::file::BytesResponse>(
        "func() std__fs__file__BytesResponse { f, ok := self.raw.(*os.File); if !ok || f == nil { return std__fs__file__BytesResponse{error: \"invalid file handle\"} }; buf := make([]uint8, max_bytes); n, err := f.Read(buf); if n > 0 { return std__fs__file__BytesResponse{value: buf[:n]} }; if err != nil && err.Error() != \"EOF\" { return std__fs__file__BytesResponse{error: err.Error()} }; return std__fs__file__BytesResponse{} }()");
    if (!is_empty(res.error)) {
        return std::error<uchar[]>(res.error);
    }
    return std::ok(res.value);
}

/// Write bytes `data` to an open file, returning the number of bytes written.
std::Result<int> write(std::fs::file::File* self, uchar[] data) {
    if (!self.open) {
        return std::error<int>("fs::file: file is closed");
    }
    auto res = std::low::asm<std::fs::file::IntResponse>(
        "func() std__fs__file__IntResponse { f, ok := self.raw.(*os.File); if !ok || f == nil { return std__fs__file__IntResponse{error: \"invalid file handle\"} }; n, err := f.Write(data); if err != nil { return std__fs__file__IntResponse{error: err.Error()} }; return std__fs__file__IntResponse{value: int32(n)} }()");
    if (!is_empty(res.error)) {
        return std::error<int>(res.error);
    }
    return std::ok(res.value);
}

/// Write string `text` to an open file, returning the number of bytes written.
std::Result<int> write_string(std::fs::file::File* self, std::string text) {
    if (!self.open) {
        return std::error<int>("fs::file: file is closed");
    }
    auto res = std::low::asm<std::fs::file::IntResponse>(
        "func() std__fs__file__IntResponse { f, ok := self.raw.(*os.File); if !ok || f == nil { return std__fs__file__IntResponse{error: \"invalid file handle\"} }; n, err := f.WriteString(text); if err != nil { return std__fs__file__IntResponse{error: err.Error()} }; return std__fs__file__IntResponse{value: int32(n)} }()");
    if (!is_empty(res.error)) {
        return std::error<int>(res.error);
    }
    return std::ok(res.value);
}

/// Seek to `offset` relative to `whence` (`0`: start, `1`: current, `2`: end).
std::Result<long> seek(std::fs::file::File* self, long offset, int whence) {
    if (!self.open) {
        return std::error<long>("fs::file: file is closed");
    }
    auto res = std::low::asm<std::fs::file::LongResponse>(
        "func() std__fs__file__LongResponse { f, ok := self.raw.(*os.File); if !ok || f == nil { return std__fs__file__LongResponse{error: \"invalid file handle\"} }; pos, err := f.Seek(offset, int(whence)); if err != nil { return std__fs__file__LongResponse{error: err.Error()} }; return std__fs__file__LongResponse{value: pos} }()");
    if (!is_empty(res.error)) {
        return std::error<long>(res.error);
    }
    return std::ok(res.value);
}

/// Flush buffered writes to stable storage.
std::Result<bool> sync(std::fs::file::File* self) {
    if (!self.open) {
        return std::error<bool>("fs::file: file is closed");
    }
    std::string error = std::low::asm<std::string>(
        "func() string { f, ok := self.raw.(*os.File); if !ok || f == nil { return \"invalid file handle\" }; if err := f.Sync(); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Close an open file handle.
std::Result<bool> close(std::fs::file::File* self) {
    if (!self.open) {
        return std::ok(true);
    }
    std::string error = std::low::asm<std::string>(
        "func() string { f, ok := self.raw.(*os.File); if !ok || f == nil { return \"\" }; if err := f.Close(); err != nil { return err.Error() }; return \"\" }()");
    self.open = false;
    if (!is_empty(error)) {
        return std::error<bool>(error);
    }
    return std::ok(true);
}

/// Copy the contents of `src` to `dst`, returning the number of bytes copied.
std::Result<long> std::fs::file::copy_file(std::string src, std::string dst) {
    std::Result<std::fs::file::File> in_res = std::fs::file::File::open(src);
    if (is_error(in_res)) {
        return std::error<long>(unwrap_errorin_res));
    }
    std::fs::file::File in_file = unwrap(in_res);
    defer close(&in_file);

    std::Result<std::fs::file::File> out_res = std::fs::file::File::create(dst);
    if (is_error(out_res)) {
        return std::error<long>(unwrap_errorout_res));
    }
    std::fs::file::File out_file = unwrap(out_res);

    long total = 0 as long;
    while (true) {
        std::Result<uchar[]> chunk_res = read(&in_file, 32768);
        if (is_error(chunk_res)) {
            close(&out_file);
            return std::error<long>(unwrap_errorchunk_res));
        }
        uchar[] chunk = unwrap(chunk_res);
        if (chunk.length == 0) {
            break;
        }
        std::Result<int> wr = write(&out_file, chunk);
        if (is_error(wr)) {
            close(&out_file);
            return std::error<long>(unwrap_errorwr));
        }
        total += unwrap(wr) as long;
    }

    std::Result<bool> closed = close(&out_file);
    if (is_error(closed)) {
        return std::error<long>(unwrap_errorclosed));
    }
    return std::ok(total);
}
