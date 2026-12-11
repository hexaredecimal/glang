import std.prelude;
import std.encoding.prelude;
import std.memory.rc;
import std.container.list;
import std.string.string;
import std.string.builder;
import std.string.len;
import std.option;
import std.result;
import std.reflect.types;
import std.reflect.value;

struct std::json {}
struct std::encoding::json {}

[[extern, c_abi]]
double strtod(const char* str, char** endptr);

enum JsonKind {
    Null,
    Bool,
    Number,
    String,
    Array,
    Object
}

/// A dynamically typed JSON value whose recursive array and object storage is
/// managed automatically through `Ref<List<...>>`. Copying a `JsonValue`
/// handle shares its heap containers safely; no manual free is required.
struct JsonValue {
    JsonKind kind;
    bool bool_val;
    double num_val;
    String str_val;
    Ref<List<String>> keys;
    Ref<List<JsonValue>> items;
}

type Json = JsonValue;

JsonValue JsonValue::new() => JsonValue::object();

JsonValue JsonValue::null() {
    JsonValue v;
    v.kind = JsonKind::Null;
    return v;
}

JsonValue JsonValue::boolean(bool val) {
    JsonValue v;
    v.kind = JsonKind::Bool;
    v.bool_val = val;
    return v;
}

JsonValue JsonValue::number(double val) {
    JsonValue v;
    v.kind = JsonKind::Number;
    v.num_val = val;
    return v;
}

JsonValue JsonValue::text(const char* val) {
    JsonValue v;
    v.kind = JsonKind::String;
    v.str_val = String::from(val);
    return v;
}

JsonValue JsonValue::text(String val) {
    JsonValue v;
    v.kind = JsonKind::String;
    v.str_val = val.clone();
    return v;
}

JsonValue JsonValue::array() {
    JsonValue v;
    v.kind = JsonKind::Array;
    v.items = Ref<List<JsonValue>>::from(List<JsonValue>::new());
    return v;
}

JsonValue JsonValue::object() {
    JsonValue v;
    v.kind = JsonKind::Object;
    v.keys = Ref<List<String>>::from(List<String>::new());
    v.items = Ref<List<JsonValue>>::from(List<JsonValue>::new());
    return v;
}

bool JsonValue::is_null(JsonValue* self) =>
    self == nullptr || self.kind == JsonKind::Null;

std::Option<bool> JsonValue::as_bool(JsonValue* self) {
    if (self == nullptr || self.kind != JsonKind::Bool) {
        return std::none();
    }
    return std::some(self.bool_val);
}

std::Option<double> JsonValue::as_number(JsonValue* self) {
    if (self == nullptr || self.kind != JsonKind::Number) {
        return std::none();
    }
    return std::some(self.num_val);
}

std::Option<String> JsonValue::as_string(JsonValue* self) {
    if (self == nullptr || self.kind != JsonKind::String) {
        return std::none();
    }
    return std::some(self.str_val);
}

int JsonValue::len(JsonValue* self) {
    if (self == nullptr || self.items == nullptr) {
        return 0;
    }
    return self.items.length;
}

/// Append a value to a JSON array.
bool JsonValue::push(JsonValue* self, JsonValue value) {
    if (self == nullptr || self.kind != JsonKind::Array) {
        return false;
    }
    if (self.items == nullptr) {
        self.items = Ref<List<JsonValue>>::from(List<JsonValue>::new());
    }
    ptr(self.items).push_back(value);
    return true;
}

/// Read an array element by index.
std::Option<JsonValue> JsonValue::at(JsonValue* self, int index) {
    if (self == nullptr || self.kind != JsonKind::Array || self.items == nullptr) {
        return std::none();
    }
    List<JsonValue>* list = ptr(self.items);
    if (index < 0 || index >= list.length) {
        return std::none();
    }
    return std::some(list.data()[index]);
}

/// Set or insert a key/value entry on a JSON object.
bool JsonValue::set(JsonValue* self, const char* key, JsonValue value) {
    if (self == nullptr || self.kind != JsonKind::Object || key == nullptr) {
        return false;
    }
    if (self.keys == nullptr) {
        self.keys = Ref<List<String>>::from(List<String>::new());
    }
    if (self.items == nullptr) {
        self.items = Ref<List<JsonValue>>::from(List<JsonValue>::new());
    }
    List<String>* ks = ptr(self.keys);
    List<JsonValue>* vs = ptr(self.items);
    String* kbuf = ks.data();
    JsonValue* vbuf = vs.data();
    for (int i = 0; i < ks.length; i = i + 1) {
        if (kbuf[i] == key) {
            vbuf[i] = value;
            return true;
        }
    }
    ks.push_back(String::from(key));
    vs.push_back(value);
    return true;
}

/// Return an object with `key` set to `value`, enabling fluent construction.
JsonValue JsonValue::field(JsonValue* self, const char* key, JsonValue value) {
    JsonValue::set(self, key, value);
    return *self;
}

JsonValue JsonValue::field(JsonValue* self, const char* key, const char* value) =>
    JsonValue::field(self, key, JsonValue::text(value));

JsonValue JsonValue::field(JsonValue* self, const char* key, String value) =>
    JsonValue::field(self, key, JsonValue::text(value));

