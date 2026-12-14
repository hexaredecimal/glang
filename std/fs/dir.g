import std.prelude;
import std.string;
import std.result;
import std.low;
import std.container.list;
import std.fs.path;
import std.fs.types;
import std.algo.sort;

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
        return std::error<std::string[]>(unwrap_error(entries));
    }
    std::fs::file::DirEntry[] list = unwrap(entries);
    std::List<std::string> names = std::List<std::string>::new();
    for (int i = 0; i < list.length; i += 1) {
        push(&names, list[i].name);
    }
    std::string[] slice = as_slice(&names);
    sort_strings(slice);
    return std::ok(slice);
}

/// Recursively walk `root`, invoking `visit(full_path, entry)` for each entry.
///
/// Traversal stops early if `visit` returns `false`.
std::Result<bool> std::fs::file::walk_dir(std::string root,
                                          bool (*visit)(std::string, std::fs::file::DirEntry)) {
    std::Result<std::fs::file::FileInfo> info_res = std::fs::file::lstat(root);
    if (is_error(info_res)) {
        return std::error<bool>(unwrap_error(info_res));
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
        return std::error<bool>(unwrap_error(dir_res));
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
