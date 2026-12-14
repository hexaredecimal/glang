import std.prelude;
import std.option;
import std.result;
import std.binary;
import std.string;
import std.fs.file;

/// Pure Glang buffered reader and writer modeled on Go's `bufio` and Rust's `std::io::BufReader` / `BufWriter`.
struct std::io::bufio {}

/// A buffered reader over an open `std::fs::file::File` or an in-memory byte slice.
struct std::io::BufReader {
    std::fs::file::File file;
    bool has_file;
    uchar[] buf;
    int pos;
    int cap_size;
    bool eof;
}

/// Create a `BufReader` wrapping an open `File` with the default 4 KiB buffer.
std::io::BufReader std::io::BufReader::new(std::fs::file::File file) =>
    std::io::BufReader{file: file, has_file: true, buf: [], pos: 0, cap_size: 4096, eof: false};

/// Create a `BufReader` wrapping an open `File` with custom buffer size `buf_size`.
std::io::BufReader std::io::BufReader::with_capacity(std::fs::file::File file, int buf_size) {
    int sz = buf_size;
    if (sz < 64) {
        sz = 64;
    }
    return std::io::BufReader{file: file, has_file: true, buf: [], pos: 0, cap_size: sz, eof: false};
}

/// Create an in-memory `BufReader` over a string.
std::io::BufReader std::io::BufReader::from_string(std::string text) =>
    std::io::BufReader{
        file: std::fs::file::File{open: false},
        has_file: false,
        buf: std::binary::to_bytes(text),
        pos: 0,
        cap_size: 4096,
        eof: true
    };

/// Create an in-memory `BufReader` over a byte slice.
std::io::BufReader std::io::BufReader::from_bytes(uchar[] data) =>
    std::io::BufReader{
        file: std::fs::file::File{open: false},
        has_file: false,
        buf: std::binary::clone(data),
        pos: 0,
        cap_size: 4096,
        eof: true
    };

std::Result<bool> fill_reader(std::io::BufReader* self) {
    if (self.pos < self.buf.length) {
        return ok(true);
    }
    self.buf = [];
    self.pos = 0;
    if (!self.has_file || self.eof) {
        self.eof = true;
        return ok(false);
    }
    std::Result<uchar[]> chunk_res = read(&self.file, self.cap_size);
    if (is_error(chunk_res)) {
        return err<bool>(unwrap_errorchunk_res));
    }
    uchar[] chunk = unwrap(chunk_res);
    if (chunk.length == 0) {
        self.eof = true;
        return ok(false);
    }
    self.buf = chunk;
    return ok(true);
}

/// Read a single byte, returning `Ok(None)` at EOF.
std::Result<std::Option<uchar>> read_byte(std::io::BufReader* self) {
    std::Result<bool> has_data = fill_reader(self);
    if (is_error(has_data)) {
        return err<std::Option<uchar>>(unwrap_errorhas_data));
    }
    if (!unwrap(has_data)) {
        return ok(none<uchar>());
    }
    uchar b = self.buf[self.pos];
    self.pos += 1;
    return ok(some(b));
}

/// Read up to and including `delim`, returning `Ok(None)` when at EOF with no bytes read.
std::Result<std::Option<std::string>> read_until(std::io::BufReader* self, uchar delim) {
    uchar[] out = [];
    while (true) {
        std::Result<bool> has_data = fill_reader(self);
        if (is_error(has_data)) {
            return err<std::Option<std::string>>(unwrap_errorhas_data));
        }
        if (!unwrap(has_data)) {
            break;
        }
        int found = -1;
        for (int i = self.pos; i < self.buf.length; i += 1) {
            if (self.buf[i] == delim) {
                found = i;
                break;
            }
        }
        if (found >= 0) {
            for (int i = self.pos; i <= found; i += 1) {
                out = __go_append(out, self.buf[i]);
            }
            self.pos = found + 1;
            return ok(some(std::binary::from_bytes(out)));
        }
        for (int i = self.pos; i < self.buf.length; i += 1) {
            out = __go_append(out, self.buf[i]);
        }
        self.pos = self.buf.length;
    }
    if (out.length == 0) {
        return ok(none<std::string>());
    }
    return ok(some(std::binary::from_bytes(out)));
}

