import std.prelude;
import std.low;
import std.option;
import std.result;
import std.string;
import std.convert;
import std.container.map;

/// JSON values, parsing, reflection-based encoding/decoding, and serialization.
struct std::codec::json {}

struct std::codec::json::JsonNull {}
struct std::codec::json::JsonBool { bool value; }
struct std::codec::json::JsonNumber { double value; }
struct std::codec::json::JsonString { std::string value; }
struct std::codec::json::JsonArray { std::codec::json::JsonValue[] items; }
struct std::codec::json::JsonObject { std::codec::json::JsonValue[std::string] fields; }

/// A tagged union representing any JSON value.
union std::codec::json::JsonValue {
    std::codec::json::JsonNull,
    std::codec::json::JsonBool,
    std::codec::json::JsonNumber,
    std::codec::json::JsonString,
    std::codec::json::JsonArray,
    std::codec::json::JsonObject
};

/// Construct a JSON `null` value.
std::codec::json::JsonValue std::codec::json::null() {
    std::codec::json::JsonValue v = std::codec::json::JsonNull{};
    return v;
}

/// Construct a JSON boolean value.
std::codec::json::JsonValue std::codec::json::bool_val(bool b) {
    std::codec::json::JsonValue v = std::codec::json::JsonBool{value: b};
    return v;
}

/// Construct a JSON numeric value.
std::codec::json::JsonValue std::codec::json::number_val(double n) {
    std::codec::json::JsonValue v = std::codec::json::JsonNumber{value: n};
    return v;
}

/// Construct a JSON integer value as a `JsonNumber`.
std::codec::json::JsonValue std::codec::json::int_val(long n) =>
    std::codec::json::number_val(n as double);

/// Construct a JSON string value.
std::codec::json::JsonValue std::codec::json::string_val(std::string s) {
    std::codec::json::JsonValue v = std::codec::json::JsonString{value: s};
    return v;
}

/// Construct a JSON array value.
std::codec::json::JsonValue std::codec::json::array_val(std::codec::json::JsonValue[] items) {
    std::codec::json::JsonValue v = std::codec::json::JsonArray{items: items};
    return v;
}

/// Construct a JSON object value.
std::codec::json::JsonValue std::codec::json::object_val(std::codec::json::JsonValue[std::string] fields) {
    std::codec::json::JsonValue v = std::codec::json::JsonObject{fields: fields};
    return v;
}

/// Report whether `v` is JSON `null`.
bool std::codec::json::is_null(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonNull{} -> true
        default -> false
    };

bool std::codec::json::is_bool(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonBool{} -> true
        default -> false
    };

bool std::codec::json::is_number(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonNumber{} -> true
        default -> false
    };

bool std::codec::json::is_string(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonString{} -> true
        default -> false
    };

bool std::codec::json::is_array(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonArray{} -> true
        default -> false
    };

bool std::codec::json::is_object(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonObject{} -> true
        default -> false
    };

bool std::codec::json::JsonValue::is_null(std::codec::json::JsonValue self) =>
    std::codec::json::is_null(self);
bool std::codec::json::JsonValue::is_bool(std::codec::json::JsonValue self) =>
    std::codec::json::is_bool(self);
bool std::codec::json::JsonValue::is_number(std::codec::json::JsonValue self) =>
    std::codec::json::is_number(self);
bool std::codec::json::JsonValue::is_string(std::codec::json::JsonValue self) =>
    std::codec::json::is_string(self);
bool std::codec::json::JsonValue::is_array(std::codec::json::JsonValue self) =>
    std::codec::json::is_array(self);
bool std::codec::json::JsonValue::is_object(std::codec::json::JsonValue self) =>
    std::codec::json::is_object(self);

/// Extract a boolean from `v`, or `None`.
std::Option<bool> std::codec::json::as_bool(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonBool b -> some(b.value)
        default -> none<bool>()
    };

std::Option<bool> std::codec::json::JsonValue::as_bool(std::codec::json::JsonValue self) =>
    std::codec::json::as_bool(self);

/// Extract a number from `v`, or `None`.
std::Option<double> std::codec::json::as_number(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonNumber n -> some(n.value)
        default -> none<double>()
    };

std::Option<double> std::codec::json::JsonValue::as_number(std::codec::json::JsonValue self) =>
    std::codec::json::as_number(self);

