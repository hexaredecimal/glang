import std.prelude;
import std.option;
import std.result;
import std.string;
import std.container.map;

/// JSON values, parsing, and serialization.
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

/// Extract a boolean from `v`, or `None`.
std::Option<bool> std::codec::json::as_bool(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonBool b -> some(b.value)
        default -> none<bool>()
    };

/// Extract a number from `v`, or `None`.
std::Option<double> std::codec::json::as_number(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonNumber n -> some(n.value)
        default -> none<double>()
    };

/// Extract a string from `v`, or `None`.
std::Option<std::string> std::codec::json::as_string(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonString s -> some(s.value)
        default -> none<std::string>()
    };

/// Extract an array slice from `v`, or `None`.
std::Option<std::codec::json::JsonValue[]> std::codec::json::as_array(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonArray arr -> some(arr.items)
        default -> none<std::codec::json::JsonValue[]>()
    };

/// Extract an object map from `v`, or `None`.
std::Option<std::codec::json::JsonValue[std::string]> std::codec::json::as_object(std::codec::json::JsonValue v) =>
    switch (v) {
        case std::codec::json::JsonObject obj -> some(obj.fields)
        default -> none<std::codec::json::JsonValue[std::string]>()
    };

/// Look up key `key` on a JSON object, returning `None` if not an object or key is absent.
std::Option<std::codec::json::JsonValue> std::codec::json::get_field(std::codec::json::JsonValue v, std::string key) {
    std::Option<std::codec::json::JsonValue[std::string]> obj_opt = std::codec::json::as_object(v);
    if (is_none(obj_opt)) {
        return none<std::codec::json::JsonValue>();
    }
    return get_opt(unwrap_option(obj_opt), key);
}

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
