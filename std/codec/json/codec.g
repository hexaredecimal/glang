import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.string;
import std.convert;
import std.container.list;
import std.container.map;
import std.unicode.utf8;
import std.reflect;
import std.codec.json.value;
import std.codec.json.parse;
import std.codec.json.write;

std::string json_short_variant_name(std::string full_name) {
    std::string[] parts = std::string::split(full_name, "::");
    if (parts.length > 0) {
        return parts[parts.length - 1];
    }
    return full_name;
}

std::string json_err_at(std::string path, std::string msg) {
    if (is_empty(path)) {
        return "codec::json: " + msg;
    }
    return "codec::json: at " + path + ": " + msg;
}

bool json_number_is_integral(double d) =>
    std::low::asm<bool>(
        "func() bool { if d != d || d < -9223372036854775808.0 || d >= 9223372036854775808.0 { return false }; return float64(int64(d)) == d }()"
    );

long json_double_to_long(double d) =>
    std::low::asm<long>("int64(d)");

ulong json_double_to_ulong(double d) =>
    std::low::asm<ulong>("uint64(d)");

bool json_double_fits_ulong(double d) =>
    std::low::asm<bool>(
        "func() bool { if d != d || d < 0.0 || d >= 18446744073709551616.0 { return false }; return float64(uint64(d)) == d }()"
    );

std::string json_char_to_string(char c) {
    std::List<uchar> buf = std::List<uchar>::new();
    std::unicode::utf8::append_char(&buf, c);
    return std::binary::from_bytes(as_slice(&buf));
}

