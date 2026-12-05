import std.string.len;
import std.memory.rc;
import std.memory.c.mem;

// The small-buffer size. `capacity` counts usable characters and excludes the
// terminating NUL, so a 40-byte inline buffer holds at most 39 characters.
const int std::string::SSO_CAPACITY = 39;

union StringStorage {
    char[40] sso;
    Ref<char> buffer;
}

/// A growable, NUL-terminated UTF-8/byte string with small-string
/// optimization.
///
/// Up to 39 bytes live inline in `storage.sso`. Longer strings switch `storage`
/// to `storage.buffer`, which is reference counted by `Ref<char>`. Both modes
/// share the same 40-byte union slot (`sizeof(String) == 48`). Copies are
/// cheap and use copy-on-write: any operation that mutates a shared heap
/// buffer first detaches it, so value copies never observe each other's writes.
struct String {
    StringStorage storage;
    uint capacity;
    uint length;
}

bool String::is_heap(const String* self) =>
    self != nullptr && self.capacity > (std::string::SSO_CAPACITY as uint);

[[destructor]]
void String::destroy(String* self) {
    if (self != nullptr && String::is_heap(self)) {
        Ref<char>::destroy_at(&self.storage.buffer);
        self.capacity = 0;
        self.length = 0;
    }
}

[[copy_constructor]]
void String::copy_from(String* self, const String* other) {
    if (self == nullptr || other == nullptr) {
        return;
    }
    self.capacity = other.capacity;
    self.length = other.length;
    if (String::is_heap(other)) {
        Ref<char>::placement_init(&self.storage.buffer, other.storage.buffer);
    } else {
        std::memory::memcpy(self.storage.sso, other.storage.sso, 40 as size_t);
    }
}

[[move_constructor]]
void String::move_from(String* self, String* other) {
    if (self == nullptr || other == nullptr) {
        return;
    }
    self.capacity = other.capacity;
    self.length = other.length;
    if (String::is_heap(other)) {
        Ref<char>::placement_move(&self.storage.buffer, &other.storage.buffer);
    } else {
        std::memory::memcpy(self.storage.sso, other.storage.sso, 40 as size_t);
    }
    other.capacity = 0;
    other.length = 0;
    other.storage.sso[0] = '\0';
}

[[eq]]
bool String::eq(const String* self, const String* other) {
    if (self == other) {
        return true;
    }
    if (self == nullptr || other == nullptr) {
        return false;
    }
    if (self.length != other.length) {
        return false;
    }
    if (self.length == 0) {
        return true;
    }
    return std::memory::memcmp(
               String::c_str(self),
               String::c_str(other),
               self.length as size_t) == 0;
}

[[hash]]
size_t String::hash(const String* self) {
    if (self == nullptr) {
        return 0 as size_t;
    }
    const char* bytes = String::c_str(self);
    size_t h = 2166136261 as size_t;
    for (uint i = 0; i < self.length; i = ((i as int) + 1) as uint) {
        h = h ^ ((bytes[i] as uchar) as size_t);
        h = h * (16777619 as size_t);
    }
    return h;
}

/// Create an empty string.
String String::new() {
    String result;
    result.capacity = std::string::SSO_CAPACITY as uint;
    result.length = 0;
    result.storage.sso[0] = '\0';
    return result;
}

/// Create a string with room for at least `capacity` characters.
String String::with_capacity(int capacity) {
    String result = String::new();
    if (capacity > std::string::SSO_CAPACITY) {
        Ref<char>::placement_init(
            &result.storage.buffer,
            Ref<char>::array((capacity as ulong) + 1));
        result.capacity = capacity as uint;
    }
    return result;
}

/// Copy the NUL-terminated text `str` into a new string. A null pointer yields
/// the empty string.
String String::from(const char* str) {
    if (str == nullptr) {
        return String::new();
    }
    return String::from(str, std::string::length(str));
}

/// Copy at most `count` characters of `str` into a new string. A null pointer
/// yields the empty string.
String String::from(const char* str, ulong count) {
    if (str == nullptr) {
        return String::new();
    }
    ulong actual = 0;
    while (actual < count && str[actual] != '\0') {
        actual = actual + 1;
    }
    String result = String::with_capacity(actual as int);
    char* destination = result.data();
    std::memory::memcpy(destination, str, actual);
    destination[actual as int] = '\0';
    result.length = actual as uint;
    return result;
}

