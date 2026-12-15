import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.string;
import std.container.list;
import std.container.map;
import std.reflect.types;
import std.reflect.value;

/// Tag variant representing a `null` attribute argument value.
struct std::reflect::AttrNull {}
/// Tag variant representing a boolean attribute field value.
struct std::reflect::AttrBool { bool value; }
/// Tag variant representing an integer attribute field value.
struct std::reflect::AttrInt { long value; }
/// Tag variant representing a floating-point attribute field value.
struct std::reflect::AttrFloat { double value; }
/// Tag variant representing a string or enum-name attribute field value.
struct std::reflect::AttrString { std::string value; }
/// Tag variant representing a struct attribute value mapped by field name.
struct std::reflect::AttrObject { std::reflect::AttrValue[std::string] fields; }

/// Runtime representation of a compile-time `[[attribute]]` value.
union std::reflect::AttrValue {
    std::reflect::AttrNull,
    std::reflect::AttrBool,
    std::reflect::AttrInt,
    std::reflect::AttrFloat,
    std::reflect::AttrString,
    std::reflect::AttrObject
};

/// Metadata and evaluated payload for an `[[attribute]]` attached to a struct or function.
struct std::reflect::AttributeInfo {
    std::string name;
    std::string go_name;
    std::string target_name;
    bool is_function;
    std::reflect::AttrValue data;
}

std::reflect::AttrValue convert_rt_attr_value(std::any raw_av) {
    int kind_code = std::low::asm<int>(
        "func() int32 { if av, ok := raw_av.(__GlangRtAttrValue); ok { return av.Kind }; return 0 }()"
    );
    if (kind_code == 1) {
        bool bv = std::low::asm<bool>("raw_av.(__GlangRtAttrValue).BoolVal");
        std::reflect::AttrValue res = std::reflect::AttrBool{value: bv};
        return res;
    }
    if (kind_code == 2) {
        long iv = std::low::asm<long>("raw_av.(__GlangRtAttrValue).IntVal");
        std::reflect::AttrValue res = std::reflect::AttrInt{value: iv};
        return res;
    }
    if (kind_code == 3) {
        double fv = std::low::asm<double>("raw_av.(__GlangRtAttrValue).FloatVal");
        std::reflect::AttrValue res = std::reflect::AttrFloat{value: fv};
        return res;
    }
    if (kind_code == 4) {
        std::string sv = std::low::asm<std::string>("raw_av.(__GlangRtAttrValue).StrVal");
        std::reflect::AttrValue res = std::reflect::AttrString{value: sv};
        return res;
    }
    if (kind_code == 5) {
        std::reflect::AttrValue[std::string] fields = [:];
        int n = std::low::asm<int>("int32(len(raw_av.(__GlangRtAttrValue).Fields))");
        for (int i = 0; i < n; i += 1) {
            std::string fname = std::low::asm<std::string>("raw_av.(__GlangRtAttrValue).Fields[i].Name");
            std::any fraw = std::low::asm<std::any>("raw_av.(__GlangRtAttrValue).Fields[i].Value");
            set(&fields, fname, convert_rt_attr_value(fraw));
        }
        std::reflect::AttrValue res = std::reflect::AttrObject{fields: fields};
        return res;
    }
    std::reflect::AttrValue res = std::reflect::AttrNull{};
    return res;
}

std::reflect::AttributeInfo[] convert_rt_attr_slice(std::any raw_slice) {
    int n = std::low::asm<int>(
        "func() int32 { if s, ok := raw_slice.([]__GlangRtAttr); ok { return int32(len(s)) }; return 0 }()"
    );
    std::List<std::reflect::AttributeInfo> out = std::List<std::reflect::AttributeInfo>::new();
    for (int i = 0; i < n; i += 1) {
        std::string aname = std::low::asm<std::string>("raw_slice.([]__GlangRtAttr)[i].AttributeName");
        std::string ago = std::low::asm<std::string>("raw_slice.([]__GlangRtAttr)[i].AttributeGoName");
        std::string tname = std::low::asm<std::string>("raw_slice.([]__GlangRtAttr)[i].TargetName");
        bool is_fn = std::low::asm<bool>("raw_slice.([]__GlangRtAttr)[i].IsFunction");
        std::any data_raw = std::low::asm<std::any>("raw_slice.([]__GlangRtAttr)[i].Data");
        push_back(&out, std::reflect::AttributeInfo{
            name: aname,
            go_name: ago,
            target_name: tname,
            is_function: is_fn,
            data: convert_rt_attr_value(data_raw)
        });
    }
    return as_slice(&out);
}

