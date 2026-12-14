import std.prelude;
import std.result;
import std.container.list;
import std.binary;
import std.string;
import std.fs.file;

/// A buffered writer wrapping an open `std::fs::file::File`.
struct std::io::BufWriter {
    std::fs::file::File file;
    std::List<uchar> buf;
    int cap_size;
}

/// Create a `BufWriter` wrapping an open `File` with the default 4 KiB buffer.
std::io::BufWriter std::io::BufWriter::new(std::fs::file::File file) =>
    std::io::BufWriter{file: file, buf: std::List<uchar>::new(), cap_size: 4096};

/// Create a `BufWriter` with custom flush threshold `buf_size`.
std::io::BufWriter std::io::BufWriter::with_capacity(std::fs::file::File file, int buf_size) {
    int sz = buf_size;
    if (sz < 64) {
        sz = 64;
    }
    return std::io::BufWriter{file: file, buf: std::List<uchar>::new(), cap_size: sz};
}

/// Flush all buffered bytes to the underlying file.
std::Result<bool> flush(std::io::BufWriter* self) {
    if (is_empty(&self.buf)) {
        return ok(true);
    }
    std::Result<int> wr = write(&self.file, as_slice(&self.buf));
    if (is_error(wr)) {
        return err<bool>(unwrap_error(wr));
    }
    clear(&self.buf);
    return ok(true);
}

/// Write a single byte to the buffered writer.
std::Result<bool> write_byte(std::io::BufWriter* self, uchar b) {
    if (length(&self.buf) >= self.cap_size) {
        std::Result<bool> fl = flush(self);
        if (is_error(fl)) {
            return fl;
        }
    }
    push(&self.buf, b);
    return ok(true);
}

/// Write a byte slice view `data` to the buffered writer.
std::Result<int> write_bytes(std::io::BufWriter* self, uchar[] data) {
    if (data.length >= self.cap_size) {
        std::Result<bool> fl = flush(self);
        if (is_error(fl)) {
            return err<int>(unwrap_error(fl));
        }
        return write(&self.file, data);
    }
    if (length(&self.buf) + data.length > self.cap_size) {
        std::Result<bool> fl = flush(self);
        if (is_error(fl)) {
            return err<int>(unwrap_error(fl));
        }
    }
    extend(&self.buf, data);
    return ok(data.length);
}

/// Write string `text` to the buffered writer.
std::Result<int> write_string(std::io::BufWriter* self, std::string text) =>
    write_bytes(self, std::binary::to_bytes(text));

/// Write `text` followed by `"\n"` to the buffered writer.
std::Result<int> write_line(std::io::BufWriter* self, std::string text) =>
    write_string(self, text + "\n");