JsonValue JsonValue::field(JsonValue* self, const char* key, bool value) =>
    JsonValue::field(self, key, JsonValue::boolean(value));

JsonValue JsonValue::field(JsonValue* self, const char* key, int value) =>
    JsonValue::field(self, key, JsonValue::number(value as double));

JsonValue JsonValue::field(JsonValue* self, const char* key, long value) =>
    JsonValue::field(self, key, JsonValue::number(value as double));

JsonValue JsonValue::field(JsonValue* self, const char* key, double value) =>
    JsonValue::field(self, key, JsonValue::number(value));

bool JsonValue::has(JsonValue* self, const char* key) {
    if (self == nullptr || self.kind != JsonKind::Object ||
        self.keys == nullptr || key == nullptr) {
        return false;
    }
    List<String>* ks = ptr(self.keys);
    String* kbuf = ks.data();
    for (int i = 0; i < ks.length; i = i + 1) {
        if (kbuf[i] == key) {
            return true;
        }
    }
    return false;
}

std::Option<JsonValue> JsonValue::get(JsonValue* self, const char* key) {
    if (self == nullptr || self.kind != JsonKind::Object ||
        self.keys == nullptr || self.items == nullptr || key == nullptr) {
        return std::none();
    }
    List<String>* ks = ptr(self.keys);
    List<JsonValue>* vs = ptr(self.items);
    String* kbuf = ks.data();
    JsonValue* vbuf = vs.data();
    for (int i = 0; i < ks.length; i = i + 1) {
        if (kbuf[i] == key) {
            return std::some(vbuf[i]);
        }
    }
    return std::none();
}

std::Option<String> JsonValue::get_string(JsonValue* self, const char* key) {
    auto value = JsonValue::get(self, key);
    if (value.is_none()) {
        return std::none();
    }
    JsonValue entry = value.unwrap();
    return entry.as_string();
}

std::Option<double> JsonValue::get_number(JsonValue* self, const char* key) {
    auto value = JsonValue::get(self, key);
    if (value.is_none()) {
        return std::none();
    }
    JsonValue entry = value.unwrap();
    return entry.as_number();
}

std::Option<bool> JsonValue::get_bool(JsonValue* self, const char* key) {
    auto value = JsonValue::get(self, key);
    if (value.is_none()) {
        return std::none();
    }
    JsonValue entry = value.unwrap();
    return entry.as_bool();
}

// ---------------------------------------------------------------------------
// JSON Serialization (powered by unlimited StringBuilder)
// ---------------------------------------------------------------------------

void json_append_escaped(StringBuilder* sb, const char* text, int len) {
    sb.push('"');
    for (int i = 0; i < len; i = i + 1) {
        char c = text[i];
        int code = (c as uchar) as int;
        if (c == '"') {
            sb.push("\\\"");
        } else if (c == '\\') {
            sb.push("\\\\");
        } else if (c == '\b') {
            sb.push("\\b");
        } else if (c == '\f') {
            sb.push("\\f");
        } else if (c == '\n') {
            sb.push("\\n");
        } else if (c == '\r') {
            sb.push("\\r");
        } else if (c == '\t') {
            sb.push("\\t");
        } else if (code < 32) {
            char[8] hexBuf;
            snprintf(&hexBuf[0], 8, "\\u%04x", code);
            sb.push(&hexBuf[0]);
        } else {
            sb.push(c);
        }
    }
    sb.push('"');
}

void json_append_indent(StringBuilder* sb, int indent, int depth) {
    if (indent <= 0) {
        return;
    }
    sb.push('\n');
    int spaces = indent * depth;
    for (int i = 0; i < spaces; i = i + 1) {
        sb.push(' ');
    }
}

void json_write_value(StringBuilder* sb, JsonValue* val, int indent, int depth) {
    if (val == nullptr || val.kind == JsonKind::Null) {
        sb.push("null");
        return;
    }
    if (val.kind == JsonKind::Bool) {
        sb.push(val.bool_val);
        return;
    }
    if (val.kind == JsonKind::Number) {
        double n = val.num_val;
        if (n == 0.0) {
            n = 0.0;
        }
        char[64] numBuf;
        snprintf(&numBuf[0], 64, "%.15g", n);
        sb.push(&numBuf[0]);
        return;
    }
    if (val.kind == JsonKind::String) {
        json_append_escaped(sb, val.str_val.c_str(), val.str_val.size());
        return;
    }
    if (val.kind == JsonKind::Array) {
        sb.push('[');
        if (val.items != nullptr) {
            List<JsonValue>* list = ptr(val.items);
            JsonValue* vbuf = list.data();
            for (int i = 0; i < list.length; i = i + 1) {
                if (i > 0) {
                    sb.push(',');
                }
                if (indent > 0) {
                    json_append_indent(sb, indent, depth + 1);
                }
                JsonValue elem = vbuf[i];
                json_write_value(sb, &elem, indent, depth + 1);
            }
            if (indent > 0 && list.length > 0) {
                json_append_indent(sb, indent, depth);
            }
        }
        sb.push(']');
        return;
    }
    if (val.kind == JsonKind::Object) {
        sb.push('{');
        if (val.keys != nullptr && val.items != nullptr) {
            List<String>* ks = ptr(val.keys);
            List<JsonValue>* vs = ptr(val.items);
            String* kbuf = ks.data();
            JsonValue* vbuf = vs.data();
            for (int i = 0; i < ks.length; i = i + 1) {
                if (i > 0) {
                    sb.push(',');
                }
                if (indent > 0) {
                    json_append_indent(sb, indent, depth + 1);
                }
                String k = kbuf[i];
                json_append_escaped(sb, k.c_str(), k.size());
                if (indent > 0) {
                    sb.push(": ");
                } else {
                    sb.push(':');
                }
                JsonValue entry = vbuf[i];
                json_write_value(sb, &entry, indent, depth + 1);
            }
            if (indent > 0 && ks.length > 0) {
                json_append_indent(sb, indent, depth);
            }
        }
        sb.push('}');
    }
}

