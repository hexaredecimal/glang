import std.prelude;
import std.option;
import std.result;
import std.binary;
import std.unicode.utf8;
import std.string;
import std.convert;
import std.container.map;
import std.algo.sort;

/// Pure Glang JSON parser, DOM representation, and serializer modeled on Go's `encoding/json` and Rust's `serde_json`.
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

struct std::codec::json::Parser {
    std::string input;
    int pos;
    int depth;
}

void skip_json_ws(std::codec::json::Parser* p) {
    while (p.pos < p.input.length) {
        int b = p.input[p.pos] as int;
        if (b == 32 || b == 9 || b == 10 || b == 13) {
            p.pos += 1;
        } else {
            break;
        }
    }
}

int parse_hex4(std::string s, int off) {
    if (off + 4 > s.length) {
        return -1;
    }
    int acc = 0;
    for (int i = 0; i < 4; i += 1) {
        int ch = s[off + i] as int;
        int d = -1;
        if (ch >= 48 && ch <= 57) {
            d = ch - 48;
        } else if (ch >= 97 && ch <= 102) {
            d = ch - 97 + 10;
        } else if (ch >= 65 && ch <= 70) {
            d = ch - 65 + 10;
        }
        if (d < 0) {
            return -1;
        }
        acc = (acc << 4) | d;
    }
    return acc;
}

std::Result<std::string> parse_json_string(std::codec::json::Parser* p) {
    if (p.pos >= p.input.length || (p.input[p.pos] as int) != 34) {
        return err<std::string>("codec::json: expected '\"'");
    }
    p.pos += 1;
    uchar[] out = [];
    while (p.pos < p.input.length) {
        int b = p.input[p.pos] as int;
        if (b == 34) {
            p.pos += 1;
            return ok(std::binary::from_bytes(out));
        }
        if (b >= 0 && b < 32) {
            return err<std::string>("codec::json: unescaped control character in string");
        }
        if (b != 92) {
            if (b < 128) {
                out = __go_append(out, b as uchar);
                p.pos += 1;
            } else {
                auto d = std::unicode::utf8::decode_rune_at(p.input, p.pos);
                out = std::unicode::utf8::append_rune(out, d.0);
                p.pos += d.1;
            }
            continue;
        }
        p.pos += 1;
        if (p.pos >= p.input.length) {
            return err<std::string>("codec::json: unterminated escape sequence");
        }
        int esc = p.input[p.pos] as int;
        p.pos += 1;
        if (esc == 34 || esc == 92 || esc == 47) {
            out = __go_append(out, esc as uchar);
            continue;
        }
        if (esc == 98) { out = __go_append(out, 8 as uchar); continue; }
        if (esc == 102) { out = __go_append(out, 12 as uchar); continue; }
        if (esc == 110) { out = __go_append(out, 10 as uchar); continue; }
        if (esc == 114) { out = __go_append(out, 13 as uchar); continue; }
        if (esc == 116) { out = __go_append(out, 9 as uchar); continue; }
        if (esc == 117) {
            int cp = parse_hex4(p.input, p.pos);
            if (cp < 0) {
                return err<std::string>("codec::json: invalid \\u escape");
            }
            p.pos += 4;
            // Handle UTF-16 surrogate pair
            if (cp >= 55296 && cp <= 56319) {
                if (p.pos + 6 <= p.input.length && (p.input[p.pos] as int) == 92 &&
                    (p.input[p.pos + 1] as int) == 117) {
                    int low = parse_hex4(p.input, p.pos + 2);
                    if (low >= 56320 && low <= 57343) {
                        p.pos += 6;
                        int combined = 65536 + (((cp - 55296) << 10) | (low - 56320));
                        out = std::unicode::utf8::append_rune(out, combined as char);
                        continue;
                    }
                }
                out = std::unicode::utf8::append_rune(out, std::unicode::utf8::rune_error());
                continue;
            }
            if (cp >= 56320 && cp <= 57343) {
                out = std::unicode::utf8::append_rune(out, std::unicode::utf8::rune_error());
                continue;
            }
            out = std::unicode::utf8::append_rune(out, cp as char);
            continue;
        }
        return err<std::string>("codec::json: invalid escape sequence");
    }
    return err<std::string>("codec::json: unterminated string literal");
}

