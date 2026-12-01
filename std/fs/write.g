import std.fs.file;
import std.fs.prelude;
import std.string.len;
import std.string.string;
import std.container.list;
import std.memory.rc;
import std.result;

[[extern, c_abi]]
int remove(const char* path);

[[extern, c_abi]]
int rename(const char* old_path, const char* new_path);

Result<bool> std::fs::write_bytes(const char* path, const void* data, size_t count) {
    auto fileRes = std::file::open_boxed(path, "wb");
    if (fileRes.is_err()) {
        return std::error("std::fs::write_bytes: Failed to open file");
    }
    Box<File> file = fileRes.unwrap();
    if (count == 0) {
        return std::ok(true);
    }
    size_t written = fwrite(data, 1, count, ptr(file));
    if (written != count) {
        return std::error("std::fs::write_bytes: Failed to write entire file");
    }
    return std::ok(true);
}

Result<bool> std::fs::write_bytes(const char* path, List<uchar> bytes) {
    if (bytes.length == 0) {
        return std::fs::write_bytes(path, nullptr, 0);
    }
    return std::fs::write_bytes(path, bytes.data() as const void*, bytes.length as size_t);
}

Result<bool> std::fs::write_string(const char* path, const char* text) {
    if (text == nullptr) {
        return std::fs::write_bytes(path, nullptr, 0);
    }
    return std::fs::write_bytes(path, text as const void*, text.length());
}

Result<bool> std::fs::write_string(const char* path, String text) {
    return std::fs::write_bytes(path, text.c_str() as const void*, text.size() as size_t);
}

Result<bool> std::fs::append_string(const char* path, const char* text) {
    auto fileRes = std::file::open_boxed(path, "ab");
    if (fileRes.is_err()) {
        return std::error("std::fs::append_string: Failed to open file");
    }
    Box<File> file = fileRes.unwrap();
    if (text == nullptr) {
        return std::ok(true);
    }
    size_t length = text.length();
    if (length == 0) {
        return std::ok(true);
    }
    size_t written = fwrite(text, 1, length, ptr(file));
    if (written != length) {
        return std::error("std::fs::append_string: Failed to write entire file");
    }
    return std::ok(true);
}

Result<bool> std::fs::append_string(const char* path, String text) {
    return std::fs::append_string(path, text.c_str());
}

Result<bool> std::fs::remove_file(const char* path) {
    if (path == nullptr) {
        return std::error("std::fs::remove_file: Path is null");
    }
    if (remove(path) != 0) {
        return std::error("std::fs::remove_file: Failed to remove file");
    }
    return std::ok(true);
}

Result<bool> std::fs::rename_file(const char* old_path, const char* new_path) {
    if (old_path == nullptr || new_path == nullptr) {
        return std::error("std::fs::rename_file: Path is null");
    }
    if (rename(old_path, new_path) != 0) {
        return std::error("std::fs::rename_file: Failed to rename file");
    }
    return std::ok(true);
}

Result<bool> std::fs::copy_file(const char* src_path, const char* dst_path) {
    auto srcRes = std::file::open_boxed(src_path, "rb");
    if (srcRes.is_err()) {
        return std::error("std::fs::copy_file: Failed to open source file");
    }
    auto dstRes = std::file::open_boxed(dst_path, "wb");
    if (dstRes.is_err()) {
        return std::error("std::fs::copy_file: Failed to open destination file");
    }
    Box<File> src = srcRes.unwrap();
    Box<File> dst = dstRes.unwrap();
    Box<uchar> chunk = Box<uchar>::array(65536);
    uchar* buf = ptr(chunk);
    while (true) {
        size_t n = fread(buf, 1, 65536, ptr(src));
        if (n == 0) {
            break;
        }
        size_t w = fwrite(buf, 1, n, ptr(dst));
        if (w != n) {
            return std::error("std::fs::copy_file: Failed to write destination");
        }
    }
    return std::ok(true);
}

Result<bool> write_string(const char* path, const char* text) => std::fs::write_string(path, text);
Result<bool> write_string(const char* path, String text) => std::fs::write_string(path, text);
Result<bool> append_string(const char* path, const char* text) => std::fs::append_string(path, text);
Result<bool> append_string(const char* path, String text) => std::fs::append_string(path, text);
Result<bool> write_bytes(const char* path, const void* data, size_t count) => std::fs::write_bytes(path, data, count);
Result<bool> write_bytes(const char* path, List<uchar> bytes) => std::fs::write_bytes(path, bytes);
Result<bool> remove_file(const char* path) => std::fs::remove_file(path);
Result<bool> rename_file(const char* old_path, const char* new_path) => std::fs::rename_file(old_path, new_path);
Result<bool> copy_file(const char* src_path, const char* dst_path) => std::fs::copy_file(src_path, dst_path);