/// Read the next line (stripping trailing `\n` and `\r\n`), returning `Ok(None)` at EOF.
std::Result<std::Option<std::string>> read_line(std::io::BufReader* self) {
    std::Result<std::Option<std::string>> raw_res = read_until(self, 10 as uchar);
    if (is_error(raw_res)) {
        return raw_res;
    }
    std::Option<std::string> opt = unwrap(raw_res);
    if (is_none(opt)) {
        return ok(none<std::string>());
    }
    std::string line = unwrap_option(opt);
    if (line.length > 0 && (line[line.length - 1] as int) == 10) {
        line = line[0..line.length - 1];
    }
    if (line.length > 0 && (line[line.length - 1] as int) == 13) {
        line = line[0..line.length - 1];
    }
    return ok(some(line));
}

/// Read all remaining bytes into a `std::string`.
std::Result<std::string> read_to_string(std::io::BufReader* self) {
    uchar[] out = [];
    while (true) {
        std::Result<bool> has_data = fill_reader(self);
        if (is_error(has_data)) {
            return err<std::string>(unwrap_errorhas_data));
        }
        if (!unwrap(has_data)) {
            break;
        }
        for (int i = self.pos; i < self.buf.length; i += 1) {
            out = __go_append(out, self.buf[i]);
        }
        self.pos = self.buf.length;
    }
    return ok(std::binary::from_bytes(out));
}

/// Read all remaining lines into a string slice.
std::Result<std::string[]> read_all_lines(std::io::BufReader* self) {
    std::string[] out = [];
    while (true) {
        std::Result<std::Option<std::string>> line_res = read_line(self);
        if (is_error(line_res)) {
            return err<std::string[]>(unwrap_errorline_res));
        }
        std::Option<std::string> line_opt = unwrap(line_res);
        if (is_none(line_opt)) {
            break;
        }
        out = __go_append(out, unwrap_option(line_opt));
    }
    return ok(out);
}

/// A buffered writer wrapping an open `std::fs::file::File`.
struct std::io::BufWriter {
    std::fs::file::File file;
    uchar[] buf;
    int cap_size;
}

/// Create a `BufWriter` wrapping an open `File` with the default 4 KiB buffer.
std::io::BufWriter std::io::BufWriter::new(std::fs::file::File file) =>
    std::io::BufWriter{file: file, buf: [], cap_size: 4096};

/// Create a `BufWriter` with custom flush threshold `buf_size`.
std::io::BufWriter std::io::BufWriter::with_capacity(std::fs::file::File file, int buf_size) {
    int sz = buf_size;
    if (sz < 64) {
        sz = 64;
    }
    return std::io::BufWriter{file: file, buf: [], cap_size: sz};
}

/// Flush all buffered bytes to the underlying file.
std::Result<bool> flush(std::io::BufWriter* self) {
    if (self.buf.length == 0) {
        return ok(true);
    }
    std::Result<int> wr = write(&self.file, self.buf);
    if (is_error(wr)) {
        return err<bool>(unwrap_errorwr));
    }
    self.buf = [];
    return ok(true);
}

/// Write a single byte to the buffered writer.
std::Result<bool> write_byte(std::io::BufWriter* self, uchar b) {
    if (self.buf.length >= self.cap_size) {
        std::Result<bool> fl = flush(self);
        if (is_error(fl)) {
            return fl;
        }
    }
    self.buf = __go_append(self.buf, b);
    return ok(true);
}

/// Write a byte slice `data` to the buffered writer.
std::Result<int> write_bytes(std::io::BufWriter* self, uchar[] data) {
    if (data.length >= self.cap_size) {
        std::Result<bool> fl = flush(self);
        if (is_error(fl)) {
            return err<int>(unwrap_errorfl));
        }
        return write(&self.file, data);
    }
    if (self.buf.length + data.length > self.cap_size) {
        std::Result<bool> fl = flush(self);
        if (is_error(fl)) {
            return err<int>(unwrap_errorfl));
        }
    }
    for (int i = 0; i < data.length; i += 1) {
        self.buf = __go_append(self.buf, data[i]);
    }
    return ok(data.length);
}

/// Write string `text` to the buffered writer.
std::Result<int> write_string(std::io::BufWriter* self, std::string text) =>
    write_bytes(self, std::binary::to_bytes(text));

/// Write `text` followed by `"\n"` to the buffered writer.
std::Result<int> write_line(std::io::BufWriter* self, std::string text) =>
    write_string(self, text + "\n");