std::Result<std::codec::json::JsonValue> parse_json_number(std::codec::json::Parser* p) {
    int start = p.pos;
    if (p.pos < p.input.length && (p.input[p.pos] as int) == 45) {
        p.pos += 1;
    }
    if (p.pos >= p.input.length) {
        return err<std::codec::json::JsonValue>("codec::json: invalid number");
    }
    if ((p.input[p.pos] as int) == 48) {
        p.pos += 1;
    } else if ((p.input[p.pos] as int) >= 49 && (p.input[p.pos] as int) <= 57) {
        while (p.pos < p.input.length && (p.input[p.pos] as int) >= 48 && (p.input[p.pos] as int) <= 57) {
            p.pos += 1;
        }
    } else {
        return err<std::codec::json::JsonValue>("codec::json: invalid number");
    }

    if (p.pos < p.input.length && (p.input[p.pos] as int) == 46) {
        p.pos += 1;
        if (p.pos >= p.input.length || (p.input[p.pos] as int) < 48 || (p.input[p.pos] as int) > 57) {
            return err<std::codec::json::JsonValue>("codec::json: invalid fraction in number");
        }
        while (p.pos < p.input.length && (p.input[p.pos] as int) >= 48 && (p.input[p.pos] as int) <= 57) {
            p.pos += 1;
        }
    }

    if (p.pos < p.input.length && ((p.input[p.pos] as int) == 101 || (p.input[p.pos] as int) == 69)) {
        p.pos += 1;
        if (p.pos < p.input.length && ((p.input[p.pos] as int) == 43 || (p.input[p.pos] as int) == 45)) {
            p.pos += 1;
        }
        if (p.pos >= p.input.length || (p.input[p.pos] as int) < 48 || (p.input[p.pos] as int) > 57) {
            return err<std::codec::json::JsonValue>("codec::json: invalid exponent in number");
        }
        while (p.pos < p.input.length && (p.input[p.pos] as int) >= 48 && (p.input[p.pos] as int) <= 57) {
            p.pos += 1;
        }
    }

    std::string raw = p.input[start..p.pos];
    std::Result<double> num = std::convert::parse_double(raw);
    if (is_error(num)) {
        return err<std::codec::json::JsonValue>(unwrap_errornum));
    }
    return ok(std::codec::json::number_val(unwrap(num)));
}

std::Result<std::codec::json::JsonValue> parse_json_array(std::codec::json::Parser* p) {
    p.pos += 1; // skip '['
    skip_json_ws(p);
    std::codec::json::JsonValue[] items = [];
    if (p.pos < p.input.length && (p.input[p.pos] as int) == 93) {
        p.pos += 1;
        return ok(std::codec::json::array_val(items));
    }
    while (true) {
        skip_json_ws(p);
        std::Result<std::codec::json::JsonValue> elem = parse_json_value(p);
        if (is_error(elem)) {
            return elem;
        }
        items = __go_append(items, unwrap(elem));
        skip_json_ws(p);
        if (p.pos >= p.input.length) {
            return err<std::codec::json::JsonValue>("codec::json: unterminated array");
        }
        int next = p.input[p.pos] as int;
        if (next == 93) {
            p.pos += 1;
            break;
        }
        if (next != 44) {
            return err<std::codec::json::JsonValue>("codec::json: expected ',' or ']' in array");
        }
        p.pos += 1;
    }
    return ok(std::codec::json::array_val(items));
}

