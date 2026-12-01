import std.fs.file;
import std.fs.prelude;
import std.result;
import std.memory.rc;
import std.string.string;
import std.string.split;
import std.container.list;

/// Read an entire file directly into a `String` using a `Box<File>` RAII handle
/// and `Box<char>`-backed string storage. Zero manual memory freeing.
Result<String> std::fs::read_to_string(const char* path) {
    auto fileRes = std::file::open_boxed(path, "rb");
    if (fileRes.is_err()) {
        return std::error("std::fs::read_to_string: Failed to open file");
    }
    Box<File> fp = fileRes.unwrap();

    long size = get_size(fp);
    if (size < 0) {
        return std::error("std::fs::read_to_string: Failed to determine file size");
    }

    String text = String::with_capacity(size as int);
    if (size > 0) {
        char* buffer = text.data();
        size_t read_count = fread(buffer, 1, size as size_t, ptr(fp));
        if (read_count != size as size_t) {
            return std::error("std::fs::read_to_string: Failed to read entire file");
        }
        buffer[size as int] = '\0';
        text.length = size as uint;
    }
    return std::ok(text);
}

/// Read an entire file directly into a `List<uchar>` (`Box<uchar>`-backed).
Result<List<uchar>> std::fs::read_bytes(const char* path) {
    auto fileRes = std::file::open_boxed(path, "rb");
    if (fileRes.is_err()) {
        return std::error("std::fs::read_bytes: Failed to open file");
    }
    Box<File> fp = fileRes.unwrap();

    long size = get_size(fp);
    if (size < 0) {
        return std::error("std::fs::read_bytes: Failed to determine file size");
    }

    List<uchar> bytes = List<uchar>::with_capacity(size as int);
    if (size > 0) {
        uchar* dst = bytes.data();
        size_t read_count = fread(dst as void*, 1, size as size_t, ptr(fp));
        if (read_count != size as size_t) {
            return std::error("std::fs::read_bytes: Failed to read entire file");
        }
        bytes.length = size as int;
    }
    return std::ok(bytes);
}

/// Read an entire file split into lines (`List<String>`).
Result<List<String>> std::fs::read_lines(const char* path) {
    auto textRes = std::fs::read_to_string(path);
    if (textRes.is_err()) {
        return std::error("std::fs::read_lines: Failed to read file");
    }
    String text = textRes.unwrap();
    return std::ok(text.lines());
}

Result<String> read_to_string(const char* path) => std::fs::read_to_string(path);
Result<List<uchar>> read_bytes(const char* path) => std::fs::read_bytes(path);
Result<List<String>> read_lines(const char* path) => std::fs::read_lines(path);