String std::json::stringify(JsonValue* value) {
    StringBuilder sb = StringBuilder::new();
    json_write_value(&sb, value, 0, 0);
    return sb.build();
}

String std::json::stringify_pretty(JsonValue* value, int indent) {
    int step = indent;
    if (step <= 0) {
        step = 2;
    }
    StringBuilder sb = StringBuilder::new();
    json_write_value(&sb, value, step, 0);
    return sb.build();
}

String std::encoding::json::stringify(JsonValue* value) => std::json::stringify(value);
String std::encoding::json::stringify_pretty(JsonValue* value, int indent) =>
    std::json::stringify_pretty(value, indent);
String std::encoding::json_stringify(JsonValue* value) => std::json::stringify(value);
String std::encoding::json_stringify_pretty(JsonValue* value, int indent) =>
    std::json::stringify_pretty(value, indent);

String stringify(JsonValue* value) => std::json::stringify(value);
String stringify_pretty(JsonValue* value, int indent) =>
    std::json::stringify_pretty(value, indent);

// ---------------------------------------------------------------------------
// Recursive-descent JSON Parser
// ---------------------------------------------------------------------------

struct JsonParser {
    const char* src;
    int pos;
    int len;
}

void json_skip_ws(JsonParser* p) {
    while (p.pos < p.len) {
        char c = p.src[p.pos];
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
            p.pos = p.pos + 1;
        } else {
            break;
        }
    }
}

bool json_match_literal(JsonParser* p, const char* lit, int litLen) {
    if (p.pos + litLen > p.len) {
        return false;
    }
    for (int i = 0; i < litLen; i = i + 1) {
        if (p.src[p.pos + i] != lit[i]) {
            return false;
        }
    }
    p.pos = p.pos + litLen;
    return true;
}

int json_hex_val(char c) {
    int code = c as int;
    if (code >= 48 && code <= 57) {
        return code - 48;
    }
    if (code >= 97 && code <= 102) {
        return code - 87;
    }
    if (code >= 65 && code <= 70) {
        return code - 55;
    }
    return -1;
}

Result<String> json_parse_string(JsonParser* p) {
    if (p.pos >= p.len || p.src[p.pos] != '"') {
        return std::error("json::parse: Expected '\"'");
    }
    p.pos = p.pos + 1;
    StringBuilder sb = StringBuilder::new();
    while (p.pos < p.len) {
        char c = p.src[p.pos];
        if (c == '"') {
            p.pos = p.pos + 1;
            return std::ok(sb.build());
        }
        if (c == '\\') {
            p.pos = p.pos + 1;
            if (p.pos >= p.len) {
                return std::error("json::parse: Unterminated escape");
            }
            char esc = p.src[p.pos];
            p.pos = p.pos + 1;
            if (esc == '"') {
                sb.push('"');
            } else if (esc == '\\') {
                sb.push('\\');
            } else if (esc == '/') {
                sb.push('/');
            } else if (esc == 'b') {
                sb.push('\b');
            } else if (esc == 'f') {
                sb.push('\f');
            } else if (esc == 'n') {
                sb.push('\n');
            } else if (esc == 'r') {
                sb.push('\r');
            } else if (esc == 't') {
                sb.push('\t');
            } else if (esc == 'u') {
                if (p.pos + 4 > p.len) {
                    return std::error("json::parse: Truncated \\u escape");
                }
                int cp = 0;
                for (int k = 0; k < 4; k = k + 1) {
                    int h = json_hex_val(p.src[p.pos + k]);
                    if (h < 0) {
                        return std::error("json::parse: Invalid \\u hex digit");
                    }
                    cp = (cp << 4) | h;
                }
                p.pos = p.pos + 4;
                if (cp < 128) {
                    sb.push(cp as char);
                } else if (cp < 2048) {
                    sb.push((192 | (cp >> 6)) as char);
                    sb.push((128 | (cp & 63)) as char);
                } else {
                    sb.push((224 | (cp >> 12)) as char);
                    sb.push((128 | ((cp >> 6) & 63)) as char);
                    sb.push((128 | (cp & 63)) as char);
                }
            } else {
                return std::error("json::parse: Invalid escape character");
            }
        } else {
            int code = (c as uchar) as int;
            if (code < 32) {
                return std::error("json::parse: Unescaped control character");
            }
            sb.push(c);
            p.pos = p.pos + 1;
        }
    }
    return std::error("json::parse: Unterminated string literal");
}