/// Number of characters, excluding the terminating NUL.
int String::size(const String* self) => self.length as int;

/// Alias for `size`.
int String::len(const String* self) => self.length as int;

/// True when the string contains no characters.
bool String::is_empty(const String* self) => self.length == 0;

/// NUL-terminated read-only view of the text. The pointer is valid while this
/// string is alive and is invalidated by mutation or growth.
const char* String::c_str(const String* self) {
    if (!String::is_heap(self)) {
        return self.storage.sso;
    }
    return &(*self.storage.buffer);
}

/// Split the heap buffer when more than one `String` shares it, so mutations
/// never leak into value copies.
void String::detach(String* self) {
    if (!String::is_heap(self)) {
        return;
    }
    if (use_count(&self.storage.buffer) <= 1) {
        return;
    }
    Ref<char> copy = Ref<char>::array((self.capacity as ulong) + 1);
    const char* source = &(*self.storage.buffer);
    char* destination = &(*copy);
    std::memory::memcpy(destination, source, self.length as size_t);
    destination[self.length as int] = '\0';
    self.storage.buffer = copy;
}

/// Mutable NUL-terminated view of the text. Detaches a shared buffer first.
char* String::data(String* self) {
    String::detach(self);
    if (!String::is_heap(self)) {
        return self.storage.sso;
    }
    return &(*self.storage.buffer);
}

/// Ensure the string can hold at least `capacity` characters without growing.
void String::reserve(String* self, int capacity) {
    if (capacity <= std::string::SSO_CAPACITY && !String::is_heap(self)) {
        self.capacity = std::string::SSO_CAPACITY as uint;
        if (self.length == 0) {
            self.storage.sso[0] = '\0';
        }
        return;
    }
    if (capacity <= self.capacity as int) {
        return;
    }
    int next = self.capacity as int;
    if (next < 16) {
        next = 16;
    }
    while (next < capacity) {
        if (next > 1073741824) {
            next = capacity;
            break;
        }
        next = next * 2;
    }
    Ref<char> nextStorage = Ref<char>::array((next as ulong) + 1);
    const char* source = String::c_str(self);
    char* destination = &(*nextStorage);
    std::memory::memcpy(destination, source, self.length as size_t);
    destination[self.length as int] = '\0';
    if (String::is_heap(self)) {
        self.storage.buffer = nextStorage;
    } else {
        Ref<char>::placement_init(&self.storage.buffer, nextStorage);
    }
    self.capacity = next as uint;
}

/// Append one character.
void String::push(String* self, char value) {
    if (self.capacity == 0) {
        self.capacity = std::string::SSO_CAPACITY as uint;
        self.storage.sso[0] = '\0';
    }
    if (self.length >= self.capacity) {
        int next = 16;
        if (self.capacity > 0) {
            next = (self.capacity as int) * 2;
        }
        String::reserve(self, next);
    }
    char* buffer = String::data(self);
    buffer[self.length as int] = value;
    self.length = ((self.length as int) + 1) as uint;
    buffer[self.length as int] = '\0';
}

/// Append a NUL-terminated string.
void String::push(String* self, const char* value) {
    if (value == nullptr) {
        return;
    }
    String::push(self, value, std::string::length(value));
}

/// Append at most `count` characters of `value`.
void String::push(String* self, const char* value, ulong count) {
    if (value == nullptr || count == 0) {
        return;
    }
    ulong actual = 0;
    while (actual < count && value[actual] != '\0') {
        actual = actual + 1;
    }
    if (actual == 0) {
        return;
    }
    if (self.capacity == 0) {
        self.capacity = std::string::SSO_CAPACITY as uint;
        self.storage.sso[0] = '\0';
    }
    uint required = ((self.length as int) + (actual as int)) as uint;
    if (required > self.capacity) {
        String::reserve(self, required as int);
    }
    char* buffer = String::data(self);
    std::memory::memcpy(buffer + (self.length as int), value, actual as size_t);
    self.length = required;
    buffer[self.length as int] = '\0';
}