std::Result<std::codec::json::JsonValue> encode_reflect_at(std::reflect::Value val, std::string path) {
    if (!val.is_valid()) {
        return err<std::codec::json::JsonValue>(json_err_at(path, "invalid reflected value"));
    }
    std::reflect::Type t = val.get_type();
    if (t.name() == "std::codec::json::JsonValue") {
        return std::reflect::reconstruct<std::codec::json::JsonValue>(val);
    }

    std::reflect::Kind k = t.kind();
    if (k == std::reflect::Kind::BoolKind) {
        std::Result<bool> b_res = val.as_bool();
        if (is_error(b_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(b_res))); }
        return ok(std::codec::json::bool_val(unwrap(b_res)));
    }
    if (k == std::reflect::Kind::CharKind) {
        std::Result<char> c_res = val.as_char();
        if (is_error(c_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(c_res))); }
        return ok(std::codec::json::string_val(json_char_to_string(unwrap(c_res))));
    }
    if (t.is_signed_int()) {
        std::Result<long> i_res = val.as_int();
        if (is_error(i_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(i_res))); }
        return ok(std::codec::json::number_val((unwrap(i_res) as double)));
    }
    if (t.is_unsigned_int()) {
        std::Result<ulong> u_res = val.as_uint();
        if (is_error(u_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(u_res))); }
        return ok(std::codec::json::number_val((unwrap(u_res) as double)));
    }
    if (t.is_float()) {
        std::Result<double> f_res = val.as_float();
        if (is_error(f_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(f_res))); }
        return ok(std::codec::json::number_val(unwrap(f_res)));
    }
    if (k == std::reflect::Kind::StringKind) {
        std::Result<std::string> s_res = val.as_string();
        if (is_error(s_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(s_res))); }
        return ok(std::codec::json::string_val(unwrap(s_res)));
    }
    if (k == std::reflect::Kind::EnumKind) {
        std::Result<std::string> e_res = val.enum_name();
        if (is_error(e_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(e_res))); }
        return ok(std::codec::json::string_val(unwrap(e_res)));
    }
    if (k == std::reflect::Kind::PointerKind) {
        if (val.is_nil()) {
            return ok(std::codec::json::null());
        }
        std::Result<std::reflect::Value> inner_res = val.deref();
        if (is_error(inner_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(inner_res))); }
        return encode_reflect_at(unwrap(inner_res), path);
    }
    if (k == std::reflect::Kind::AnyKind) {
        std::Option<std::reflect::Value> inner_opt = val.unwrap_any();
        if (is_none(inner_opt)) {
            return ok(std::codec::json::null());
        }
        return encode_reflect_at(unwrap_option(inner_opt), path);
    }
    if (k == std::reflect::Kind::SliceKind || k == std::reflect::Kind::ArrayKind || t.is_list()) {
        int n = val.len();
        std::List<std::codec::json::JsonValue> items = std::List<std::codec::json::JsonValue>::new();
        for (int i = 0; i < n; i += 1) {
            std::Result<std::reflect::Value> elem_res = val.get_index(i);
            if (is_error(elem_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(elem_res))); }
            std::string child_path = path + "[" + std::convert::format_int(i) + "]";
            std::Result<std::codec::json::JsonValue> j_elem = encode_reflect_at(unwrap(elem_res), child_path);
            if (is_error(j_elem)) { return j_elem; }
            push_back(&items, unwrap(j_elem));
        }
        return ok(std::codec::json::array_val(as_slice(&items)));
    }
    if (k == std::reflect::Kind::TupleKind) {
        int n = val.tuple_len();
        std::List<std::codec::json::JsonValue> items = std::List<std::codec::json::JsonValue>::new();
        for (int i = 0; i < n; i += 1) {
            std::Result<std::reflect::Value> elem_res = val.tuple_get(i);
            if (is_error(elem_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(elem_res))); }
            std::string child_path = path + "[" + std::convert::format_int(i) + "]";
            std::Result<std::codec::json::JsonValue> j_elem = encode_reflect_at(unwrap(elem_res), child_path);
            if (is_error(j_elem)) { return j_elem; }
            push_back(&items, unwrap(j_elem));
        }
        return ok(std::codec::json::array_val(as_slice(&items)));
    }
    if (k == std::reflect::Kind::MapKind) {
        std::Option<std::reflect::Type> kt_opt = t.key_type();
        if (is_none(kt_opt)) {
            return err<std::codec::json::JsonValue>(json_err_at(path, "malformed map type"));
        }
        std::reflect::Type kt = unwrap_option(kt_opt);
        std::Result<std::reflect::MapEntry[]> entries_res = val.map_entries();
        if (is_error(entries_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(entries_res))); }
        std::reflect::MapEntry[] entries = unwrap(entries_res);
        std::codec::json::JsonValue[std::string] obj = [:];
        for (int i = 0; i < entries.length; i += 1) {
            std::string kstr = "";
            if (kt.is_string()) {
                std::Result<std::string> ks = entries[i].key.as_string();
                if (is_error(ks)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(ks))); }
                kstr = unwrap(ks);
            } else if (kt.is_enum()) {
                std::Result<std::string> ke = entries[i].key.enum_name();
                if (is_error(ke)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(ke))); }
                kstr = unwrap(ke);
            } else if (kt.is_signed_int()) {
                std::Result<long> ki = entries[i].key.as_int();
                if (is_error(ki)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(ki))); }
                kstr = std::convert::format_long(unwrap(ki));
            } else if (kt.is_unsigned_int()) {
                std::Result<ulong> ku = entries[i].key.as_uint();
                if (is_error(ku)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(ku))); }
                kstr = std::convert::format_ulong(unwrap(ku));
            } else {
                std::string kname = kt.name();
                return err<std::codec::json::JsonValue>(json_err_at(path, "unsupported map key type " + kname + " (must be string, integer, or enum)"));
            }
            std::Result<std::codec::json::JsonValue> jv_res = encode_reflect_at(entries[i].value, path + "." + kstr);
            if (is_error(jv_res)) { return jv_res; }
            set(&obj, kstr, unwrap(jv_res));
        }
        return ok(std::codec::json::object_val(obj));
    }
    if (k == std::reflect::Kind::UnionKind) {
        std::Result<int> tag_res = val.union_tag();
        if (is_error(tag_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(tag_res))); }
        int tag = unwrap(tag_res);
        if (t.is_option()) {
            if (tag == 0) {
                return ok(std::codec::json::null());
            }
            std::Result<std::reflect::Value> payload_res = val.union_payload();
            if (is_error(payload_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(payload_res))); }
            std::Result<std::reflect::Value> inner_res = unwrap(payload_res).get_field("value");
            if (is_error(inner_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(inner_res))); }
            return encode_reflect_at(unwrap(inner_res), path);
        }
        if (t.is_result()) {
            std::Result<std::reflect::Value> payload_res = val.union_payload();
            if (is_error(payload_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(payload_res))); }
            std::reflect::Value payload = unwrap(payload_res);
            std::codec::json::JsonValue[std::string] obj = [:];
            if (tag == 0) {
                std::Result<std::reflect::Value> ok_val = payload.get_field("value");
                if (is_error(ok_val)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(ok_val))); }
                std::Result<std::codec::json::JsonValue> j_ok = encode_reflect_at(unwrap(ok_val), path + ".ok");
                if (is_error(j_ok)) { return j_ok; }
                set(&obj, "ok", unwrap(j_ok));
                return ok(std::codec::json::object_val(obj));
            }
            std::Result<std::reflect::Value> err_val = payload.get_field("message");
            if (is_error(err_val)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(err_val))); }
            std::Result<std::codec::json::JsonValue> j_err = encode_reflect_at(unwrap(err_val), path + ".err");
            if (is_error(j_err)) { return j_err; }
            set(&obj, "err", unwrap(j_err));
            return ok(std::codec::json::object_val(obj));
        }
        std::Result<std::string> vname_res = val.union_variant_name();
        if (is_error(vname_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(vname_res))); }
        std::string short_vname = json_short_variant_name(unwrap(vname_res));
        std::Result<std::reflect::Value> payload_res = val.union_payload();
        std::codec::json::JsonValue j_payload = std::codec::json::null();
        if (is_ok(payload_res)) {
            std::Result<std::codec::json::JsonValue> jp = encode_reflect_at(unwrap(payload_res), path + ".value");
            if (is_error(jp)) { return jp; }
            j_payload = unwrap(jp);
        } else {
            j_payload = std::codec::json::object_val([:]);
        }
        std::codec::json::JsonValue[std::string] uobj = [:];
        set(&uobj, "type", std::codec::json::string_val(short_vname));
        set(&uobj, "value", j_payload);
        return ok(std::codec::json::object_val(uobj));
    }
    if (k == std::reflect::Kind::StructKind) {
        std::reflect::FieldInfo[] fs = t.fields();
        std::codec::json::JsonValue[std::string] obj = [:];
        for (int i = 0; i < fs.length; i += 1) {
            std::reflect::FieldInfo f = fs[i];
            std::Result<std::reflect::Value> fv_res = val.get_field_at(f.index);
            if (is_error(fv_res)) { return err<std::codec::json::JsonValue>(json_err_at(path, unwrap_error(fv_res))); }
            std::string child_path = path + "." + f.name;
            std::Result<std::codec::json::JsonValue> j_fv = encode_reflect_at(unwrap(fv_res), child_path);
            if (is_error(j_fv)) { return j_fv; }
            set(&obj, f.name, unwrap(j_fv));
        }
        return ok(std::codec::json::object_val(obj));
    }
    std::string tname = t.name();
    return err<std::codec::json::JsonValue>(json_err_at(path, "cannot encode type " + tname + " to JSON"));
}