Result<JsonValue> json_parse_number(JsonParser* p) {
    int start = p.pos;
    if (p.pos < p.len && p.src[p.pos] == '-') {
        p.pos = p.pos + 1;
    }
    if (p.pos >= p.len) {
        return std::error("json::parse: Expected digit in number");
    }
    if (p.src[p.pos] == '0') {
        p.pos = p.pos + 1;
    } else if (p.src[p.pos] >= '1' && p.src[p.pos] <= '9') {
        while (p.pos < p.len && p.src[p.pos] >= '0' && p.src[p.pos] <= '9') {
            p.pos = p.pos + 1;
        }
    } else {
        return std::error("json::parse: Invalid number");
    }
    if (p.pos < p.len && p.src[p.pos] == '.') {
        p.pos = p.pos + 1;
        if (p.pos >= p.len || p.src[p.pos] < '0' || p.src[p.pos] > '9') {
            return std::error("json::parse: Expected digit after decimal point");
        }
        while (p.pos < p.len && p.src[p.pos] >= '0' && p.src[p.pos] <= '9') {
            p.pos = p.pos + 1;
        }
    }
    if (p.pos < p.len && (p.src[p.pos] == 'e' || p.src[p.pos] == 'E')) {
        p.pos = p.pos + 1;
        if (p.pos < p.len && (p.src[p.pos] == '+' || p.src[p.pos] == '-')) {
            p.pos = p.pos + 1;
        }
        if (p.pos >= p.len || p.src[p.pos] < '0' || p.src[p.pos] > '9') {
            return std::error("json::parse: Expected digit in exponent");
        }
        while (p.pos < p.len && p.src[p.pos] >= '0' && p.src[p.pos] <= '9') {
            p.pos = p.pos + 1;
        }
    }
    String slice = String::from(p.src + start, (p.pos - start) as ulong);
    double val = strtod(slice.c_str(), nullptr);
    return std::ok(JsonValue::number(val));
}

Result<JsonValue> json_parse_value(JsonParser* p, int depth) {
    if (depth > 512) {
        return std::error("json::parse: Maximum nesting depth exceeded");
    }
    json_skip_ws(p);
    if (p.pos >= p.len) {
        return std::error("json::parse: Unexpected end of input");
    }
    char c = p.src[p.pos];
    if (c == 'n') {
        if (json_match_literal(p, "null", 4)) {
            return std::ok(JsonValue::null());
        }
        return std::error("json::parse: Invalid literal");
    }
    if (c == 't') {
        if (json_match_literal(p, "true", 4)) {
            return std::ok(JsonValue::boolean(true));
        }
        return std::error("json::parse: Invalid literal");
    }
    if (c == 'f') {
        if (json_match_literal(p, "false", 5)) {
            return std::ok(JsonValue::boolean(false));
        }
        return std::error("json::parse: Invalid literal");
    }
    if (c == '"') {
        auto s = json_parse_string(p);
        if (s.is_error()) {
            return std::error(s.unwrap_err());
        }
        return std::ok(JsonValue::text(s.unwrap()));
    }
    if (c == '-' || (c >= '0' && c <= '9')) {
        return json_parse_number(p);
    }
    if (c == '[') {
        p.pos = p.pos + 1;
        JsonValue arr = JsonValue::array();
        json_skip_ws(p);
        if (p.pos < p.len && p.src[p.pos] == ']') {
            p.pos = p.pos + 1;
            return std::ok(arr);
        }
        while (true) {
            auto elem = json_parse_value(p, depth + 1);
            if (elem.is_error()) {
                return std::error(elem.unwrap_err());
            }
            arr.push(elem.unwrap());
            json_skip_ws(p);
            if (p.pos >= p.len) {
                return std::error("json::parse: Unterminated array");
            }
            if (p.src[p.pos] == ',') {
                p.pos = p.pos + 1;
            } else if (p.src[p.pos] == ']') {
                p.pos = p.pos + 1;
                return std::ok(arr);
            } else {
                return std::error("json::parse: Expected ',' or ']'");
            }
        }
    }
    if (c == '{') {
        p.pos = p.pos + 1;
        JsonValue obj = JsonValue::object();
        json_skip_ws(p);
        if (p.pos < p.len && p.src[p.pos] == '}') {
            p.pos = p.pos + 1;
            return std::ok(obj);
        }
        while (true) {
            json_skip_ws(p);
            auto keyRes = json_parse_string(p);
            if (keyRes.is_error()) {
                return std::error(keyRes.unwrap_err());
            }
            json_skip_ws(p);
            if (p.pos >= p.len || p.src[p.pos] != ':') {
                return std::error("json::parse: Expected ':' after object key");
            }
            p.pos = p.pos + 1;
            auto valRes = json_parse_value(p, depth + 1);
            if (valRes.is_error()) {
                return std::error(valRes.unwrap_err());
            }
            String keyStr = keyRes.unwrap();
            obj.set(keyStr.c_str(), valRes.unwrap());
            json_skip_ws(p);
            if (p.pos >= p.len) {
                return std::error("json::parse: Unterminated object");
            }
            if (p.src[p.pos] == ',') {
                p.pos = p.pos + 1;
            } else if (p.src[p.pos] == '}') {
                p.pos = p.pos + 1;
                return std::ok(obj);
            } else {
                return std::error("json::parse: Expected ',' or '}'");
            }
        }
    }
    return std::error("json::parse: Unexpected character");
}