std::Result<std::codec::json::JsonValue> parse_json_object(std::codec::json::Parser* p) {
    p.pos += 1; // skip '{'
    skip_json_ws(p);
    std::codec::json::JsonValue[std::string] fields = [:];
    if (p.pos < p.input.length && (p.input[p.pos] as int) == 125) {
        p.pos += 1;
        return ok(std::codec::json::object_val(fields));
    }
    while (true) {
        skip_json_ws(p);
        std::Result<std::string> key_res = parse_json_string(p);
        if (is_error(key_res)) {
            return err<std::codec::json::JsonValue>(unwrap_errorkey_res));
        }
        std::string key = unwrap(key_res);
        skip_json_ws(p);
        if (p.pos >= p.input.length || (p.input[p.pos] as int) != 58) {
            return err<std::codec::json::JsonValue>("codec::json: expected ':' after object key");
        }
        p.pos += 1;
        skip_json_ws(p);
        std::Result<std::codec::json::JsonValue> val_res = parse_json_value(p);
        if (is_error(val_res)) {
            return val_res;
        }
        set(&fields, key, unwrap(val_res));
        skip_json_ws(p);
        if (p.pos >= p.input.length) {
            return err<std::codec::json::JsonValue>("codec::json: unterminated object");
        }
        int next = p.input[p.pos] as int;
        if (next == 125) {
            p.pos += 1;
            break;
        }
        if (next != 44) {
            return err<std::codec::json::JsonValue>("codec::json: expected ',' or '}' in object");
        }
        p.pos += 1;
    }
    return ok(std::codec::json::object_val(fields));
}

std::Result<std::codec::json::JsonValue> parse_json_value(std::codec::json::Parser* p) {
    skip_json_ws(p);
    if (p.pos >= p.input.length) {
        return err<std::codec::json::JsonValue>("codec::json: unexpected end of input");
    }
    if (p.depth > 512) {
        return err<std::codec::json::JsonValue>("codec::json: maximum nesting depth exceeded");
    }
    int c = p.input[p.pos] as int;
    if (c == 34) {
        std::Result<std::string> s = parse_json_string(p);
        if (is_error(s)) {
            return err<std::codec::json::JsonValue>(unwrap_errors));
        }
        return ok(std::codec::json::string_val(unwrap(s)));
    }
    if (c == 123) {
        p.depth += 1;
        std::Result<std::codec::json::JsonValue> obj = parse_json_object(p);
        p.depth -= 1;
        return obj;
    }
    if (c == 91) {
        p.depth += 1;
        std::Result<std::codec::json::JsonValue> arr = parse_json_array(p);
        p.depth -= 1;
        return arr;
    }
    if (c == 116 && p.pos + 4 <= p.input.length && p.input[p.pos..p.pos + 4] == "true") {
        p.pos += 4;
        return ok(std::codec::json::bool_val(true));
    }
    if (c == 102 && p.pos + 5 <= p.input.length && p.input[p.pos..p.pos + 5] == "false") {
        p.pos += 5;
        return ok(std::codec::json::bool_val(false));
    }
    if (c == 110 && p.pos + 4 <= p.input.length && p.input[p.pos..p.pos + 4] == "null") {
        p.pos += 4;
        return ok(std::codec::json::null());
    }
    if (c == 45 || (c >= 48 && c <= 57)) {
        return parse_json_number(p);
    }
    return err<std::codec::json::JsonValue>("codec::json: unexpected character");
}

/// Parse JSON text into a `JsonValue`, returning `Err` on malformed input.
std::Result<std::codec::json::JsonValue> std::codec::json::parse(std::string input) {
    std::codec::json::Parser p = std::codec::json::Parser{input: input, pos: 0, depth: 0};
    std::Result<std::codec::json::JsonValue> res = parse_json_value(&p);
    if (is_error(res)) {
        return res;
    }
    skip_json_ws(&p);
    if (p.pos != p.input.length) {
        return err<std::codec::json::JsonValue>("codec::json: unexpected trailing data");
    }
    return res;
}

uchar json_hex_lower(int v) {
    if (v < 10) {
        return (48 + v) as uchar;
    }
    return (97 + v - 10) as uchar;
}

void write_json_string(uchar[]* out, std::string s) {
    *out = __go_append(*out, 34 as uchar);
    for (int i = 0; i < s.length; i += 1) {
        int b = s[i] as int;
        if (b == 34) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 34 as uchar);
        } else if (b == 92) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 92 as uchar);
        } else if (b == 8) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 98 as uchar);
        } else if (b == 12) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 102 as uchar);
        } else if (b == 10) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 110 as uchar);
        } else if (b == 13) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 114 as uchar);
        } else if (b == 9) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 116 as uchar);
        } else if (b >= 0 && b < 32) {
            *out = __go_append(*out, 92 as uchar);
            *out = __go_append(*out, 117 as uchar);
            *out = __go_append(*out, 48 as uchar);
            *out = __go_append(*out, 48 as uchar);
            *out = __go_append(*out, json_hex_lower((b >> 4) & 15));
            *out = __go_append(*out, json_hex_lower(b & 15));
        } else {
            *out = __go_append(*out, b as uchar);
        }
    }
    *out = __go_append(*out, 34 as uchar);
}

