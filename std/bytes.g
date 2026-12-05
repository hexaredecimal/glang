import std.prelude;
import std.container.list;
import std.memory.rc;
import std.memory.c.mem;
import std.string.string;
import std.string.len;
import std.encoding.hex;
import std.encoding.base64;
import std.option;
import std.result;

struct std::bytes {}

/// A growable, Box-managed byte buffer with cursor reading and binary encoding
/// helpers. Backing storage is owned by `List<uchar>` (`Ref<uchar>`), so memory
/// is freed automatically when the last handle drops.
struct ByteBuffer {
    List<uchar> data;
    int read_pos;
}

ByteBuffer ByteBuffer::new() => ByteBuffer{List<uchar>::new(), 0};

ByteBuffer ByteBuffer::with_capacity(int capacity) =>
    ByteBuffer{List<uchar>::with_capacity(capacity), 0};

ByteBuffer ByteBuffer::from_bytes(List<uchar> bytes) =>
    ByteBuffer{bytes.clone(), 0};

ByteBuffer ByteBuffer::from_raw(const uchar* ptr, int count) {
    ByteBuffer buf = ByteBuffer::with_capacity(count);
    if (ptr != nullptr && count > 0) {
        std::memory::memcpy(buf.data.data(), ptr, count as size_t);
        buf.data.length = count;
    }
    return buf;
}

ByteBuffer ByteBuffer::from_string(const char* text) {
    if (text == nullptr) {
        return ByteBuffer::new();
    }
    int len = text.length() as int;
    return ByteBuffer::from_raw(text as const uchar*, len);
}

ByteBuffer ByteBuffer::from_string(String text) =>
    ByteBuffer::from_raw(text.c_str() as const uchar*, text.size());

int ByteBuffer::len(ByteBuffer* self) {
    if (self == nullptr) {
        return 0;
    }
    return self.data.length;
}

int ByteBuffer::remaining(ByteBuffer* self) {
    if (self == nullptr || self.read_pos >= self.data.length) {
        return 0;
    }
    return self.data.length - self.read_pos;
}

bool ByteBuffer::is_empty(ByteBuffer* self) => ByteBuffer::len(self) == 0;

void ByteBuffer::clear(ByteBuffer* self) {
    if (self == nullptr) {
        return;
    }
    self.data.clear();
    self.read_pos = 0;
}

void ByteBuffer::rewind(ByteBuffer* self) {
    if (self != nullptr) {
        self.read_pos = 0;
    }
}

void ByteBuffer::reserve(ByteBuffer* self, int capacity) {
    if (self != nullptr) {
        self.data.reserve(capacity);
    }
}

ByteBuffer ByteBuffer::clone(ByteBuffer* self) {
    if (self == nullptr) {
        return ByteBuffer::new();
    }
    return ByteBuffer{self.data.clone(), self.read_pos};
}

void ByteBuffer::push_u8(ByteBuffer* self, uchar value) {
    if (self != nullptr) {
        self.data.push_back(value);
    }
}

void ByteBuffer::push_u16_be(ByteBuffer* self, ushort value) {
    if (self == nullptr) {
        return;
    }
    int v = value as int;
    self.data.push_back(((v >> 8) & 255) as uchar);
    self.data.push_back((v & 255) as uchar);
}

void ByteBuffer::push_u16_le(ByteBuffer* self, ushort value) {
    if (self == nullptr) {
        return;
    }
    int v = value as int;
    self.data.push_back((v & 255) as uchar);
    self.data.push_back(((v >> 8) & 255) as uchar);
}

void ByteBuffer::push_u32_be(ByteBuffer* self, uint value) {
    if (self == nullptr) {
        return;
    }
    self.data.push_back(((value >> 24) & (255 as uint)) as uchar);
    self.data.push_back(((value >> 16) & (255 as uint)) as uchar);
    self.data.push_back(((value >> 8) & (255 as uint)) as uchar);
    self.data.push_back((value & (255 as uint)) as uchar);
}

void ByteBuffer::push_u32_le(ByteBuffer* self, uint value) {
    if (self == nullptr) {
        return;
    }
    self.data.push_back((value & (255 as uint)) as uchar);
    self.data.push_back(((value >> 8) & (255 as uint)) as uchar);
    self.data.push_back(((value >> 16) & (255 as uint)) as uchar);
    self.data.push_back(((value >> 24) & (255 as uint)) as uchar);
}