std::Result<std::reflect::Value> decode_reflect_int(std::reflect::Type t, std::codec::json::JsonValue jv, std::string path) {
    if (!jv.is_number()) {
        std::string tname = t.name();
        return err<std::reflect::Value>(json_err_at(path, "expected JSON number for " + tname));
    }
    double d = unwrap_option(jv.as_number());
    if (t.is_signed_int()) {
        if (!json_number_is_integral(d)) {
            std::string tname = t.name();
            return err<std::reflect::Value>(json_err_at(path, "expected integer value for " + tname));
        }
        long lv = json_double_to_long(d);
        std::reflect::Kind k = t.kind();
        if (k == std::reflect::Kind::ShortKind && (lv < (-32768 as long) || lv > (32767 as long))) {
            return err<std::reflect::Value>(json_err_at(path, "integer out of short range"));
        }
        if ((k == std::reflect::Kind::IntKind || k == std::reflect::Kind::CharKind) &&
            (lv < (-2147483647 - 1) as long || lv > (2147483647 as long))) {
            return err<std::reflect::Value>(json_err_at(path, "integer out of int range"));
        }
        std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(t);
        if (is_error(slot_res)) { return slot_res; }
        std::reflect::Value slot = unwrap(slot_res);
        std::Result<bool> sr = slot.set_int(lv);
        if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
        return ok(slot);
    }
    if (!json_double_fits_ulong(d)) {
        std::string tname = t.name();
        return err<std::reflect::Value>(json_err_at(path, "expected non-negative integer value for " + tname));
    }
    ulong uv = json_double_to_ulong(d);
    std::reflect::Kind k = t.kind();
    if (k == std::reflect::Kind::UCharKind && uv > (255 as ulong)) {
        return err<std::reflect::Value>(json_err_at(path, "integer out of uchar range"));
    }
    if (k == std::reflect::Kind::UShortKind && uv > (65535 as ulong)) {
        return err<std::reflect::Value>(json_err_at(path, "integer out of ushort range"));
    }
    if (k == std::reflect::Kind::UIntKind && uv > (4294967295 as ulong)) {
        return err<std::reflect::Value>(json_err_at(path, "integer out of uint range"));
    }
    std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(t);
    if (is_error(slot_res)) { return slot_res; }
    std::reflect::Value slot = unwrap(slot_res);
    std::Result<bool> sr = slot.set_uint(uv);
    if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
    return ok(slot);
}

