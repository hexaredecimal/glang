import std.prelude;
import std.memory.rc;
import std.container.list;
import std.string.string;
import std.string.builder;
import std.string.len;
import std.option;
import std.result;

struct std::json {}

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
        char[64] numBuf;
        snprintf(&numBuf[0], 64, "%.15g", val.num_val);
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
        if (s.is_err()) {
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
            if (elem.is_err()) {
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
            if (keyRes.is_err()) {
                return std::error(keyRes.unwrap_err());
            }
            json_skip_ws(p);
            if (p.pos >= p.len || p.src[p.pos] != ':') {
                return std::error("json::parse: Expected ':' after object key");
            }
            p.pos = p.pos + 1;
            auto valRes = json_parse_value(p, depth + 1);
            if (valRes.is_err()) {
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
    if (res.is_err()) {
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

Result<JsonValue> JsonValue::parse(const char* text) =>
    std::json::parse(text);

Result<JsonValue> JsonValue::parse(String text) =>
    std::json::parse(text);

Result<JsonValue> parse_json(const char* text) => std::json::parse(text);
Result<JsonValue> parse_json(String text) => std::json::parse(text);