void ByteBuffer::push_u64_be(ByteBuffer* self, ulong value) {
    if (self == nullptr) {
        return;
    }
    for (int shift = 56; shift >= 0; shift = shift - 8) {
        self.data.push_back(((value >> shift) & (255 as ulong)) as uchar);
    }
}

void ByteBuffer::push_bytes(ByteBuffer* self, const uchar* ptr, int count) {
    if (self == nullptr || ptr == nullptr || count <= 0) {
        return;
    }
    int oldLen = self.data.length;
    self.data.reserve(oldLen + count);
    std::memory::memcpy(self.data.data() + oldLen, ptr, count as size_t);
    self.data.length = oldLen + count;
}

void ByteBuffer::push_bytes(ByteBuffer* self, List<uchar> bytes) {
    if (bytes.length > 0) {
        ByteBuffer::push_bytes(self, bytes.data(), bytes.length);
    }
}

void ByteBuffer::push_string(ByteBuffer* self, const char* text) {
    if (text == nullptr) {
        return;
    }
    ByteBuffer::push_bytes(self, text as const uchar*, text.length() as int);
}

void ByteBuffer::push_string(ByteBuffer* self, String text) {
    ByteBuffer::push_bytes(self, text.c_str() as const uchar*, text.size());
}

std::Option<uchar> ByteBuffer::read_u8(ByteBuffer* self) {
    if (self == nullptr || self.read_pos >= self.data.length) {
        return std::none();
    }
    uchar val = self.data[self.read_pos];
    self.read_pos = self.read_pos + 1;
    return std::some(val);
}

std::Option<ushort> ByteBuffer::read_u16_be(ByteBuffer* self) {
    if (self == nullptr || self.read_pos + 2 > self.data.length) {
        return std::none();
    }
    int b0 = self.data[self.read_pos] as int;
    int b1 = self.data[self.read_pos + 1] as int;
    self.read_pos = self.read_pos + 2;
    return std::some(((b0 << 8) | b1) as ushort);
}

std::Option<uint> ByteBuffer::read_u32_be(ByteBuffer* self) {
    if (self == nullptr || self.read_pos + 4 > self.data.length) {
        return std::none();
    }
    uint b0 = self.data[self.read_pos] as uint;
    uint b1 = self.data[self.read_pos + 1] as uint;
    uint b2 = self.data[self.read_pos + 2] as uint;
    uint b3 = self.data[self.read_pos + 3] as uint;
    self.read_pos = self.read_pos + 4;
    return std::some((b0 << 24) | (b1 << 16) | (b2 << 8) | b3);
}

String ByteBuffer::to_hex(ByteBuffer* self) {
    if (self == nullptr || self.data.length == 0) {
        return String::new();
    }
    return std::encoding::hex_encode_bytes(self.data.data(), self.data.length);
}

String ByteBuffer::to_base64(ByteBuffer* self) {
    if (self == nullptr || self.data.length == 0) {
        return String::new();
    }
    return std::encoding::base64_encode_bytes(self.data.data(), self.data.length);
}

String ByteBuffer::to_string(ByteBuffer* self) {
    if (self == nullptr || self.data.length == 0) {
        return String::new();
    }
    int count = self.data.length;
    String result = String::with_capacity(count);
    char* dst = result.data();
    std::memory::memcpy(dst, self.data.data(), count as size_t);
    dst[count] = '\0';
    result.length = count as uint;
    return result;
}

Result<ByteBuffer> ByteBuffer::from_hex(const char* hex) {
    auto res = std::encoding::hex_decode_bytes(hex);
    if (res.is_err()) {
        return std::error(res.unwrap_err());
    }
    return std::ok(ByteBuffer{res.unwrap(), 0});
}

Result<ByteBuffer> ByteBuffer::from_base64(const char* b64) {
    auto res = std::encoding::base64_decode_bytes(b64);
    if (res.is_err()) {
        return std::error(res.unwrap_err());
    }
    return std::ok(ByteBuffer{res.unwrap(), 0});
}
