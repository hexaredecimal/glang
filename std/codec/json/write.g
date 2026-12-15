import std.prelude;
import std.low;
import std.option;
import std.result;
import std.binary;
import std.string;
import std.convert;
import std.container.list;
import std.container.map;
import std.algo.sort;
import std.unicode.utf8;
import std.codec.json.value;

uchar json_hex_lower(int v) {
    if (v < 10) {
        return (48 + v) as uchar;
    }
    return (97 + v - 10) as uchar;
}

void write_json_string(std::List<uchar>* out, std::string s) {
    push_back(out, 34 as uchar);
    for (int i = 0; i < s.length; i += 1) {
        int b = s[i] as int;
        if (b == 34) {
            push_back(out, 92 as uchar);
            push_back(out, 34 as uchar);
        } else if (b == 92) {
            push_back(out, 92 as uchar);
            push_back(out, 92 as uchar);
        } else if (b == 8) {
            push_back(out, 92 as uchar);
            push_back(out, 98 as uchar);
        } else if (b == 12) {
            push_back(out, 92 as uchar);
            push_back(out, 102 as uchar);
        } else if (b == 10) {
            push_back(out, 92 as uchar);
            push_back(out, 110 as uchar);
        } else if (b == 13) {
            push_back(out, 92 as uchar);
            push_back(out, 114 as uchar);
        } else if (b == 9) {
            push_back(out, 92 as uchar);
            push_back(out, 116 as uchar);
        } else if (b >= 0 && b < 32) {
            push_back(out, 92 as uchar);
            push_back(out, 117 as uchar);
            push_back(out, 48 as uchar);
            push_back(out, 48 as uchar);
            push_back(out, json_hex_lower((b >> 4) & 15));
            push_back(out, json_hex_lower(b & 15));
        } else {
            push_back(out, b as uchar);
        }
    }
    push_back(out, 34 as uchar);
}

void write_str_bytes(std::List<uchar>* out, std::string s) {
    for (int i = 0; i < s.length; i += 1) {
        push_back(out, s[i]);
    }
}

void write_json_value(std::List<uchar>* out, std::codec::json::JsonValue val, std::string indent, int depth) {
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
        std::string s = std::low::asm<std::string>(
            "func() string {\n  if math.IsNaN(num) || math.IsInf(num, 0) { return \"null\" }\n  if num == 0 { return \"0\" }\n  if num >= -9007199254740992.0 && num <= 9007199254740992.0 && math.Trunc(num) == num {\n    return strconv.FormatInt(int64(num), 10)\n  }\n  return strconv.FormatFloat(num, 'g', -1, 64)\n}()"
        );
        write_str_bytes(out, s);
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
        push_back(out, 91 as uchar);
        if (items.length > 0) {
            for (int i = 0; i < items.length; i += 1) {
                if (i > 0) {
                    push_back(out, 44 as uchar);
                }
                if (pretty) {
                    push_back(out, 10 as uchar);
                    for (int k = 0; k < depth + 1; k += 1) {
                        write_str_bytes(out, indent);
                    }
                }
                write_json_value(out, items[i], indent, depth + 1);
            }
            if (pretty) {
                push_back(out, 10 as uchar);
                for (int k = 0; k < depth; k += 1) {
                    write_str_bytes(out, indent);
                }
            }
        }
        push_back(out, 93 as uchar);
        return;
    }
    std::Option<std::codec::json::JsonValue[std::string]> obj_opt = std::codec::json::as_object(val);
    if (is_some(obj_opt)) {
        std::codec::json::JsonValue[std::string] fields = unwrap_option(obj_opt);
        std::string[] ks = keys(fields);
        sort_strings(ks);
        push_back(out, 123 as uchar);
        if (ks.length > 0) {
            for (int i = 0; i < ks.length; i += 1) {
                if (i > 0) {
                    push_back(out, 44 as uchar);
                }
                if (pretty) {
                    push_back(out, 10 as uchar);
                    for (int k = 0; k < depth + 1; k += 1) {
                        write_str_bytes(out, indent);
                    }
                }
                write_json_string(out, ks[i]);
                push_back(out, 58 as uchar);
                if (pretty) {
                    push_back(out, 32 as uchar);
                }
                write_json_value(out, get(fields, ks[i]), indent, depth + 1);
            }
            if (pretty) {
                push_back(out, 10 as uchar);
                for (int k = 0; k < depth; k += 1) {
                    write_str_bytes(out, indent);
                }
            }
        }
        push_back(out, 125 as uchar);
        return;
    }
    write_str_bytes(out, "null");
}

/// Serialize a `JsonValue` to compact JSON text (with sorted object keys).
std::string std::codec::json::stringify(std::codec::json::JsonValue val) {
    std::List<uchar> out = std::List<uchar>::new();
    write_json_value(&out, val, "", 0);
    return std::binary::from_bytes(as_slice(&out));
}

/// Serialize a `JsonValue` to indented, human-readable JSON text.
std::string std::codec::json::stringify_pretty(std::codec::json::JsonValue val, std::string indent) {
    std::List<uchar> out = std::List<uchar>::new();
    write_json_value(&out, val, indent, 0);
    return std::binary::from_bytes(as_slice(&out));
}

/// Serialize `self` to compact JSON text.
std::string std::codec::json::JsonValue::to_json_string(std::codec::json::JsonValue self) =>
    std::codec::json::stringify(self);

/// Serialize `self` to pretty-printed JSON text using 2-space indentation.
std::string std::codec::json::JsonValue::to_pretty_json(std::codec::json::JsonValue self) =>
    std::codec::json::stringify_pretty(self, "  ");

/// Serialize `self` to pretty-printed JSON text using `indent`.
std::string std::codec::json::JsonValue::to_pretty_json(std::codec::json::JsonValue self, std::string indent) =>
    std::codec::json::stringify_pretty(self, indent);
