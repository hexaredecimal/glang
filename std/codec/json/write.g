import std.prelude;
import std.option;
import std.result;
import std.binary;
import std.string;
import std.convert;
import std.unicode.utf8;
import std.codec.json.value;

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