std::Result<std::reflect::Value> decode_reflect_any(std::codec::json::JsonValue jv, std::string path) {
    if (jv.is_null()) {
        std::any nil_any = nullptr;
        return ok(std::reflect::value_of(nil_any));
    }
    if (jv.is_bool()) {
        std::any box = unwrap_option(jv.as_bool());
        return ok(std::reflect::value_of(box));
    }
    if (jv.is_number()) {
        std::any box = unwrap_option(jv.as_number());
        return ok(std::reflect::value_of(box));
    }
    if (jv.is_string()) {
        std::any box = unwrap_option(jv.as_string());
        return ok(std::reflect::value_of(box));
    }
    if (jv.is_array()) {
        std::codec::json::JsonValue[] items = unwrap_option(jv.as_array());
        std::List<std::any> out = std::List<std::any>::new();
        for (int i = 0; i < items.length; i += 1) {
            std::Result<std::reflect::Value> er = decode_reflect_any(items[i], path + "[" + std::convert::format_int(i) + "]");
            if (is_error(er)) { return er; }
            std::any elem_box = unwrap(er).to_any();
            push_back(&out, elem_box);
        }
        std::any box = as_slice(&out);
        return ok(std::reflect::value_of(box));
    }
    std::codec::json::JsonValue[std::string] fields = unwrap_option(jv.as_object());
    std::any[std::string] out = [:];
    std::string[] ks = keys(fields);
    for (int i = 0; i < ks.length; i += 1) {
        std::string k = ks[i];
        std::Result<std::reflect::Value> vr = decode_reflect_any(get(fields, k), path + "." + k);
        if (is_error(vr)) { return vr; }
        set(&out, k, unwrap(vr).to_any());
    }
    std::any box = out;
    return ok(std::reflect::value_of(box));
}

std::Result<std::reflect::Value> make_reflect_option_none(std::reflect::Type opt_t, std::string path) {
    std::reflect::UnionVariantInfo[] vars = opt_t.union_variants();
    if (vars.length < 2) {
        return err<std::reflect::Value>(json_err_at(path, "malformed Option union metadata"));
    }
    std::Result<std::reflect::Value> none_payload = std::reflect::zero_value(vars[0].variant_type);
    if (is_error(none_payload)) { return none_payload; }
    return std::reflect::make_union(opt_t, 0, unwrap(none_payload));
}

