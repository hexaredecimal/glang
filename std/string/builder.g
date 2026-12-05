import std.string.prelude;
import std.string.string;
import std.memory.rc;

[[extern]]
int snprintf(char* buffer, size_t size, const char* format, void*...args);

/// A dynamically growing, Ref-backed string builder with no fixed capacity limit.
///
/// Storage is owned by `Ref<String>`, so copies of a `StringBuilder` handle are
/// lightweight (a single reference-counted pointer) and memory is released
/// automatically when the last handle drops. Internally, `String` uses small-string
/// optimization up to 39 bytes and grows exponentially in `Ref<char>` heap
/// storage beyond that. Use `clone()` when an independent copy is required, and
/// `build()` / `to_owned()` to obtain an owned `String` (sharing the COW buffer).
struct StringBuilder {
    Ref<String> inner;
}

void builder_ensure(StringBuilder* builder) {
    if (builder != nullptr && builder.inner == nullptr) {
        builder.inner = Ref<String>::from(String::new());
    }
}

/// Create an empty builder.
StringBuilder StringBuilder::new() =>
    StringBuilder{Ref<String>::from(String::new())};

/// Create an empty builder pre-allocated for at least `capacity` bytes.
StringBuilder StringBuilder::with_capacity(int capacity) =>
    StringBuilder{Ref<String>::from(String::with_capacity(capacity))};

/// Create a builder initialized with `text`.
StringBuilder StringBuilder::from(const char* text) =>
    StringBuilder{Ref<String>::from(String::from(text))};

StringBuilder StringBuilder::from(String text) =>
    StringBuilder{Ref<String>::from(text.clone())};

StringBuilder builder() => StringBuilder::new();
StringBuilder std::string::builder() => StringBuilder::new();
StringBuilder builder_with_capacity(int capacity) =>
    StringBuilder::with_capacity(capacity);
StringBuilder std::string::builder_with_capacity(int capacity) =>
    StringBuilder::with_capacity(capacity);

StringBuilder builder_from(const char* text) => StringBuilder::from(text);
StringBuilder builder_from(String text) => StringBuilder::from(text);
StringBuilder std::string::builder_from(const char* text) =>
    StringBuilder::from(text);

int builder_capacity(StringBuilder builder) {
    if (builder.inner == nullptr) {
        return 0;
    }
    return builder.inner.capacity as int;
}
int capacity(StringBuilder builder) => builder_capacity(builder);

/// Reserve room for at least `capacity` bytes without relocating.
void builder_reserve(StringBuilder* builder, int capacity) {
    if (builder == nullptr) {
        return;
    }
    builder_ensure(builder);
    String::reserve(ptr(builder.inner), capacity);
}
void reserve(StringBuilder* builder, int capacity) =>
    builder_reserve(builder, capacity);

// ---------------------------------------------------------------------------
// Pointer-mutating fast paths (zero handle copies)
// ---------------------------------------------------------------------------

void builder_push_text(StringBuilder* builder, const char* text) {
    if (builder == nullptr || text == nullptr) {
        return;
    }
    builder_ensure(builder);
    String::push(ptr(builder.inner), text);
}

void builder_push_bytes(StringBuilder* builder, const char* text, ulong count) {
    if (builder == nullptr || text == nullptr || count == 0) {
        return;
    }
    builder_ensure(builder);
    String::push(ptr(builder.inner), text, count);
}

void builder_push_string(StringBuilder* builder, String text) {
    if (builder == nullptr || text.is_empty()) {
        return;
    }
    builder_ensure(builder);
    String::push(ptr(builder.inner), text);
}

void builder_push_char(StringBuilder* builder, char value) {
    if (builder == nullptr) {
        return;
    }
    builder_ensure(builder);
    String::push(ptr(builder.inner), value);
}

void builder_push_int(StringBuilder* builder, int value) {
    char[32] buffer;
    snprintf(buffer, 32, "%d", value);
    builder_push_text(builder, &buffer[0]);
}

void builder_push_long(StringBuilder* builder, long value) {
    char[32] buffer;
    snprintf(buffer, 32, "%ld", value);
    builder_push_text(builder, &buffer[0]);
}

void builder_push_ulong(StringBuilder* builder, ulong value) {
    char[32] buffer;
    snprintf(buffer, 32, "%lu", value);
    builder_push_text(builder, &buffer[0]);
}

void builder_push_double(StringBuilder* builder, double value) {
    char[64] buffer;
    snprintf(buffer, 64, "%f", value);
    builder_push_text(builder, &buffer[0]);
}

void builder_push_bool(StringBuilder* builder, bool value) {
    if (value) {
        builder_push_text(builder, "true");
    } else {
        builder_push_text(builder, "false");
    }
}

void push(StringBuilder* builder, const char* text) =>
    builder_push_text(builder, text);
void push(StringBuilder* builder, const char* text, ulong count) =>
    builder_push_bytes(builder, text, count);
void push(StringBuilder* builder, String text) =>
    builder_push_string(builder, text);
void push(StringBuilder* builder, char value) =>
    builder_push_char(builder, value);
void push(StringBuilder* builder, int value) =>
    builder_push_int(builder, value);
void push(StringBuilder* builder, long value) =>
    builder_push_long(builder, value);
void push(StringBuilder* builder, ulong value) =>
    builder_push_ulong(builder, value);
void push(StringBuilder* builder, double value) =>
    builder_push_double(builder, value);
void push(StringBuilder* builder, bool value) =>
    builder_push_bool(builder, value);

void append_bytes(StringBuilder* builder, const char* text, ulong count) =>
    builder_push_bytes(builder, text, count);

void append_line(StringBuilder* builder) =>
    builder_push_char(builder, '\n');