/// Extract a 64-bit integer (`long`) from `v` if `v` is an integral JSON number, or `None`.
std::Option<long> std::codec::json::as_long(std::codec::json::JsonValue v) {
    std::Option<double> n_opt = std::codec::json::as_number(v);
    if (is_none(n_opt)) {
        return none<long>();
    }
    double d = unwrap_option(n_opt);
    bool valid_int = std::low::asm<bool>(
        "func() bool { if d != d || d < -9223372036854775808.0 || d >= 9223372036854775808.0 { return false }; return float64(int64(d)) == d }()"
    );
    if (!valid_int) {
        return none<long>();
    }
    return some(std::low::asm<long>("int64(d)"));
}

std::Option<long> std::codec::json::JsonValue::as_long(std::codec::json::JsonValue self) =>
    std::codec::json::as_long(self);

/// Extract a 32-bit integer (`int`) from `v` if `v` is an integral JSON number in range, or `None`.
std::Option<int> std::codec::json::as_int(std::codec::json::JsonValue v) {
    std::Option<long> l_opt = std::codec::json::as_long(v);
    if (is_none(l_opt)) {
        return none<int>();
    }
    long lv = unwrap_option(l_opt);
    if (lv < (-2147483647 - 1) as long || lv > (2147483647 as long)) {
        return none<int>();
    }
    return some(lv as int);
}

std::Option<int> std::codec::json::JsonValue::as_int(std::codec::json::JsonValue self) =>
    std::codec::json::as_int(self);

/// Extract a string from `v`, or `None`.
std::Option<std::string> std::codec::json::as_string(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonString s -> some(s.value)
        default -> none<std::string>()
    };

std::Option<std::string> std::codec::json::JsonValue::as_string(std::codec::json::JsonValue self) =>
    std::codec::json::as_string(self);

/// Extract an array slice from `v`, or `None`.
std::Option<std::codec::json::JsonValue[]> std::codec::json::as_array(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonArray arr -> some(arr.items)
        default -> none<std::codec::json::JsonValue[]>()
    };

std::Option<std::codec::json::JsonValue[]> std::codec::json::JsonValue::as_array(std::codec::json::JsonValue self) =>
    std::codec::json::as_array(self);

/// Extract an object map from `v`, or `None`.
std::Option<std::codec::json::JsonValue[std::string]> std::codec::json::as_object(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonObject obj -> some(obj.fields)
        default -> none<std::codec::json::JsonValue[std::string]>()
    };

std::Option<std::codec::json::JsonValue[std::string]> std::codec::json::JsonValue::as_object(std::codec::json::JsonValue self) =>
    std::codec::json::as_object(self);

/// Look up key `key` on a JSON object, returning `None` if not an object or key is absent.
std::Option<std::codec::json::JsonValue> std::codec::json::get_field(std::codec::json::JsonValue v, std::string key) {
    std::Option<std::codec::json::JsonValue[std::string]> obj_opt = std::codec::json::as_object(v);
    if (is_none(obj_opt)) {
        return none<std::codec::json::JsonValue>();
    }
    return get_opt(unwrap_option(obj_opt), key);
}

std::Option<std::codec::json::JsonValue> std::codec::json::JsonValue::get_field(std::codec::json::JsonValue self, std::string key) =>
    std::codec::json::get_field(self, key);

std::Option<std::codec::json::JsonValue> std::codec::json::JsonValue::get(std::codec::json::JsonValue self, std::string key) =>
    std::codec::json::get_field(self, key);

bool std::codec::json::JsonValue::has_field(std::codec::json::JsonValue self, std::string key) =>
    is_some(std::codec::json::get_field(self, key));

/// Look up element `idx` on a JSON array, returning `None` if not an array or out of bounds.
std::Option<std::codec::json::JsonValue> std::codec::json::get_index(std::codec::json::JsonValue v, int idx) {
    std::Option<std::codec::json::JsonValue[]> arr_opt = std::codec::json::as_array(v);
    if (is_none(arr_opt)) {
        return none<std::codec::json::JsonValue>();
    }
    std::codec::json::JsonValue[] items = unwrap_option(arr_opt);
    if (idx < 0 || idx >= items.length) {
        return none<std::codec::json::JsonValue>();
    }
    return some(items[idx]);
}

std::Option<std::codec::json::JsonValue> std::codec::json::JsonValue::get_index(std::codec::json::JsonValue self, int idx) =>
    std::codec::json::get_index(self, idx);