std::Result<std::reflect::Value> decode_reflect_at(
    std::reflect::Type t,
    std::codec::json::JsonValue jv,
    std::string path
) {
    if (!t.is_valid()) {
        return err<std::reflect::Value>(json_err_at(path, "invalid target type"));
    }
    if (t.name() == "std::codec::json::JsonValue") {
        return ok(std::reflect::value_of(jv));
    }

    if (t.is_option()) {
        if (jv.is_null()) {
            return make_reflect_option_none(t, path);
        }
        std::reflect::UnionVariantInfo[] vars = t.union_variants();
        if (vars.length < 2) {
            return err<std::reflect::Value>(json_err_at(path, "malformed Option union metadata"));
        }
        std::reflect::Type some_t = vars[1].variant_type;
        std::Option<std::reflect::FieldInfo> val_f_opt = some_t.field_by_name("value");
        if (is_none(val_f_opt)) {
            return err<std::reflect::Value>(json_err_at(path, "Option Some variant missing value field"));
        }
        std::Result<std::reflect::Value> inner_res = decode_reflect_at(unwrap_option(val_f_opt).field_type, jv, path);
        if (is_error(inner_res)) { return inner_res; }
        std::Result<std::reflect::Value> some_res = std::reflect::zero_value(some_t);
        if (is_error(some_res)) { return some_res; }
        std::reflect::Value some_val = unwrap(some_res);
        std::Result<bool> sr = some_val.set_field("value", unwrap(inner_res));
        if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
        return std::reflect::make_union(t, 1, some_val);
    }

    std::reflect::Kind k = t.kind();
    if (k == std::reflect::Kind::PointerKind) {
        if (jv.is_null()) {
            return std::reflect::zero_value(t);
        }
        std::Option<std::reflect::Type> elem_opt = t.elem();
        if (is_none(elem_opt)) {
            return err<std::reflect::Value>(json_err_at(path, "pointer missing element type"));
        }
        std::Result<std::reflect::Value> inner_res = decode_reflect_at(unwrap_option(elem_opt), jv, path);
        if (is_error(inner_res)) { return inner_res; }
        return std::reflect::make_ptr(unwrap(inner_res));
    }

    if (k == std::reflect::Kind::AnyKind) {
        return decode_reflect_any(jv, path);
    }

    if (k == std::reflect::Kind::BoolKind) {
        std::Result<bool> br = jv.expect_bool();
        if (is_error(br)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(br))); }
        return ok(std::reflect::value_of(unwrap(br)));
    }

    if (k == std::reflect::Kind::CharKind) {
        if (jv.is_string()) {
            std::string s = unwrap_option(jv.as_string());
            if (std::unicode::utf8::char_count_in_string(s) != 1) {
                return err<std::reflect::Value>(json_err_at(path, "expected single-character string for char"));
            }
            auto decoded = std::unicode::utf8::decode_char_at(s, 0);
            return ok(std::reflect::value_of(decoded.0));
        }
        return decode_reflect_int(t, jv, path);
    }

    if (t.is_integer()) {
        return decode_reflect_int(t, jv, path);
    }

    if (t.is_float()) {
        std::Result<double> fr = jv.expect_number();
        if (is_error(fr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(fr))); }
        std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(t);
        if (is_error(slot_res)) { return slot_res; }
        std::reflect::Value slot = unwrap(slot_res);
        std::Result<bool> sr = slot.set_float(unwrap(fr));
        if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
        return ok(slot);
    }

    if (k == std::reflect::Kind::StringKind) {
        std::Result<std::string> sr = jv.expect_string();
        if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
        return ok(std::reflect::value_of(unwrap(sr)));
    }

    if (k == std::reflect::Kind::EnumKind) {
        if (jv.is_string()) {
            std::Result<std::reflect::Value> er = std::reflect::make_enum(t, unwrap_option(jv.as_string()));
            if (is_error(er)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(er))); }
            return er;
        }
        if (jv.is_number()) {
            double d = unwrap_option(jv.as_number());
            if (!json_number_is_integral(d)) {
                return err<std::reflect::Value>(json_err_at(path, "expected integer or string for enum"));
            }
            long lv = json_double_to_long(d);
            if (lv < (-2147483647 - 1) as long || lv > (2147483647 as long)) {
                return err<std::reflect::Value>(json_err_at(path, "enum ordinal out of range"));
            }
            std::Result<std::reflect::Value> er = std::reflect::make_enum_int(t, lv as int);
            if (is_error(er)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(er))); }
            return er;
        }
        std::string tname = t.name();
        return err<std::reflect::Value>(json_err_at(path, "expected string or integer for enum " + tname));
    }

    if (k == std::reflect::Kind::SliceKind || k == std::reflect::Kind::ArrayKind || t.is_list()) {
        std::Result<std::codec::json::JsonValue[]> arr_res = jv.expect_array();
        if (is_error(arr_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(arr_res))); }
        std::codec::json::JsonValue[] items = unwrap(arr_res);
        std::Option<std::reflect::Type> elem_opt = t.elem();
        if (is_none(elem_opt)) {
            return err<std::reflect::Value>(json_err_at(path, "sequence type missing element type"));
        }
        std::reflect::Type elem_t = unwrap_option(elem_opt);
        if (k == std::reflect::Kind::ArrayKind) {
            int expected_len = unwrap_option(t.array_len());
            if (items.length != expected_len) {
                std::string tname = t.name();
                return err<std::reflect::Value>(
                    json_err_at(path, std::format("expected array of length {} for {}, got {}", expected_len, tname, items.length))
                );
            }
        }
        std::List<std::reflect::Value> elems = std::List<std::reflect::Value>::new();
        for (int i = 0; i < items.length; i += 1) {
            std::string child_path = path + "[" + std::convert::format_int(i) + "]";
            std::Result<std::reflect::Value> ev_res = decode_reflect_at(elem_t, items[i], child_path);
            if (is_error(ev_res)) { return ev_res; }
            push_back(&elems, unwrap(ev_res));
        }
        if (k == std::reflect::Kind::ArrayKind) {
            return std::reflect::make_array(t, as_slice(&elems));
        }
        if (t.is_list()) {
            return std::reflect::make_list(t, as_slice(&elems));
        }
        return std::reflect::make_slice_from(t, as_slice(&elems));
    }

    if (k == std::reflect::Kind::TupleKind) {
        std::Result<std::codec::json::JsonValue[]> arr_res = jv.expect_array();
        if (is_error(arr_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(arr_res))); }
        std::codec::json::JsonValue[] items = unwrap(arr_res);
        std::reflect::Type[] etypes = t.tuple_elements();
        if (items.length != etypes.length) {
            std::string tname = t.name();
            return err<std::reflect::Value>(
                json_err_at(path, std::format("expected tuple array of length {} for {}, got {}", etypes.length, tname, items.length))
            );
        }
        std::List<std::reflect::Value> elems = std::List<std::reflect::Value>::new();
        for (int i = 0; i < etypes.length; i += 1) {
            std::string child_path = path + "[" + std::convert::format_int(i) + "]";
            std::Result<std::reflect::Value> ev_res = decode_reflect_at(etypes[i], items[i], child_path);
            if (is_error(ev_res)) { return ev_res; }
            push_back(&elems, unwrap(ev_res));
        }
        return std::reflect::make_tuple(t, as_slice(&elems));
    }

    if (k == std::reflect::Kind::MapKind) {
        std::Result<std::codec::json::JsonValue[std::string]> obj_res = jv.expect_object();
        if (is_error(obj_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(obj_res))); }
        std::codec::json::JsonValue[std::string] fields = unwrap(obj_res);
        std::Option<std::reflect::Type> kt_opt = t.key_type();
        std::Option<std::reflect::Type> vt_opt = t.value_type();
        if (is_none(kt_opt) || is_none(vt_opt)) {
            return err<std::reflect::Value>(json_err_at(path, "malformed map type"));
        }
        std::reflect::Type kt = unwrap_option(kt_opt);
        std::reflect::Type vt = unwrap_option(vt_opt);
        std::Result<std::reflect::Value> m_res = std::reflect::make_map(t);
        if (is_error(m_res)) { return m_res; }
        std::reflect::Value m_val = unwrap(m_res);
        std::string[] ks = keys(fields);
        for (int i = 0; i < ks.length; i += 1) {
            std::string kstr = ks[i];
            std::reflect::Value key_val;
            if (kt.is_string()) {
                key_val = std::reflect::value_of(kstr);
            } else if (kt.is_enum()) {
                std::Result<std::reflect::Value> ke = std::reflect::make_enum(kt, kstr);
                if (is_error(ke)) { return err<std::reflect::Value>(json_err_at(path + "." + kstr, unwrap_error(ke))); }
                key_val = unwrap(ke);
            } else if (kt.is_signed_int()) {
                std::Result<long> kl = std::convert::parse_long(kstr);
                if (is_error(kl)) { return err<std::reflect::Value>(json_err_at(path + "." + kstr, unwrap_error(kl))); }
                std::Result<std::reflect::Value> kslot = std::reflect::zero_value(kt);
                if (is_error(kslot)) { return kslot; }
                key_val = unwrap(kslot);
                std::Result<bool> kr = key_val.set_int(unwrap(kl));
                if (is_error(kr)) { return err<std::reflect::Value>(json_err_at(path + "." + kstr, unwrap_error(kr))); }
            } else if (kt.is_unsigned_int()) {
                std::Result<ulong> ku = std::convert::parse_ulong(kstr);
                if (is_error(ku)) { return err<std::reflect::Value>(json_err_at(path + "." + kstr, unwrap_error(ku))); }
                std::Result<std::reflect::Value> kslot = std::reflect::zero_value(kt);
                if (is_error(kslot)) { return kslot; }
                key_val = unwrap(kslot);
                std::Result<bool> kr = key_val.set_uint(unwrap(ku));
                if (is_error(kr)) { return err<std::reflect::Value>(json_err_at(path + "." + kstr, unwrap_error(kr))); }
            } else {
                std::string kname = kt.name();
                return err<std::reflect::Value>(json_err_at(path, "unsupported map key type " + kname));
            }
            std::Result<std::reflect::Value> vv_res = decode_reflect_at(vt, get(fields, kstr), path + "." + kstr);
            if (is_error(vv_res)) { return vv_res; }
            std::Result<bool> sr = m_val.map_set(key_val, unwrap(vv_res));
            if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
        }
        return ok(m_val);
    }

    if (t.is_result()) {
        std::Result<std::codec::json::JsonValue[std::string]> obj_res = jv.expect_object();
        if (is_error(obj_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(obj_res))); }
        std::reflect::UnionVariantInfo[] vars = t.union_variants();
        if (vars.length < 2) {
            return err<std::reflect::Value>(json_err_at(path, "malformed Result union metadata"));
        }
        std::Option<std::codec::json::JsonValue> ok_opt = jv.get_field("ok");
        if (is_some(ok_opt)) {
            std::reflect::Type ok_t = vars[0].variant_type;
            std::Option<std::reflect::FieldInfo> vf_opt = ok_t.field_by_name("value");
            if (is_none(vf_opt)) {
                return err<std::reflect::Value>(json_err_at(path, "Result Ok variant missing value field"));
            }
            std::Result<std::reflect::Value> inner_res = decode_reflect_at(unwrap_option(vf_opt).field_type, unwrap_option(ok_opt), path + ".ok");
            if (is_error(inner_res)) { return inner_res; }
            std::Result<std::reflect::Value> ok_struct_res = std::reflect::zero_value(ok_t);
            if (is_error(ok_struct_res)) { return ok_struct_res; }
            std::reflect::Value ok_struct = unwrap(ok_struct_res);
            std::Result<bool> sr = ok_struct.set_field("value", unwrap(inner_res));
            if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
            return std::reflect::make_union(t, 0, ok_struct);
        }
        std::Option<std::codec::json::JsonValue> err_opt = jv.get_field("err");
        if (is_some(err_opt)) {
            std::Result<std::string> msg_res = unwrap_option(err_opt).expect_string();
            if (is_error(msg_res)) { return err<std::reflect::Value>(json_err_at(path + ".err", unwrap_error(msg_res))); }
            std::reflect::Type err_t = vars[1].variant_type;
            std::Result<std::reflect::Value> err_struct_res = std::reflect::zero_value(err_t);
            if (is_error(err_struct_res)) { return err_struct_res; }
            std::reflect::Value err_struct = unwrap(err_struct_res);
            std::Result<bool> sr = err_struct.set_field("message", std::reflect::value_of(unwrap(msg_res)));
            if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(sr))); }
            return std::reflect::make_union(t, 1, err_struct);
        }
        return err<std::reflect::Value>(json_err_at(path, "expected Result object with 'ok' or 'err' field"));
    }

    if (k == std::reflect::Kind::UnionKind) {
        std::Result<std::codec::json::JsonValue[std::string]> obj_res = jv.expect_object();
        if (is_error(obj_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(obj_res))); }
        std::Result<std::codec::json::JsonValue> type_field_res = jv.require_field("type");
        if (is_error(type_field_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(type_field_res))); }
        std::Result<std::string> type_str_res = unwrap(type_field_res).expect_string();
        if (is_error(type_str_res)) { return err<std::reflect::Value>(json_err_at(path + ".type", unwrap_error(type_str_res))); }
        std::string vname = unwrap(type_str_res);

        std::reflect::UnionVariantInfo[] vars = t.union_variants();
        std::Option<std::reflect::UnionVariantInfo> matched = none<std::reflect::UnionVariantInfo>();
        for (int i = 0; i < vars.length; i += 1) {
            if (vars[i].name == vname || vars[i].go_name == vname ||
                json_short_variant_name(vars[i].name) == vname) {
                matched = some(vars[i]);
                break;
            }
        }
        if (is_none(matched)) {
            std::string tname = t.name();
            return err<std::reflect::Value>(json_err_at(path, "union " + tname + " has no variant '" + vname + "'"));
        }
        std::reflect::UnionVariantInfo variant = unwrap_option(matched);
        std::Option<std::codec::json::JsonValue> val_opt = jv.get_field("value");
        std::reflect::Value payload;
        if (is_none(val_opt)) {
            if (variant.variant_type.is_struct() && variant.variant_type.num_fields() == 0) {
                std::Result<std::reflect::Value> zp = std::reflect::zero_value(variant.variant_type);
                if (is_error(zp)) { return zp; }
                payload = unwrap(zp);
            } else {
                return err<std::reflect::Value>(json_err_at(path, "missing 'value' field for union variant '" + vname + "'"));
            }
        } else {
            std::Result<std::reflect::Value> pr = decode_reflect_at(variant.variant_type, unwrap_option(val_opt), path + ".value");
            if (is_error(pr)) { return pr; }
            payload = unwrap(pr);
        }
        return std::reflect::make_union(t, variant.tag, payload);
    }

    if (k == std::reflect::Kind::StructKind) {
        std::Result<std::codec::json::JsonValue[std::string]> obj_res = jv.expect_object();
        if (is_error(obj_res)) { return err<std::reflect::Value>(json_err_at(path, unwrap_error(obj_res))); }
        std::codec::json::JsonValue[std::string] fields = unwrap(obj_res);

        std::Result<std::reflect::Value> inst_res = std::reflect::zero_value(t);
        if (is_error(inst_res)) { return inst_res; }
        std::reflect::Value inst = unwrap(inst_res);

        std::reflect::FieldInfo[] fs = t.fields();
        for (int i = 0; i < fs.length; i += 1) {
            std::reflect::FieldInfo f = fs[i];
            std::string child_path = path + "." + f.name;
            std::Option<std::codec::json::JsonValue> j_fv_opt = get_opt(fields, f.name);
            if (is_none(j_fv_opt)) {
                if (f.field_type.is_option()) {
                    std::Result<std::reflect::Value> none_res = make_reflect_option_none(f.field_type, child_path);
                    if (is_error(none_res)) { return none_res; }
                    std::Result<bool> sr = inst.set_field_at(f.index, unwrap(none_res));
                    if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(child_path, unwrap_error(sr))); }
                    continue;
                }
                return err<std::reflect::Value>(json_err_at(child_path, "missing required field '" + f.name + "'"));
            }
            std::Result<std::reflect::Value> dv_res = decode_reflect_at(f.field_type, unwrap_option(j_fv_opt), child_path);
            if (is_error(dv_res)) { return dv_res; }
            std::Result<bool> sr = inst.set_field_at(f.index, unwrap(dv_res));
            if (is_error(sr)) { return err<std::reflect::Value>(json_err_at(child_path, unwrap_error(sr))); }
        }
        return ok(inst);
    }

    std::string tname = t.name();
    return err<std::reflect::Value>(json_err_at(path, "cannot decode JSON into type " + tname));
}

