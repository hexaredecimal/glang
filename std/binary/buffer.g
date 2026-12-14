import std.prelude;
import std.option;
import std.container.list;
import std.unicode.utf8;
import std.binary.core;

/// A variable-sized buffer of bytes with `read` and `write` methods modeled on Go's `bytes.Buffer`.
struct std::binary::Buffer {
    std::List<uchar> buf;
    int off;
}

/// Create an empty `Buffer`.
std::binary::Buffer std::binary::Buffer::new() =>
    std::binary::Buffer{buf: std::List<uchar>::new(), off: 0};

/// Create a `Buffer` initialized with `data`.
std::binary::Buffer std::binary::Buffer::from_bytes(uchar[] data) =>
    std::binary::Buffer{buf: std::List<uchar>::from_slice(data), off: 0};

/// Create a `Buffer` initialized with the bytes of `text`.
std::binary::Buffer std::binary::Buffer::from_string(std::string text) =>
    std::binary::Buffer{buf: std::List<uchar>::from_slice(std::binary::to_bytes(text)), off: 0};

/// Return the number of unread bytes in the buffer.
int len(const std::binary::Buffer* self) =>
    length(&self.buf) - self.off;

/// Report whether the unread portion of the buffer is empty.
bool is_empty(const std::binary::Buffer* self) =>
    len(self) == 0;

/// Return a slice view of the unread bytes in the buffer.
uchar[] bytes(const std::binary::Buffer* self) =>
    self.buf.items[self.off..length(&self.buf)];

/// Return the unread portion of the buffer as a `std::string`.
std::string to_string(const std::binary::Buffer* self) =>
    std::binary::from_bytes(bytes(self));

/// Discard all bytes from the buffer.
void reset(std::binary::Buffer* self) {
    clear(&self.buf);
    self.off = 0;
}

/// Discard all but the first `n` unread bytes from the buffer.
void truncate(std::binary::Buffer* self, int n) {
    if (n <= 0) {
        reset(self);
        return;
    }
    if (n < len(self)) {
        truncate(&self.buf, self.off + n);
    }
}

void compact_if_empty(std::binary::Buffer* self) {
    int total = length(&self.buf);
    if (self.off >= total) {
        clear(&self.buf);
        self.off = 0;
    } else if (self.off > 64 && self.off * 2 >= total) {
        self.buf = std::List<uchar>::from_slice(self.buf.items[self.off..total]);
        self.off = 0;
    }
}

/// Append a single byte `c` to the buffer.
void write_byte(std::binary::Buffer* self, uchar c) {
    compact_if_empty(self);
    push(&self.buf, c);
}

/// Append the bytes of `p` to the buffer and return `p.length`.
int write(std::binary::Buffer* self, uchar[] p) {
    compact_if_empty(self);
    extend(&self.buf, p);
    return p.length;
}

/// Append the bytes of `s` to the buffer and return `s.length`.
int write_string(std::binary::Buffer* self, std::string s) {
    compact_if_empty(self);
    for (int i = 0; i < s.length; i += 1) {
        push(&self.buf, s[i]);
    }
    return s.length;
}

/// Append the UTF-8 encoding of `r` to the buffer and return the number of bytes written.
int write_rune(std::binary::Buffer* self, char r) {
    compact_if_empty(self);
    int prev = length(&self.buf);
    std::unicode::utf8::append_rune(&self.buf, r);
    return length(&self.buf) - prev;
}

/// Read and return the next byte from the buffer, or `None` at EOF.
std::Option<uchar> read_byte(std::binary::Buffer* self) {
    if (is_empty(self)) {
        reset(self);
        return none<uchar>();
    }
    uchar c = self.buf.items[self.off];
    self.off += 1;
    return some(c);
}

/// Read and decode the next UTF-8 rune from the buffer, or `None` at EOF.
std::Option<(char, int)> read_rune(std::binary::Buffer* self) {
    if (is_empty(self)) {
        reset(self);
        return none<(char, int)>();
    }
    auto d = std::unicode::utf8::decode_rune(self.buf.items[self.off..length(&self.buf)]);
    self.off += d.1;
    return some(d);
}

/// Read the next `n` bytes (or all remaining bytes if fewer than `n` remain).
uchar[] next(std::binary::Buffer* self, int n) {
    if (n <= 0 || is_empty(self)) {
        uchar[] empty = [];
        return empty;
    }
    int avail = len(self);
    int m = n;
    if (m > avail) {
        m = avail;
    }
    uchar[] data = std::binary::clone(self.buf.items[self.off..self.off + m]);
    self.off += m;
    if (is_empty(self)) {
        reset(self);
    }
    return data;
}
