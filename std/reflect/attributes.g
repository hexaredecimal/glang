import std.prelude;
import std.container.list;
import std.container.map;
import std.memory.rc;
import std.option;
import std.string.compare;

struct Reflect {}

enum Reflect::ValueKind {
    Null,
    Bool,
    Int,
    Float,
    String,
    Object
}

struct Reflect::Value {
    Reflect::ValueKind kind;
    bool bool_val;
    long int_val;
    double float_val;
    const char* string_val;
    Box<Reflect::Value>[const char*] fields;
    List<const char*> field_names;
}

struct Reflect::AttributeField {
    const char* name;
}

struct Reflect::Attribute {
    type Field = Reflect::AttributeField;
    const char* name;
    Reflect::AttributeField[] fields;
}

struct Reflect::AttributeInfo {
    const char* name;
    const char* target_name;
    bool is_function;
    void* function_ptr;
    Reflect::Value data;
}

[[extern]]
List<Reflect::AttributeInfo> __reflect_all_attributes();

Reflect::Value Reflect::Value::null() {
    Reflect::Value v;
    v.kind = Reflect::ValueKind::Null;
    return v;
}

Reflect::Value Reflect::Value::from_bool(bool value) {
    Reflect::Value v;
    v.kind = Reflect::ValueKind::Bool;
    v.bool_val = value;
    return v;
}

Reflect::Value Reflect::Value::from_int(long value) {
    Reflect::Value v;
    v.kind = Reflect::ValueKind::Int;
    v.int_val = value;
    return v;
}

Reflect::Value Reflect::Value::from_float(double value) {
    Reflect::Value v;
    v.kind = Reflect::ValueKind::Float;
    v.float_val = value;
    return v;
}

Reflect::Value Reflect::Value::from_string(const char* value) {
    Reflect::Value v;
    v.kind = Reflect::ValueKind::String;
    v.string_val = value;
    return v;
}

Reflect::Value Reflect::Value::object() {
    Reflect::Value v;
    v.kind = Reflect::ValueKind::Object;
    return v;
}

void Reflect::Value::set(Reflect::Value* self, const char* key, Reflect::Value value) {
    if (self == nullptr || key == nullptr) {
        return;
    }
    self.kind = Reflect::ValueKind::Object;
    auto (existing, found) = self.fields[key];
    if (!found) {
        self.field_names.push(key);
    }
    self.fields[key] = Box<Reflect::Value>::from(value);
}

bool has(Reflect::Value val, const char* key) {
    if (val.kind != Reflect::ValueKind::Object || key == nullptr) {
        return false;
    }
    auto (boxed, ok) = val.fields[key];
    return ok && boxed != nullptr;
}

Reflect::Value get(Reflect::Value val, const char* key) {
    if (val.kind != Reflect::ValueKind::Object || key == nullptr) {
        return Reflect::Value::null();
    }
    auto (boxed, ok) = val.fields[key];
    if (!ok || boxed == nullptr) {
        return Reflect::Value::null();
    }
    return *boxed;
}

std::Option<Reflect::Value> get_opt(Reflect::Value val, const char* key) {
    if (!has(val, key)) {
        return std::none();
    }
    return std::some(get(val, key));
}

List<const char*> keys(Reflect::Value val) => val.field_names;

int size(Reflect::Value val) {
    if (val.kind != Reflect::ValueKind::Object) {
        return 0;
    }
    return val.field_names.length;
}

bool is_null(Reflect::Value val) => val.kind == Reflect::ValueKind::Null;
bool is_bool(Reflect::Value val) => val.kind == Reflect::ValueKind::Bool;
bool is_int(Reflect::Value val) => val.kind == Reflect::ValueKind::Int;
bool is_float(Reflect::Value val) => val.kind == Reflect::ValueKind::Float;
bool is_string(Reflect::Value val) => val.kind == Reflect::ValueKind::String;
bool is_object(Reflect::Value val) => val.kind == Reflect::ValueKind::Object;

bool as_bool(Reflect::Value val) => val.bool_val;
bool as_bool_or(Reflect::Value val, bool fallback) {
    if (val.kind == Reflect::ValueKind::Bool) {
        return val.bool_val;
    }
    return fallback;
}

int as_int(Reflect::Value val) => val.int_val as int;
int as_int_or(Reflect::Value val, int fallback) {
    if (val.kind == Reflect::ValueKind::Int) {
        return val.int_val as int;
    }
    return fallback;
}

long as_long(Reflect::Value val) => val.int_val;
long as_long_or(Reflect::Value val, long fallback) {
    if (val.kind == Reflect::ValueKind::Int) {
        return val.int_val;
    }
    return fallback;
}

double as_float(Reflect::Value val) {
    if (val.kind == Reflect::ValueKind::Float) {
        return val.float_val;
    }
    if (val.kind == Reflect::ValueKind::Int) {
        return val.int_val as double;
    }
    return 0.0;
}

double as_double(Reflect::Value val) => as_float(val);

double as_double_or(Reflect::Value val, double fallback) {
    if (val.kind == Reflect::ValueKind::Float) {
        return val.float_val;
    }
    if (val.kind == Reflect::ValueKind::Int) {
        return val.int_val as double;
    }
    return fallback;
}

const char* as_string(Reflect::Value val) {
    if (val.string_val == nullptr) {
        return "";
    }
    return val.string_val;
}

const char* as_string_or(Reflect::Value val, const char* fallback) {
    if (val.kind == Reflect::ValueKind::String && val.string_val != nullptr) {
        return val.string_val;
    }
    return fallback;
}

List<Reflect::AttributeInfo> Reflect::get_attributes() => __reflect_all_attributes();

List<Reflect::AttributeInfo> Reflect::get_attributes(Reflect::Attribute query) {
    auto all = __reflect_all_attributes();
    auto matched = List<Reflect::AttributeInfo>::new();
    for (int i = 0; i < all.length; ++i) {
        Reflect::AttributeInfo item = all[i];
        if (query.name != nullptr && !std::string::is_empty(query.name)) {
            if (!std::string::equals_ignore_case(item.name, query.name)) {
                continue;
            }
        }
        bool hasAllFields = true;
        for (int f = 0; f < query.fields.length; ++f) {
            const char* fieldName = query.fields[f].name;
            if (fieldName != nullptr && !has(item.data, fieldName)) {
                hasAllFields = false;
                break;
            }
        }
        if (hasAllFields) {
            matched.push(item);
        }
    }
    return matched;
}