/// Convert a reflected `Value` into a `JsonValue`.
std::Result<std::codec::json::JsonValue> std::codec::json::reflect_to_json(std::reflect::Value value) =>
    encode_reflect_at(value, "$");

/// Convert any Glang value `value` of type `T` into a `JsonValue` using runtime reflection.
std::Result<std::codec::json::JsonValue> std::codec::json::to_value<T>(T value) =>
    encode_reflect_at(std::reflect::value_of(value), "$");

/// Encode any Glang value `value` of type `T` directly into a compact JSON string.
std::Result<std::string> std::codec::json::encode<T>(T value) {
    std::Result<std::codec::json::JsonValue> j_res = std::codec::json::to_value(value);
    if (is_error(j_res)) {
        return err<std::string>(unwrap_error(j_res));
    }
    return ok(std::codec::json::stringify(unwrap(j_res)));
}

/// Encode any Glang value `value` into a pretty-printed JSON string (2-space indent).
std::Result<std::string> std::codec::json::encode_pretty<T>(T value) {
    std::Result<std::codec::json::JsonValue> j_res = std::codec::json::to_value(value);
    if (is_error(j_res)) {
        return err<std::string>(unwrap_error(j_res));
    }
    return ok(std::codec::json::stringify_pretty(unwrap(j_res), "  "));
}