Result<JsonValue> std::json::parse(const char* text) {
    if (text == nullptr) {
        return std::error("json::parse: Input is null");
    }
    JsonParser parser = JsonParser{text, 0, text.length() as int};
    auto res = json_parse_value(&parser, 0);
    if (res.is_error()) {
        return res;
    }
    json_skip_ws(&parser);
    if (parser.pos != parser.len) {
        return std::error("json::parse: Trailing characters after value");
    }
    return res;
}

Result<JsonValue> std::json::parse(String text) =>
    std::json::parse(text.c_str());

Result<JsonValue> std::encoding::json::parse(const char* text) =>
    std::json::parse(text);

Result<JsonValue> std::encoding::json::parse(String text) =>
    std::json::parse(text.c_str());

Result<JsonValue> std::encoding::json_parse(const char* text) =>
    std::json::parse(text);

Result<JsonValue> std::encoding::json_parse(String text) =>
    std::json::parse(text.c_str());

Result<JsonValue> JsonValue::parse(const char* text) =>
    std::json::parse(text);

Result<JsonValue> JsonValue::parse(String text) =>
    std::json::parse(text);

Result<JsonValue> parse_json(const char* text) => std::json::parse(text);
Result<JsonValue> parse_json(String text) => std::json::parse(text);

// ---------------------------------------------------------------------------
// Reflection-based Struct / Value Encoding & Decoding
// ---------------------------------------------------------------------------

bool json_is_finite(double x) {
    if (x != x) {
        return false;
    }
    double diff = x - x;
    return diff == 0.0;
}

Result<JsonValue> json_encode_reflect_impl(std::reflect::Value v, int depth) {
    if (depth > 128) {
        return std::error("json::encode: Maximum recursion depth exceeded");
    }
    if (!v.is_valid()) {
        return std::error("json::encode: Invalid reflected value");
    }
    auto t = v.rtype().unqual();
    auto k = t.kind();

    if (k == std::reflect::Kind::Invalid || k == std::reflect::Kind::Void) {
        return std::error("json::encode: Cannot encode invalid or void value");
    }
    if (k == std::reflect::Kind::NullPtr) {
        return std::ok(JsonValue::null());
    }
    if (k == std::reflect::Kind::Bool) {
        return std::ok(JsonValue::boolean(v.get_bool()));
    }
    if (t.is_signed_int()) {
        return std::ok(JsonValue::number((v.get_int()) as double));
    }
    if (t.is_unsigned_int()) {
        return std::ok(JsonValue::number((v.get_uint()) as double));
    }
    if (t.is_float()) {
        double d = v.get_float();
        if (!json_is_finite(d)) {
            return std::error("json::encode: Cannot encode NaN or Infinity");
        }
        return std::ok(JsonValue::number(d));
    }
    if (k == std::reflect::Kind::String) {
        return std::ok(JsonValue::text(v.get_cstr()));
    }
    if (k == std::reflect::Kind::Pointer) {
        if (v.is_nil()) {
            return std::ok(JsonValue::null());
        }
        if (t.is_cstr()) {
            return std::ok(JsonValue::text(v.get_cstr()));
        }
        return json_encode_reflect_impl(v.elem(), depth + 1);
    }
    if (k == std::reflect::Kind::Enum) {
        const char* ename = v.enum_name();
        if (ename != nullptr && ename[0] != '\0') {
            return std::ok(JsonValue::text(ename));
        }
        return std::ok(JsonValue::number((v.enum_value()) as double));
    }
    if (k == std::reflect::Kind::Option) {
        if (v.opt_is_none()) {
            return std::ok(JsonValue::null());
        }
        return json_encode_reflect_impl(v.elem(), depth + 1);
    }
    if (k == std::reflect::Kind::Ref) {
        if (v.is_nil()) {
            return std::ok(JsonValue::null());
        }
        return json_encode_reflect_impl(v.elem(), depth + 1);
    }
    if (k == std::reflect::Kind::Array ||
        k == std::reflect::Kind::Slice ||
        k == std::reflect::Kind::List) {
        JsonValue arr = JsonValue::array();
        int n = v.len();
        for (int i = 0; i < n; i = i + 1) {
            auto elemRes = json_encode_reflect_impl(v.index(i), depth + 1);
            if (elemRes.is_error()) {
                return elemRes;
            }
            arr.push(elemRes.unwrap());
        }
        return std::ok(arr);
    }
    if (k == std::reflect::Kind::Tuple) {
        JsonValue arr = JsonValue::array();
        int n = v.num_field();
        for (int i = 0; i < n; i = i + 1) {
            auto elemRes = json_encode_reflect_impl(v.field(i), depth + 1);
            if (elemRes.is_error()) {
                return elemRes;
            }
            arr.push(elemRes.unwrap());
        }
        return std::ok(arr);
    }
    if (k == std::reflect::Kind::Struct || k == std::reflect::Kind::Union) {
        JsonValue obj = JsonValue::object();
        int n = v.num_field();
        for (int i = 0; i < n; i = i + 1) {
            const char* fname = v.field_name(i);
            auto fieldRes = json_encode_reflect_impl(v.field(i), depth + 1);
            if (fieldRes.is_error()) {
                return fieldRes;
            }
            obj.set(fname, fieldRes.unwrap());
        }
        return std::ok(obj);
    }
    if (k == std::reflect::Kind::Map) {
        auto keyT = t.key().unqual();
        if (!keyT.is_string() && !keyT.is_cstr()) {
            return std::error("json::encode: Map keys must be String or const char*");
        }
        JsonValue obj = JsonValue::object();
        auto entries = v.map_entries();
        for (int i = 0; i < entries.length; i = i + 1) {
            auto entry = entries[i];
            const char* kstr = entry.key.get_cstr();
            auto valRes = json_encode_reflect_impl(entry.value, depth + 1);
            if (valRes.is_error()) {
                return valRes;
            }
            obj.set(kstr, valRes.unwrap());
        }
        return std::ok(obj);
    }
    return std::error("json::encode: Unsupported type for JSON encoding");
}