/// Return all user-defined `[[attribute]]` annotations recorded in the program.
std::reflect::AttributeInfo[] std::reflect::all_attributes() {
    std::any raw = std::low::asm<std::any>("__glang_rt_all_attrs()");
    return convert_rt_attr_slice(raw);
}

/// Return all `[[attribute]]` annotations attached to runtime type `t`.
std::reflect::AttributeInfo[] std::reflect::type_attributes(std::reflect::Type t) {
    std::any raw = std::low::asm<std::any>(
        "func() []__GlangRtAttr {\n  rt, ok := t.raw.(reflect.Type)\n  if !ok || rt == nil { return nil }\n  return __glang_rt_attrs_for_type(rt)\n}()"
    );
    return convert_rt_attr_slice(raw);
}

std::reflect::AttributeInfo[] std::reflect::Type::attributes(std::reflect::Type self) =>
    std::reflect::type_attributes(self);

/// Return all `[[attribute]]` annotations attached to type `T`.
std::reflect::AttributeInfo[] std::reflect::attributes_of<T>() =>
    std::reflect::type_attributes(std::reflect::type_of<T>());

/// Return all `[[attribute]]` annotations attached to struct/type named `name`.
std::reflect::AttributeInfo[] std::reflect::struct_attributes(std::string name) {
    std::any raw = std::low::asm<std::any>("__glang_rt_attrs_for_type_name(name)");
    return convert_rt_attr_slice(raw);
}

/// Return all `[[attribute]]` annotations attached to function pointer `fn`.
std::reflect::AttributeInfo[] std::reflect::func_attributes(std::any fn) {
    std::any raw = std::low::asm<std::any>("__glang_rt_attrs_for_func(fn)");
    return convert_rt_attr_slice(raw);
}

/// Return all `[[attribute]]` annotations attached to function named `name`.
std::reflect::AttributeInfo[] std::reflect::func_attributes_by_name(std::string name) {
    std::any raw = std::low::asm<std::any>("__glang_rt_attrs_for_func_name(name)");
    return convert_rt_attr_slice(raw);
}

/// Report whether `attrs` contains an attribute matching `attr_name`.
bool std::reflect::has_attribute(std::reflect::AttributeInfo[] attrs, std::string attr_name) {
    for (int i = 0; i < attrs.length; i += 1) {
        if (attrs[i].name == attr_name || attrs[i].go_name == attr_name) {
            return true;
        }
    }
    return false;
}

/// Find the first attribute matching `attr_name`, or `None`.
std::Option<std::reflect::AttributeInfo> std::reflect::find_attribute(
    std::reflect::AttributeInfo[] attrs,
    std::string attr_name
) {
    for (int i = 0; i < attrs.length; i += 1) {
        if (attrs[i].name == attr_name || attrs[i].go_name == attr_name) {
            return some(attrs[i]);
        }
    }
    return none<std::reflect::AttributeInfo>();
}

/// Look up a field on `attr`'s evaluated attribute object, or `None`.
std::Option<std::reflect::AttrValue> std::reflect::AttributeInfo::field(
    std::reflect::AttributeInfo self,
    std::string field_name
) =>
    switch (self.data) {
        case std::reflect::AttrObject obj -> get_opt(obj.fields, field_name)
        default -> none<std::reflect::AttrValue>()
    };

std::Option<bool> std::reflect::AttrValue::as_bool(std::reflect::AttrValue self) =>
    switch (self) {
        case std::reflect::AttrBool b -> some(b.value)
        default -> none<bool>()
    };

std::Option<long> std::reflect::AttrValue::as_int(std::reflect::AttrValue self) =>
    switch (self) {
        case std::reflect::AttrInt n -> some(n.value)
        default -> none<long>()
    };

std::Option<double> std::reflect::AttrValue::as_float(std::reflect::AttrValue self) =>
    switch (self) {
        case std::reflect::AttrFloat f -> some(f.value)
        case std::reflect::AttrInt n -> some(n.value as double)
        default -> none<double>()
    };