/// Encode any Glang value `value` into a pretty-printed JSON string using custom `indent`.
std::Result<std::string> std::codec::json::encode_pretty<T>(T value, std::string indent) {
    std::Result<std::codec::json::JsonValue> j_res = std::codec::json::to_value(value);
    if (is_error(j_res)) {
        return err<std::string>(unwrap_error(j_res));
    }
    return ok(std::codec::json::stringify_pretty(unwrap(j_res), indent));
}

/// Decode a `JsonValue` dynamically into a reflected `Value` of runtime type `target_type`.
std::Result<std::reflect::Value> std::codec::json::json_to_reflect(
    std::reflect::Type target_type,
    std::codec::json::JsonValue jv
) => decode_reflect_at(target_type, jv, "$");

/// Decode a `JsonValue` directly into statically-typed `T` using runtime reflection.
std::Result<T> std::codec::json::from_value<T>(std::codec::json::JsonValue jv) {
    std::reflect::Type t = std::reflect::type_of<T>();
    std::Result<std::reflect::Value> rv_res = decode_reflect_at(t, jv, "$");
    if (is_error(rv_res)) {
        return err<T>(unwrap_error(rv_res));
    }
    return std::reflect::reconstruct<T>(unwrap(rv_res));
}

/// Decode a `JsonValue` into `Option<T>`, returning `None` if conversion fails.
std::Option<T> std::codec::json::from_value_opt<T>(std::codec::json::JsonValue jv) =>
    ok_opt(std::codec::json::from_value<T>(jv));