Result<JsonValue> std::json::to_json_reflect(std::reflect::Value v) =>
    json_encode_reflect_impl(v, 0);

Result<JsonValue> std::json::to_json<T>(T value) =>
    json_encode_reflect_impl(std::reflect::value_of<T>(value), 0);

Result<String> std::json::encode<T>(T value) {
    auto res = std::json::to_json<T>(value);
    if (res.is_error()) {
        return std::error(res.unwrap_err());
    }
    JsonValue jv = res.unwrap();
    return std::ok(std::json::stringify(&jv));
}

Result<String> std::json::encode_pretty<T>(T value, int indent) {
    auto res = std::json::to_json<T>(value);
    if (res.is_error()) {
        return std::error(res.unwrap_err());
    }
    JsonValue jv = res.unwrap();
    return std::ok(std::json::stringify_pretty(&jv, indent));
}

Result<JsonValue> std::encoding::json::to_json_reflect(std::reflect::Value v) =>
    std::json::to_json_reflect(v);
Result<JsonValue> std::encoding::json::to_json<T>(T value) =>
    std::json::to_json<T>(value);
Result<String> std::encoding::json::encode<T>(T value) =>
    std::json::encode<T>(value);
Result<String> std::encoding::json::encode_pretty<T>(T value, int indent) =>
    std::json::encode_pretty<T>(value, indent);

Result<JsonValue> std::encoding::json_to_value<T>(T value) =>
    std::json::to_json<T>(value);
Result<String> std::encoding::json_encode<T>(T value) =>
    std::json::encode<T>(value);
Result<String> std::encoding::json_encode_pretty<T>(T value, int indent) =>
    std::json::encode_pretty<T>(value, indent);