void write_str_bytes(uchar[]* out, std::string s) {
    for (int i = 0; i < s.length; i += 1) {
        *out = __go_append(*out, s[i]);
    }
}

void write_json_value(uchar[]* out, std::codec::json::JsonValue val, std::string indent, int depth) {
    bool pretty = indent.length > 0;
    if (std::codec::json::is_null(val)) {
        write_str_bytes(out, "null");
        return;
    }
    std::Option<bool> b_opt = std::codec::json::as_bool(val);
    if (is_some(b_opt)) {
        if (unwrap_option(b_opt)) {
            write_str_bytes(out, "true");
        } else {
            write_str_bytes(out, "false");
        }
        return;
    }
    std::Option<double> num_opt = std::codec::json::as_number(val);
    if (is_some(num_opt)) {
        double num = unwrap_option(num_opt);
        if (num != num) {
            write_str_bytes(out, "null");
        } else {
            write_str_bytes(out, std::convert::format_float(num));
        }
        return;
    }
    std::Option<std::string> str_opt = std::codec::json::as_string(val);
    if (is_some(str_opt)) {
        write_json_string(out, unwrap_option(str_opt));
        return;
    }
    std::Option<std::codec::json::JsonValue[]> arr_opt = std::codec::json::as_array(val);
    if (is_some(arr_opt)) {
        std::codec::json::JsonValue[] items = unwrap_option(arr_opt);
        *out = __go_append(*out, 91 as uchar);
        if (items.length > 0) {
            for (int i = 0; i < items.length; i += 1) {
                if (i > 0) {
                    *out = __go_append(*out, 44 as uchar);
                }
                if (pretty) {
                    *out = __go_append(*out, 10 as uchar);
                    for (int k = 0; k < depth + 1; k += 1) {
                        write_str_bytes(out, indent);
                    }
                }
                write_json_value(out, items[i], indent, depth + 1);
            }
            if (pretty) {
                *out = __go_append(*out, 10 as uchar);
                for (int k = 0; k < depth; k += 1) {
                    write_str_bytes(out, indent);
                }
            }
        }
        *out = __go_append(*out, 93 as uchar);
        return;
    }
    std::Option<std::codec::json::JsonValue[std::string]> obj_opt = std::codec::json::as_object(val);
    if (is_some(obj_opt)) {
        std::codec::json::JsonValue[std::string] fields = unwrap_option(obj_opt);
        std::string[] ks = keys(fields);
        sort_strings(ks);
        *out = __go_append(*out, 123 as uchar);
        if (ks.length > 0) {
            for (int i = 0; i < ks.length; i += 1) {
                if (i > 0) {
                    *out = __go_append(*out, 44 as uchar);
                }
                if (pretty) {
                    *out = __go_append(*out, 10 as uchar);
                    for (int k = 0; k < depth + 1; k += 1) {
                        write_str_bytes(out, indent);
                    }
                }
                write_json_string(out, ks[i]);
                *out = __go_append(*out, 58 as uchar);
                if (pretty) {
                    *out = __go_append(*out, 32 as uchar);
                }
                write_json_value(out, get(fields, ks[i]), indent, depth + 1);
            }
            if (pretty) {
                *out = __go_append(*out, 10 as uchar);
                for (int k = 0; k < depth; k += 1) {
                    write_str_bytes(out, indent);
                }
            }
        }
        *out = __go_append(*out, 125 as uchar);
        return;
    }
    write_str_bytes(out, "null");
}

/// Serialize a `JsonValue` to compact JSON text (with sorted object keys).
std::string std::codec::json::stringify(std::codec::json::JsonValue val) {
    uchar[] out = [];
    write_json_value(&out, val, "", 0);
    return std::binary::from_bytes(out);
}

/// Serialize a `JsonValue` to indented, human-readable JSON text.
std::string std::codec::json::stringify_pretty(std::codec::json::JsonValue val, std::string indent) {
    uchar[] out = [];
    write_json_value(&out, val, indent, 0);
    return std::binary::from_bytes(out);
}