/// Parse a JSON string and decode it directly into `T` (e.g. a struct, slice, map, or enum).
std::Result<T> std::codec::json::decode<T>(std::string input) {
    std::Result<std::codec::json::JsonValue> parsed = std::codec::json::parse(input);
    if (is_error(parsed)) {
        return err<T>(unwrap_error(parsed));
    }
    return std::codec::json::from_value<T>(unwrap(parsed));
}

/// Parse and decode JSON into `Option<T>`, returning `None` on parse or decoding error.
std::Option<T> std::codec::json::decode_opt<T>(std::string input) =>
    ok_opt(std::codec::json::decode<T>(input));

/// Parse and decode JSON into `T`, returning `fallback` on parse or decoding error.
T std::codec::json::decode_or<T>(std::string input, T fallback) =>
    unwrap_or(std::codec::json::decode<T>(input), fallback);

/// Decode a named field `key` from a JSON object directly into `T`.
std::Result<T> std::codec::json::decode_field<T>(std::codec::json::JsonValue obj, std::string key) {
    std::Result<std::codec::json::JsonValue> f_res = obj.require_field(key);
    if (is_error(f_res)) {
        return err<T>(unwrap_error(f_res));
    }
    std::Result<std::reflect::Value> rv_res = decode_reflect_at(
        std::reflect::type_of<T>(),
        unwrap(f_res),
        "$." + key
    );
    if (is_error(rv_res)) {
        return err<T>(unwrap_error(rv_res));
    }
    return std::reflect::reconstruct<T>(unwrap(rv_res));
}

/// Decode an optional field `key` from a JSON object into `Option<T>`.
///
/// Returns `None` if `obj` is not an object, `key` is missing/null, or decoding fails.
std::Option<T> std::codec::json::decode_field_opt<T>(std::codec::json::JsonValue obj, std::string key) {
    std::Option<std::codec::json::JsonValue> f_opt = obj.get_field(key);
    if (is_none(f_opt)) {
        return none<T>();
    }
    std::codec::json::JsonValue fv = unwrap_option(f_opt);
    if (fv.is_null()) {
        return none<T>();
    }
    return ok_opt(std::codec::json::from_value<T>(fv));
}