std::Option<std::string> std::reflect::AttrValue::as_string(std::reflect::AttrValue self) =>
    switch (self) {
        case std::reflect::AttrString s -> some(s.value)
        default -> none<std::string>()
    };

/// Look up a string field on `self`, returning `None` if absent or wrong type.
std::Option<std::string> std::reflect::AttributeInfo::get_string(
    std::reflect::AttributeInfo self,
    std::string field_name
) {
    std::Option<std::reflect::AttrValue> fv = self.field(field_name);
    if (is_none(fv)) {
        return none<std::string>();
    }
    return unwrap_option(fv).as_string();
}

/// Look up an integer field on `self`, returning `None` if absent or wrong type.
std::Option<long> std::reflect::AttributeInfo::get_int(
    std::reflect::AttributeInfo self,
    std::string field_name
) {
    std::Option<std::reflect::AttrValue> fv = self.field(field_name);
    if (is_none(fv)) {
        return none<long>();
    }
    return unwrap_option(fv).as_int();
}

/// Look up a floating-point field on `self`, returning `None` if absent or wrong type.
std::Option<double> std::reflect::AttributeInfo::get_float(
    std::reflect::AttributeInfo self,
    std::string field_name
) {
    std::Option<std::reflect::AttrValue> fv = self.field(field_name);
    if (is_none(fv)) {
        return none<double>();
    }
    return unwrap_option(fv).as_float();
}

/// Look up a boolean field on `self`, returning `None` if absent or wrong type.
std::Option<bool> std::reflect::AttributeInfo::get_bool(
    std::reflect::AttributeInfo self,
    std::string field_name
) {
    std::Option<std::reflect::AttrValue> fv = self.field(field_name);
    if (is_none(fv)) {
        return none<bool>();
    }
    return unwrap_option(fv).as_bool();
}

std::Result<std::reflect::Value> attr_value_to_typed_value(
    std::reflect::Type target_t,
    std::reflect::AttrValue av
) {
    if (target_t.is_struct()) {
        std::Option<std::reflect::AttrValue[std::string]> obj_opt =
            switch (av) {
                case std::reflect::AttrObject obj -> some(obj.fields)
                default -> none<std::reflect::AttrValue[std::string]>()
            };
        if (is_none(obj_opt)) {
            return err<std::reflect::Value>("reflect: expected attribute object for struct " + target_t.name());
        }
        std::reflect::AttrValue[std::string] obj_fields = unwrap_option(obj_opt);
        std::Result<std::reflect::Value> inst_res = std::reflect::zero_value(target_t);
        if (is_error(inst_res)) {
            return inst_res;
        }
        std::reflect::Value inst = unwrap(inst_res);
        std::reflect::FieldInfo[] fs = target_t.fields();
        for (int i = 0; i < fs.length; i += 1) {
            std::reflect::FieldInfo f = fs[i];
            std::Option<std::reflect::AttrValue> f_av_opt = get_opt(obj_fields, f.name);
            if (is_none(f_av_opt)) {
                continue;
            }
            std::Result<std::reflect::Value> fv_res = attr_value_to_typed_value(f.field_type, unwrap_option(f_av_opt));
            if (is_error(fv_res)) {
                return fv_res;
            }
            std::Result<bool> sr = inst.set_field_at(f.index, unwrap(fv_res));
            if (is_error(sr)) {
                return err<std::reflect::Value>(unwrap_error(sr));
            }
        }
        return ok(inst);
    }
    if (target_t.is_enum()) {
        return switch (av) {
            case std::reflect::AttrString s -> std::reflect::make_enum(target_t, s.value)
            case std::reflect::AttrInt n -> std::reflect::make_enum_int(target_t, n.value as int)
            default -> err<std::reflect::Value>("reflect: expected enum attribute value")
        };
    }
    if (target_t.is_bool()) {
        return switch (av) {
            case std::reflect::AttrBool b -> ok(std::reflect::value_of(b.value))
            default -> err<std::reflect::Value>("reflect: expected bool attribute value")
        };
    }
    if (target_t.is_integer()) {
        return switch (av) {
            case std::reflect::AttrInt n -> {
                std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(target_t);
                if (is_error(slot_res)) { yield slot_res; }
                std::reflect::Value slot = unwrap(slot_res);
                std::Result<bool> sr = std::reflect::set_value(slot, std::reflect::value_of(n.value));
                if (is_error(sr)) { yield err<std::reflect::Value>(unwrap_error(sr)); }
                yield ok(slot);
            }
            default -> err<std::reflect::Value>("reflect: expected integer attribute value")
        };
    }
    if (target_t.is_float()) {
        return switch (av) {
            case std::reflect::AttrFloat f -> {
                std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(target_t);
                if (is_error(slot_res)) { yield slot_res; }
                std::reflect::Value slot = unwrap(slot_res);
                std::Result<bool> sr = std::reflect::set_value(slot, std::reflect::value_of(f.value));
                if (is_error(sr)) { yield err<std::reflect::Value>(unwrap_error(sr)); }
                yield ok(slot);
            }
            case std::reflect::AttrInt n -> {
                std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(target_t);
                if (is_error(slot_res)) { yield slot_res; }
                std::reflect::Value slot = unwrap(slot_res);
                std::Result<bool> sr = std::reflect::set_value(slot, std::reflect::value_of(n.value as double));
                if (is_error(sr)) { yield err<std::reflect::Value>(unwrap_error(sr)); }
                yield ok(slot);
            }
            default -> err<std::reflect::Value>("reflect: expected float attribute value")
        };
    }
    if (target_t.is_string()) {
        return switch (av) {
            case std::reflect::AttrString s -> ok(std::reflect::value_of(s.value))
            default -> err<std::reflect::Value>("reflect: expected string attribute value")
        };
    }
    return std::reflect::zero_value(target_t);
}

