import std.prelude;
import std.option;
import std.result;
import std.binary;
import std.string;
import std.convert;
import std.container.list;
import std.container.map;
import std.unicode.utf8;
import std.codec.json.value;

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
    std::List<uchar> out = std::List<uchar>::new();
    while (p.pos < p.input.length) {
        int b = p.input[p.pos] as int;
        if (b == 34) {
            p.pos += 1;
            return ok(std::binary::from_bytes(as_slice(&out)));
        }
        if (b >= 0 && b < 32) {
            return err<std::string>("codec::json: unescaped control character in string");
        }
        if (b != 92) {
            if (b < 128) {
                push_back(&out, b as uchar);
                p.pos += 1;
            } else {
                auto d = std::unicode::utf8::decode_char_at(p.input, p.pos);
                std::unicode::utf8::append_char(&out, d.0);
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
            push_back(&out, esc as uchar);
            continue;
        }
        if (esc == 98) { push_back(&out, 8 as uchar); continue; }
        if (esc == 102) { push_back(&out, 12 as uchar); continue; }
        if (esc == 110) { push_back(&out, 10 as uchar); continue; }
        if (esc == 114) { push_back(&out, 13 as uchar); continue; }
        if (esc == 116) { push_back(&out, 9 as uchar); continue; }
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
                        std::unicode::utf8::append_char(&out, combined as char);
                        continue;
                    }
                }
                std::unicode::utf8::append_char(&out, std::unicode::utf8::char_error());
                continue;
            }
            if (cp >= 56320 && cp <= 57343) {
                std::unicode::utf8::append_char(&out, std::unicode::utf8::char_error());
                continue;
            }
            std::unicode::utf8::append_char(&out, cp as char);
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
        return err<std::codec::json::JsonValue>(unwrap_error(num));
    }
    return ok(std::codec::json::number_val(unwrap(num)));
}

std::Result<std::codec::json::JsonValue> parse_json_array(std::codec::json::Parser* p) {
    p.pos += 1; // skip '['
    skip_json_ws(p);
    std::List<std::codec::json::JsonValue> items = std::List<std::codec::json::JsonValue>::new();
    if (p.pos < p.input.length && (p.input[p.pos] as int) == 93) {
        p.pos += 1;
        return ok(std::codec::json::array_val(as_slice(&items)));
    }
    while (true) {
        skip_json_ws(p);
        std::Result<std::codec::json::JsonValue> elem = parse_json_value(p);
        if (is_error(elem)) {
            return elem;
        }
        push_back(&items, unwrap(elem));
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
    return ok(std::codec::json::array_val(as_slice(&items)));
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
            return err<std::codec::json::JsonValue>(unwrap_error(key_res));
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
            return err<std::codec::json::JsonValue>(unwrap_error(s));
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