void append_line(StringBuilder* builder, const char* text) {
    builder_push_text(builder, text);
    builder_push_char(builder, '\n');
}

void append_line(StringBuilder* builder, String text) {
    builder_push_string(builder, text);
    builder_push_char(builder, '\n');
}

// ---------------------------------------------------------------------------
// Fluent value-returning append helpers (lightweight Ref handle copy)
// ---------------------------------------------------------------------------

StringBuilder builder_append_text(StringBuilder builder, const char* text) {
    builder_push_text(&builder, text);
    return builder;
}

StringBuilder builder_append_bytes(StringBuilder builder, const char* text,
                                   ulong count) {
    builder_push_bytes(&builder, text, count);
    return builder;
}

StringBuilder builder_append_string(StringBuilder builder, String text) {
    builder_push_string(&builder, text);
    return builder;
}

StringBuilder builder_append_char(StringBuilder builder, char value) {
    builder_push_char(&builder, value);
    return builder;
}

StringBuilder builder_append_int(StringBuilder builder, int value) {
    builder_push_int(&builder, value);
    return builder;
}

StringBuilder builder_append_long(StringBuilder builder, long value) {
    builder_push_long(&builder, value);
    return builder;
}

StringBuilder builder_append_ulong(StringBuilder builder, ulong value) {
    builder_push_ulong(&builder, value);
    return builder;
}

StringBuilder builder_append_double(StringBuilder builder, double value) {
    builder_push_double(&builder, value);
    return builder;
}

StringBuilder builder_append_bool(StringBuilder builder, bool value) {
    builder_push_bool(&builder, value);
    return builder;
}

StringBuilder std::string::builder_append_text(StringBuilder builder,
                                               const char* text) =>
    builder_append_text(builder, text);
StringBuilder std::string::builder_append_char(StringBuilder builder,
                                               char value) =>
    builder_append_char(builder, value);
StringBuilder std::string::builder_append_int(StringBuilder builder,
                                              int value) =>
    builder_append_int(builder, value);
StringBuilder std::string::builder_append_double(StringBuilder builder,
                                                 double value) =>
    builder_append_double(builder, value);

/// Create an independent deep copy of this builder.
StringBuilder builder_clone(StringBuilder* builder) {
    if (builder == nullptr || builder.inner == nullptr) {
        return StringBuilder::new();
    }
    return StringBuilder{Ref<String>::from(String::clone(ptr(builder.inner)))};
}

StringBuilder clone(StringBuilder* builder) => builder_clone(builder);

/// Remove all contents while keeping allocated capacity.
void clear_builder(StringBuilder* builder) {
    if (builder == nullptr || builder.inner == nullptr) {
        return;
    }
    String::clear(ptr(builder.inner));
}

void std::string::clear_builder(StringBuilder* builder) =>
    clear_builder(builder);

const char* builder_c_str(StringBuilder* builder) {
    if (builder == nullptr || builder.inner == nullptr) {
        return "";
    }
    return String::c_str(ptr(builder.inner));
}

const char* std::string::builder_c_str(StringBuilder* builder) =>
    builder_c_str(builder);

const char* builder_to_string(StringBuilder* builder) =>
    builder_c_str(builder);

const char* std::string::builder_to_string(StringBuilder* builder) =>
    builder_to_string(builder);

/// Return an owned `String` holding the builder's contents. Because `String`
/// uses copy-on-write over `Ref<char>`, this does not copy large heap buffers.
String build(StringBuilder* builder) {
    if (builder == nullptr || builder.inner == nullptr) {
        return String::new();
    }
    return *builder.inner;
}

String to_owned(StringBuilder* builder) => build(builder);
String as_string(StringBuilder* builder) => build(builder);

int builder_len(StringBuilder builder) {
    if (builder.inner == nullptr) {
        return 0;
    }
    return builder.inner.length as int;
}
int builder_length(StringBuilder builder) => builder_len(builder);
bool builder_is_empty(StringBuilder builder) => builder_len(builder) == 0;

bool std::string::builder_is_empty(StringBuilder builder) =>
    builder_is_empty(builder);

StringBuilder append(StringBuilder builder, const char* text) =>
    builder_append_text(builder, text);
StringBuilder append(StringBuilder builder, String text) =>
    builder_append_string(builder, text);
StringBuilder append(StringBuilder builder, char value) =>
    builder_append_char(builder, value);
StringBuilder append(StringBuilder builder, int value) =>
    builder_append_int(builder, value);
StringBuilder append(StringBuilder builder, long value) =>
    builder_append_long(builder, value);
StringBuilder append(StringBuilder builder, ulong value) =>
    builder_append_ulong(builder, value);
StringBuilder append(StringBuilder builder, double value) =>
    builder_append_double(builder, value);
StringBuilder append(StringBuilder builder, bool value) =>
    builder_append_bool(builder, value);

const char* c_str(StringBuilder* builder) => builder_c_str(builder);
const char* to_string(StringBuilder* builder) => builder_to_string(builder);
int len(StringBuilder builder) => builder_len(builder);
int length(StringBuilder builder) => builder_len(builder);
bool is_empty(StringBuilder builder) => builder_is_empty(builder);
void clear(StringBuilder* builder) => clear_builder(builder);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, const char* text) =>
    builder_append_text(builder, text);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, String text) =>
    builder_append_string(builder, text);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, char value) =>
    builder_append_char(builder, value);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, int value) =>
    builder_append_int(builder, value);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, long value) =>
    builder_append_long(builder, value);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, ulong value) =>
    builder_append_ulong(builder, value);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, double value) =>
    builder_append_double(builder, value);

[[infix_operator]]
StringBuilder `<<`(StringBuilder builder, bool value) =>
    builder_append_bool(builder, value);