/// Append another String.
void String::push(String* self, String value) {
    if (value.length == 0) {
        return;
    }
    String::push(self, value.c_str(), value.length as ulong);
}

/// Alias for `push`.
void String::append(String* self, char value) => String::push(self, value);
void String::append(String* self, const char* value) =>
    String::push(self, value);
void String::append(String* self, const char* value, ulong count) =>
    String::push(self, value, count);
void String::append(String* self, String value) =>
    String::push(self, value);

/// Remove every character while keeping the current capacity.
void String::clear(String* self) {
    if (self.capacity == 0) {
        self.capacity = std::string::SSO_CAPACITY as uint;
    }
    char* buffer = String::data(self);
    self.length = 0;
    buffer[0] = '\0';
}

/// Deep-copy the text into independent storage.
String String::clone(String* self) {
    String result = String::with_capacity(self.length as int);
    char* destination = result.data();
    const char* source = String::c_str(self);
    std::memory::memcpy(destination, source, self.length as size_t);
    destination[self.length as int] = '\0';
    result.length = self.length;
    return result;
}

/// Extract a substring starting at `start` with up to `count` bytes.
String String::substring(String* self, int start, int count) {
    int total = self.length as int;
    if (start < 0) {
        start = 0;
    }
    if (start >= total || count <= 0) {
        return String::new();
    }
    int avail = total - start;
    int take = count;
    if (take > avail) {
        take = avail;
    }
    return String::from(String::c_str(self) + start, take as ulong);
}

/// Repeat this string `count` times into a new `String`.
String String::repeat(String* self, int count) {
    if (count <= 0 || self.length == 0) {
        return String::new();
    }
    int unit = self.length as int;
    String result = String::with_capacity(unit * count);
    const char* src = String::c_str(self);
    for (int i = 0; i < count; i = i + 1) {
        result.push(src, unit as ulong);
    }
    return result;
}

/// True when this string and `other` contain the same bytes.
bool String::equals(String* self, const char* other) {
    if (other == nullptr) {
        return self.length == 0;
    }
    const char* text = String::c_str(self);
    uint index = 0;
    while (index < self.length && other[index] != '\0') {
        if (text[index] != other[index]) {
            return false;
        }
        index = ((index as int) + 1) as uint;
    }
    return index == self.length && other[index] == '\0';
}

/// Lexicographic comparison with `other`: -1, 0, or 1.
int String::compare(String* self, const char* other) {
    const char* text = String::c_str(self);
    if (other == nullptr) {
        if (self.length == 0) {
            return 0;
        }
        return 1;
    }
    uint index = 0;
    while (index < self.length && other[index] != '\0') {
        if (text[index] < other[index]) {
            return -1;
        }
        if (text[index] > other[index]) {
            return 1;
        }
        index = ((index as int) + 1) as uint;
    }
    if (index == self.length && other[index] == '\0') {
        return 0;
    }
    if (index == self.length) {
        return -1;
    }
    return 1;
}

// Namespaced and free-function forms keep every operation available through
// UFCS and through `std::string::...` calls.

const char* std::string::c_str(const String* self) => String::c_str(self);
char* std::string::data(String* self) => String::data(self);

const char* c_str(const String* self) => String::c_str(self);
char* data(String* self) => String::data(self);
int size(const String* self) => String::size(self);
int len(const String* self) => String::len(self);
bool is_empty(const String* self) => String::is_empty(self);
void reserve(String* self, int capacity) => String::reserve(self, capacity);
void push(String* self, char value) => String::push(self, value);
void push(String* self, const char* value) => String::push(self, value);
void push(String* self, const char* value, ulong count) =>
    String::push(self, value, count);
void append(String* self, char value) => String::append(self, value);
void append(String* self, const char* value) => String::append(self, value);
void clear(String* self) => String::clear(self);
String clone(String* self) => String::clone(self);
bool equals(String* self, const char* other) => String::equals(self, other);
int compare(String* self, const char* other) => String::compare(self, other);

StringIterator iter(String* self) {
    if (self == nullptr) {
        StringIterator empty;
        return empty;
    }
    return StringIterator::new(self.c_str(), self.length as int);
}