/// Reconstruct a typed `[[attribute]]` struct `A` from an `AttributeInfo`.
std::Result<A> std::reflect::attr_as<A>(std::reflect::AttributeInfo attr) {
    std::reflect::Type target_t = std::reflect::type_of<A>();
    if (attr.name != target_t.name() && attr.go_name != target_t.name() &&
        !std::string::has_suffix(target_t.go_name(), attr.go_name)) {
        return err<A>("reflect: attribute '" + attr.name + "' does not match type " + target_t.name());
    }
    std::Result<std::reflect::Value> v_res = attr_value_to_typed_value(target_t, attr.data);
    if (is_error(v_res)) {
        return err<A>(unwrap_error(v_res));
    }
    return std::reflect::reconstruct<A>(unwrap(v_res));
}

/// Find and reconstruct the first attribute of type `A` from `attrs`, returning `None` if absent.
std::Option<A> std::reflect::get_attribute<A>(std::reflect::AttributeInfo[] attrs) {
    std::reflect::Type target_t = std::reflect::type_of<A>();
    std::string target_name = target_t.name();
    for (int i = 0; i < attrs.length; i += 1) {
        if (attrs[i].name == target_name || attrs[i].go_name == target_name ||
            std::string::has_suffix(target_t.go_name(), attrs[i].go_name)) {
            std::Result<A> res = std::reflect::attr_as<A>(attrs[i]);
            if (is_ok(res)) {
                return some(unwrap(res));
            }
        }
    }
    return none<A>();
}

/// Find and reconstruct all attributes of type `A` from `attrs`.
A[] std::reflect::get_attributes<A>(std::reflect::AttributeInfo[] attrs) {
    std::reflect::Type target_t = std::reflect::type_of<A>();
    std::string target_name = target_t.name();
    std::List<A> out = std::List<A>::new();
    for (int i = 0; i < attrs.length; i += 1) {
        if (attrs[i].name == target_name || attrs[i].go_name == target_name ||
            std::string::has_suffix(target_t.go_name(), attrs[i].go_name)) {
            std::Result<A> res = std::reflect::attr_as<A>(attrs[i]);
            if (is_ok(res)) {
                push_back(&out, unwrap(res));
            }
        }
    }
    return as_slice(&out);
}

/// Convenience helper: get the first attribute `A` attached to type `T`.
std::Option<A> std::reflect::get_type_attribute<T, A>() =>
    std::reflect::get_attribute<A>(std::reflect::attributes_of<T>());

/// Convenience helper: get the first attribute `A` attached to function `fn`.
std::Option<A> std::reflect::get_func_attribute<A>(std::any fn) =>
    std::reflect::get_attribute<A>(std::reflect::func_attributes(fn));