std::Option<std::codec::json::JsonValue> std::codec::json::JsonValue::at(std::codec::json::JsonValue self, int idx) =>
    std::codec::json::get_index(self, idx);

/// Navigate nested objects/arrays via dot-separated `path` (e.g. `"user.tags.0"`).
std::Option<std::codec::json::JsonValue> std::codec::json::JsonValue::at_path(std::codec::json::JsonValue self, std::string path) {
    if (is_empty(path)) {
        return some(self);
    }
    std::string[] parts = std::string::split(path, ".");
    std::codec::json::JsonValue cur = self;
    for (int i = 0; i < parts.length; i += 1) {
        std::string seg = parts[i];
        if (cur.is_object()) {
            std::Option<std::codec::json::JsonValue> next = cur.get_field(seg);
            if (is_none(next)) {
                return none<std::codec::json::JsonValue>();
            }
            cur = unwrap_option(next);
        } else if (cur.is_array()) {
            std::Result<int> idx_res = std::convert::parse_int(seg);
            if (is_error(idx_res)) {
                return none<std::codec::json::JsonValue>();
            }
            std::Option<std::codec::json::JsonValue> next = cur.get_index(unwrap(idx_res));
            if (is_none(next)) {
                return none<std::codec::json::JsonValue>();
            }
            cur = unwrap_option(next);
        } else {
            return none<std::codec::json::JsonValue>();
        }
    }
    return some(cur);
}

std::Option<std::string> std::codec::json::JsonValue::get_string(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<std::string>();
    }
    return unwrap_option(fv).as_string();
}

std::Option<int> std::codec::json::JsonValue::get_int(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<int>();
    }
    return unwrap_option(fv).as_int();
}

std::Option<long> std::codec::json::JsonValue::get_long(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<long>();
    }
    return unwrap_option(fv).as_long();
}

std::Option<double> std::codec::json::JsonValue::get_number(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<double>();
    }
    return unwrap_option(fv).as_number();
}

std::Option<bool> std::codec::json::JsonValue::get_bool(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<bool>();
    }
    return unwrap_option(fv).as_bool();
}

std::Option<std::codec::json::JsonValue[]> std::codec::json::JsonValue::get_array(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<std::codec::json::JsonValue[]>();
    }
    return unwrap_option(fv).as_array();
}

std::Option<std::codec::json::JsonValue[std::string]> std::codec::json::JsonValue::get_object(std::codec::json::JsonValue self, std::string key) {
    std::Option<std::codec::json::JsonValue> fv = self.get_field(key);
    if (is_none(fv)) {
        return none<std::codec::json::JsonValue[std::string]>();
    }
    return unwrap_option(fv).as_object();
}

/// Look up required `key` on a JSON object, returning `Err` if not an object or absent.
std::Result<std::codec::json::JsonValue> std::codec::json::JsonValue::require_field(std::codec::json::JsonValue self, std::string key) {
    if (!self.is_object()) {
        return err<std::codec::json::JsonValue>("codec::json: expected JSON object when reading field '" + key + "'");
    }
    return ok_or(self.get_field(key), "codec::json: missing required field '" + key + "'");
}

std::Result<bool> std::codec::json::JsonValue::expect_bool(std::codec::json::JsonValue self) =>
    ok_or(self.as_bool(), "codec::json: expected boolean");

std::Result<double> std::codec::json::JsonValue::expect_number(std::codec::json::JsonValue self) =>
    ok_or(self.as_number(), "codec::json: expected number");

std::Result<long> std::codec::json::JsonValue::expect_long(std::codec::json::JsonValue self) =>
    ok_or(self.as_long(), "codec::json: expected 64-bit integer");

std::Result<int> std::codec::json::JsonValue::expect_int(std::codec::json::JsonValue self) =>
    ok_or(self.as_int(), "codec::json: expected 32-bit integer");

std::Result<std::string> std::codec::json::JsonValue::expect_string(std::codec::json::JsonValue self) =>
    ok_or(self.as_string(), "codec::json: expected string");

std::Result<std::codec::json::JsonValue[]> std::codec::json::JsonValue::expect_array(std::codec::json::JsonValue self) =>
    ok_or(self.as_array(), "codec::json: expected array");

std::Result<std::codec::json::JsonValue[std::string]> std::codec::json::JsonValue::expect_object(std::codec::json::JsonValue self) =>
    ok_or(self.as_object(), "codec::json: expected object");