StringIterator iter(const String* self) {
    if (self == nullptr) {
        StringIterator empty;
        return empty;
    }
    return StringIterator::new(self.c_str(), self.length as int);
}

StringIterator iter(const char* self) {
    if (self == nullptr) {
        StringIterator empty;
        return empty;
    }
    return StringIterator::new(self, std::string::length(self) as int);
}

/// Convert a C string into an independent `String`.
String to_string(const char* str) => String::from(str);
String to_string(const char* str, ulong count) => String::from(str, count);

/// Convert a C string into an independent `String`.
String to_owned(const char* str) => String::from(str);
String to_owned(const char* str, ulong count) => String::from(str, count);

/// Concatenate two strings into a new string.
String concat(String left, String right) {
    String result = String::with_capacity((left.length + right.length) as int);
    result.push(left.c_str());
    result.push(right.c_str());
    return result;
}

/// Concatenate a string and a C string into a new string.
String concat(String left, const char* right) {
    String result = String::with_capacity(
        (left.length + std::string::length(right)) as int);
    result.push(left.c_str());
    result.push(right);
    return result;
}

[[infix_operator]]
String `+`(String left, String right) => concat(left, right);

[[infix_operator]]
String `+`(String left, const char* right) => concat(left, right);

[[infix_operator]]
String `+`(const char* left, String right) =>
    concat(String::from(left), right);


[[infix_operator]]
String `+`(const char* left, const char* right) {
    auto lhs = String::from(left);
    auto rhs = String::from(right);
    return lhs + rhs;
}

[[infix_operator]]
bool `==`(String left, String right) => left.equals(right.c_str());

[[infix_operator]]
bool `==`(String left, const char* right) => left.equals(right);

[[infix_operator]]
bool `==`(const char* left, String right) => right.equals(left);

[[infix_operator]]
bool `!=`(String left, String right) => !left.equals(right.c_str());

[[infix_operator]]
bool `!=`(String left, const char* right) => !left.equals(right);

[[infix_operator]]
bool `!=`(const char* left, String right) => !right.equals(left);

[[index_operator]]
char `[]`(const String* self, int index) {
    if (self == nullptr || index < 0 || index >= (self.length as int)) {
        return '\0';
    }
    return *(String::c_str(self) + index);
}

[[index_operator]]
char `[]`(const String* self, uint index) => (*self)[index as int];

[[index_operator]]
char `[]`(const String* self, long index) {
    if (self == nullptr || index < 0 || index >= (self.length as long)) {
        return '\0';
    }
    return *(String::c_str(self) + index);
}

[[index_operator]]
char `[]`(const String* self, ulong index) {
    if (self == nullptr || index >= (self.length as ulong)) {
        return '\0';
    }
    return *(String::c_str(self) + index);
}

[[index_operator]]
char `[]`(const String* self, size_t index) {
    if (self == nullptr || index >= (self.length as size_t)) {
        return '\0';
    }
    return *(String::c_str(self) + index);
}

[[index_operator]]
void `[]=`(String* self, int index, char value) {
    if (self == nullptr || index < 0 || index >= (self.length as int)) {
        return;
    }
    char* buf = String::data(self);
    *(buf + index) = value;
}

[[index_operator]]
void `[]=`(String* self, uint index, char value) {
    if (self == nullptr || index >= (self.length as uint)) {
        return;
    }
    char* buf = String::data(self);
    *(buf + (index as int)) = value;
}

[[index_operator]]
void `[]=`(String* self, long index, char value) {
    if (self == nullptr || index < 0 || index >= (self.length as long)) {
        return;
    }
    char* buf = String::data(self);
    *(buf + index) = value;
}

[[index_operator]]
void `[]=`(String* self, ulong index, char value) {
    if (self == nullptr || index >= (self.length as ulong)) {
        return;
    }
    char* buf = String::data(self);
    *(buf + index) = value;
}

[[index_operator]]
void `[]=`(String* self, size_t index, char value) {
    if (self == nullptr || index >= (self.length as size_t)) {
        return;
    }
    char* buf = String::data(self);
    *(buf + index) = value;
}
