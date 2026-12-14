import std.prelude;
import std.string;
import std.result;
import std.low;
import std.fs.types;
import std.fs.dir;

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
        return std::error<long>(unwrap_error(in_res));
    }
    std::fs::file::File in_file = unwrap(in_res);
    defer close(&in_file);

    std::Result<std::fs::file::File> out_res = std::fs::file::File::create(dst);
    if (is_error(out_res)) {
        return std::error<long>(unwrap_error(out_res));
    }
    std::fs::file::File out_file = unwrap(out_res);

    long total = 0 as long;
    while (true) {
        std::Result<uchar[]> chunk_res = read(&in_file, 32768);
        if (is_error(chunk_res)) {
            close(&out_file);
            return std::error<long>(unwrap_error(chunk_res));
        }
        uchar[] chunk = unwrap(chunk_res);
        if (chunk.length == 0) {
            break;
        }
        std::Result<int> wr = write(&out_file, chunk);
        if (is_error(wr)) {
            close(&out_file);
            return std::error<long>(unwrap_error(wr));
        }
        total += unwrap(wr) as long;
    }

    std::Result<bool> closed = close(&out_file);
    if (is_error(closed)) {
        return std::error<long>(unwrap_error(closed));
    }
    return std::ok(total);
}