Result<bool> json_decode_reflect_impl(JsonValue* src, std::reflect::Value dst, int depth) {
    if (depth > 128) {
        return std::error("json::decode: Maximum recursion depth exceeded");
    }
    if (src == nullptr) {
        return std::error("json::decode: Source JsonValue is null");
    }
    if (!dst.can_set()) {
        return std::error("json::decode: Destination reflected value is not settable");
    }
    auto t = dst.rtype().unqual();
    auto k = t.kind();

    if (k == std::reflect::Kind::NullPtr) {
        if (src.kind != JsonKind::Null) {
            return std::error("json::decode: Expected null");
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Option) {
        if (src.kind == JsonKind::Null) {
            dst.opt_set_none();
            return std::ok(true);
        }
        if (!dst.opt_set_some_zero()) {
            return std::error("json::decode: Failed to initialize Option value");
        }
        auto inner = dst.elem();
        auto innerRes = json_decode_reflect_impl(src, inner, depth + 1);
        if (innerRes.is_error()) {
            dst.opt_set_none();
            return innerRes;
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Ref) {
        if (src.kind == JsonKind::Null) {
            dst.set(std::reflect::zero_of(t));
            return std::ok(true);
        }
        if (dst.is_nil()) {
            if (!dst.alloc()) {
                return std::error("json::decode: Failed to allocate Ref<T> target");
            }
        }
        return json_decode_reflect_impl(src, dst.elem(), depth + 1);
    }
    if (k == std::reflect::Kind::Pointer) {
        if (src.kind == JsonKind::Null) {
            dst.set(std::reflect::zero_of(t));
            return std::ok(true);
        }
        if (t.is_cstr()) {
            if (src.kind != JsonKind::String) {
                return std::error("json::decode: Expected string or null for const char*");
            }
            if (!dst.set_string(src.str_val.c_str())) {
                return std::error("json::decode: Failed to set const char*");
            }
            return std::ok(true);
        }
        if (dst.is_nil()) {
            return std::error("json::decode: Cannot decode non-null JSON into null raw pointer");
        }
        return json_decode_reflect_impl(src, dst.elem(), depth + 1);
    }
    if (k == std::reflect::Kind::Bool) {
        if (src.kind != JsonKind::Bool) {
            return std::error("json::decode: Expected boolean");
        }
        if (!dst.set_bool(src.bool_val)) {
            return std::error("json::decode: Failed to set bool");
        }
        return std::ok(true);
    }
    if (t.is_signed_int()) {
        if (src.kind != JsonKind::Number) {
            return std::error("json::decode: Expected integer number");
        }
        double d = src.num_val;
        if (!json_is_finite(d)) {
            return std::error("json::decode: Non-finite number");
        }
        long iv = d as long;
        if ((iv as double) != d) {
            return std::error("json::decode: Expected integer, got fractional number");
        }
        if (k == std::reflect::Kind::Char && (iv < (-128 as long) || iv > (127 as long))) {
            return std::error("json::decode: Integer out of char range");
        }
        if (k == std::reflect::Kind::Short && (iv < (-32768 as long) || iv > (32767 as long))) {
            return std::error("json::decode: Integer out of short range");
        }
        if (k == std::reflect::Kind::Int && (iv < (-2147483648 as long) || iv > (2147483647 as long))) {
            return std::error("json::decode: Integer out of int range");
        }
        if (!dst.set_int(iv)) {
            return std::error("json::decode: Failed to set signed integer");
        }
        return std::ok(true);
    }
    if (t.is_unsigned_int()) {
        if (src.kind != JsonKind::Number) {
            return std::error("json::decode: Expected unsigned integer number");
        }
        double d = src.num_val;
        if (!json_is_finite(d) || d < 0.0) {
            return std::error("json::decode: Expected non-negative integer");
        }
        ulong uv = d as ulong;
        if ((uv as double) != d) {
            return std::error("json::decode: Expected unsigned integer, got fractional number");
        }
        if (k == std::reflect::Kind::Uchar && uv > (255 as ulong)) {
            return std::error("json::decode: Integer out of uchar range");
        }
        if (k == std::reflect::Kind::Ushort && uv > (65535 as ulong)) {
            return std::error("json::decode: Integer out of ushort range");
        }
        if (k == std::reflect::Kind::Uint && uv > (4294967295 as ulong)) {
            return std::error("json::decode: Integer out of uint range");
        }
        if (!dst.set_uint(uv)) {
            return std::error("json::decode: Failed to set unsigned integer");
        }
        return std::ok(true);
    }
    if (t.is_float()) {
        if (src.kind != JsonKind::Number) {
            return std::error("json::decode: Expected number");
        }
        if (!dst.set_float(src.num_val)) {
            return std::error("json::decode: Failed to set floating-point number");
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::String) {
        if (src.kind != JsonKind::String) {
            return std::error("json::decode: Expected string");
        }
        if (!dst.set_string(src.str_val.c_str())) {
            return std::error("json::decode: Failed to set String");
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Enum) {
        if (src.kind == JsonKind::String) {
            if (!dst.set_enum_name(src.str_val.c_str())) {
                return std::error("json::decode: Unknown enum variant name");
            }
            return std::ok(true);
        }
        if (src.kind == JsonKind::Number) {
            double d = src.num_val;
            if (!json_is_finite(d)) {
                return std::error("json::decode: Non-finite enum numeric value");
            }
            long iv = d as long;
            if ((iv as double) != d) {
                return std::error("json::decode: Expected integer for enum value");
            }
            if (t.enum_name_by_value(iv).is_none()) {
                return std::error("json::decode: Enum numeric value out of range");
            }
            if (!dst.set_enum_value(iv)) {
                return std::error("json::decode: Failed to set enum value");
            }
            return std::ok(true);
        }
        return std::error("json::decode: Expected string or integer for enum");
    }
    if (k == std::reflect::Kind::Array) {
        if (src.kind != JsonKind::Array) {
            return std::error("json::decode: Expected JSON array for fixed array");
        }
        int expected = dst.len();
        int actual = src.len();
        if (actual != expected) {
            return std::error("json::decode: Array length mismatch");
        }
        for (int i = 0; i < actual; i = i + 1) {
            auto optItem = src.at(i);
            if (optItem.is_none()) {
                return std::error("json::decode: Missing JSON array element");
            }
            JsonValue jitem = optItem.unwrap();
            auto res = json_decode_reflect_impl(&jitem, dst.index(i), depth + 1);
            if (res.is_error()) {
                return res;
            }
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Slice || k == std::reflect::Kind::List) {
        if (src.kind != JsonKind::Array) {
            return std::error("json::decode: Expected JSON array");
        }
        int count = src.len();
        if (!dst.resize(count)) {
            return std::error("json::decode: Failed to resize sequence");
        }
        for (int i = 0; i < count; i = i + 1) {
            auto optItem = src.at(i);
            if (optItem.is_none()) {
                return std::error("json::decode: Missing JSON array element");
            }
            JsonValue jitem = optItem.unwrap();
            auto res = json_decode_reflect_impl(&jitem, dst.index(i), depth + 1);
            if (res.is_error()) {
                return res;
            }
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Tuple) {
        if (src.kind != JsonKind::Array) {
            return std::error("json::decode: Expected JSON array for tuple");
        }
        int expected = dst.num_field();
        if (src.len() != expected) {
            return std::error("json::decode: Tuple arity mismatch");
        }
        for (int i = 0; i < expected; i = i + 1) {
            auto optItem = src.at(i);
            if (optItem.is_none()) {
                return std::error("json::decode: Missing tuple element");
            }
            JsonValue jitem = optItem.unwrap();
            auto res = json_decode_reflect_impl(&jitem, dst.field(i), depth + 1);
            if (res.is_error()) {
                return res;
            }
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Struct) {
        if (src.kind != JsonKind::Object) {
            return std::error("json::decode: Expected JSON object for struct");
        }
        int n = dst.num_field();
        for (int i = 0; i < n; i = i + 1) {
            const char* fname = dst.field_name(i);
            auto found = src.get(fname);
            if (found.is_some()) {
                JsonValue jfield = found.unwrap();
                auto fdst = dst.field(i);
                auto res = json_decode_reflect_impl(&jfield, fdst, depth + 1);
                if (res.is_error()) {
                    return res;
                }
            }
        }
        return std::ok(true);
    }
    if (k == std::reflect::Kind::Map) {
        if (src.kind != JsonKind::Object) {
            return std::error("json::decode: Expected JSON object for map");
        }
        auto keyT = t.key().unqual();
        if (!keyT.is_string() && !keyT.is_cstr()) {
            return std::error("json::decode: Map keys must be String or const char*");
        }
        auto existingKeys = dst.map_keys();
        for (int i = 0; i < existingKeys.length; i = i + 1) {
            dst.map_delete(existingKeys[i]);
        }
        if (src.keys == nullptr || src.items == nullptr) {
            return std::ok(true);
        }
        List<String>* ks = ptr(src.keys);
        List<JsonValue>* vs = ptr(src.items);
        String* kbuf = ks.data();
        JsonValue* vbuf = vs.data();
        auto valT = t.elem();
        for (int i = 0; i < ks.length; i = i + 1) {
            auto elemDst = std::reflect::new_of(valT);
            if (!elemDst.is_valid()) {
                return std::error("json::decode: Failed to allocate map value");
            }
            JsonValue jval = vbuf[i];
            auto valRes = json_decode_reflect_impl(&jval, elemDst, depth + 1);
            if (valRes.is_error()) {
                return valRes;
            }
            String kstr = kbuf[i];
            if (keyT.is_string()) {
                auto kval = std::reflect::value_of(kstr.clone());
                if (!dst.map_set(kval, elemDst)) {
                    return std::error("json::decode: Failed to insert map entry");
                }
            } else {
                auto kval = std::reflect::value_of(kstr.c_str());
                if (!dst.map_set(kval, elemDst)) {
                    return std::error("json::decode: Failed to insert map entry");
                }
            }
        }
        return std::ok(true);
    }
    return std::error("json::decode: Unsupported destination type");
}

Result<bool> std::json::from_json_reflect(JsonValue* src, std::reflect::Value dst) =>
    json_decode_reflect_impl(src, dst, 0);

Result<bool> std::json::from_json_into<T>(JsonValue* src, T* dst) {
    auto rv = std::reflect::value_of_ptr<T>(dst);
    if (!rv.is_valid()) {
        return std::error("json::decode: Destination pointer is null");
    }
    return json_decode_reflect_impl(src, rv, 0);
}

Result<T> std::json::from_json<T>(JsonValue* src) {
    auto slot = std::reflect::new_of<T>();
    if (!slot.is_valid()) {
        return std::error("json::decode: Cannot construct destination type");
    }
    auto res = json_decode_reflect_impl(src, slot, 0);
    if (res.is_error()) {
        return std::error(res.unwrap_err());
    }
    return std::ok(std::reflect::get_as<T>(slot));
}

Result<bool> std::json::decode_into<T>(const char* text, T* dst) {
    auto parsed = std::json::parse(text);
    if (parsed.is_error()) {
        return std::error(parsed.unwrap_err());
    }
    JsonValue jv = parsed.unwrap();
    return std::json::from_json_into<T>(&jv, dst);
}

Result<bool> std::json::decode_into<T>(String text, T* dst) =>
    std::json::decode_into<T>(text.c_str(), dst);

Result<T> std::json::decode<T>(const char* text) {
    auto parsed = std::json::parse(text);
    if (parsed.is_error()) {
        return std::error(parsed.unwrap_err());
    }
    JsonValue jv = parsed.unwrap();
    return std::json::from_json<T>(&jv);
}

Result<T> std::json::decode<T>(String text) =>
    std::json::decode<T>(text.c_str());

Result<bool> std::encoding::json::from_json_reflect(JsonValue* src, std::reflect::Value dst) =>
    std::json::from_json_reflect(src, dst);
Result<bool> std::encoding::json::from_json_into<T>(JsonValue* src, T* dst) =>
    std::json::from_json_into<T>(src, dst);
Result<T> std::encoding::json::from_json<T>(JsonValue* src) =>
    std::json::from_json<T>(src);
Result<bool> std::encoding::json::decode_into<T>(const char* text, T* dst) =>
    std::json::decode_into<T>(text, dst);
Result<bool> std::encoding::json::decode_into<T>(String text, T* dst) =>
    std::json::decode_into<T>(text.c_str(), dst);
Result<T> std::encoding::json::decode<T>(const char* text) =>
    std::json::decode<T>(text);
Result<T> std::encoding::json::decode<T>(String text) =>
    std::json::decode<T>(text.c_str());

Result<T> std::encoding::json_from_value<T>(JsonValue* src) =>
    std::json::from_json<T>(src);
Result<T> std::encoding::json_decode<T>(const char* text) =>
    std::json::decode<T>(text);
Result<T> std::encoding::json_decode<T>(String text) =>
    std::json::decode<T>(text.c_str());
Result<bool> std::encoding::json_decode_into<T>(const char* text, T* dst) =>
    std::json::decode_into<T>(text, dst);
Result<bool> std::encoding::json_decode_into<T>(String text, T* dst) =>
    std::json::decode_into<T>(text.c_str(), dst);
