import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.string;
import std.container.list;

/// Runtime type inspection, value manipulation, and attribute reflection.
struct std::reflect {}

/// Classification of a runtime Glang type.
enum std::reflect::Kind {
    InvalidKind,
    BoolKind,
    CharKind,
    UCharKind,
    ShortKind,
    UShortKind,
    IntKind,
    UIntKind,
    LongKind,
    ULongKind,
    SizeTKind,
    FloatKind,
    DoubleKind,
    StringKind,
    AnyKind,
    PointerKind,
    ArrayKind,
    SliceKind,
    MapKind,
    StructKind,
    UnionKind,
    EnumKind,
    TupleKind,
    FuncKind
}

/// Runtime descriptor for a Glang type.
struct std::reflect::Type {
    std::any raw;
}

/// Metadata describing a field of a reflected struct.
struct std::reflect::FieldInfo {
    std::string name;
    std::string go_name;
    int index;
    std::reflect::Type field_type;
    std::string glang_type;
    ulong offset;
}

/// Metadata describing a variant of a reflected tagged union.
struct std::reflect::UnionVariantInfo {
    int tag;
    std::string name;
    std::string go_name;
    std::reflect::Type variant_type;
}

/// Metadata describing a member of a reflected enum.
struct std::reflect::EnumMemberInfo {
    std::string name;
    int value;
}

/// Return a human-readable name for a `Kind`.
std::string std::reflect::Kind::to_string(std::reflect::Kind k) =>
    switch (k) {
        case std::reflect::Kind::InvalidKind -> "invalid"
        case std::reflect::Kind::BoolKind -> "bool"
        case std::reflect::Kind::CharKind -> "char"
        case std::reflect::Kind::UCharKind -> "uchar"
        case std::reflect::Kind::ShortKind -> "short"
        case std::reflect::Kind::UShortKind -> "ushort"
        case std::reflect::Kind::IntKind -> "int"
        case std::reflect::Kind::UIntKind -> "uint"
        case std::reflect::Kind::LongKind -> "long"
        case std::reflect::Kind::ULongKind -> "ulong"
        case std::reflect::Kind::SizeTKind -> "size_t"
        case std::reflect::Kind::FloatKind -> "float"
        case std::reflect::Kind::DoubleKind -> "double"
        case std::reflect::Kind::StringKind -> "std::string"
        case std::reflect::Kind::AnyKind -> "std::any"
        case std::reflect::Kind::PointerKind -> "pointer"
        case std::reflect::Kind::ArrayKind -> "array"
        case std::reflect::Kind::SliceKind -> "slice"
        case std::reflect::Kind::MapKind -> "map"
        case std::reflect::Kind::StructKind -> "struct"
        case std::reflect::Kind::UnionKind -> "union"
        case std::reflect::Kind::EnumKind -> "enum"
        case std::reflect::Kind::TupleKind -> "tuple"
        case std::reflect::Kind::FuncKind -> "func"
    };

std::string std::reflect::kind_name(std::reflect::Kind k) => k.to_string();

std::reflect::Kind reflect_kind_from_code(int code) {
    if (code == 1) { return std::reflect::Kind::BoolKind; }
    if (code == 2) { return std::reflect::Kind::CharKind; }
    if (code == 3) { return std::reflect::Kind::UCharKind; }
    if (code == 4) { return std::reflect::Kind::ShortKind; }
    if (code == 5) { return std::reflect::Kind::UShortKind; }
    if (code == 6) { return std::reflect::Kind::IntKind; }
    if (code == 7) { return std::reflect::Kind::UIntKind; }
    if (code == 8) { return std::reflect::Kind::LongKind; }
    if (code == 9) { return std::reflect::Kind::ULongKind; }
    if (code == 10) { return std::reflect::Kind::SizeTKind; }
    if (code == 11) { return std::reflect::Kind::FloatKind; }
    if (code == 12) { return std::reflect::Kind::DoubleKind; }
    if (code == 13) { return std::reflect::Kind::StringKind; }
    if (code == 14) { return std::reflect::Kind::AnyKind; }
    if (code == 15) { return std::reflect::Kind::PointerKind; }
    if (code == 16) { return std::reflect::Kind::ArrayKind; }
    if (code == 17) { return std::reflect::Kind::SliceKind; }
    if (code == 18) { return std::reflect::Kind::MapKind; }
    if (code == 19) { return std::reflect::Kind::StructKind; }
    if (code == 20) { return std::reflect::Kind::UnionKind; }
    if (code == 21) { return std::reflect::Kind::EnumKind; }
    if (code == 22) { return std::reflect::Kind::TupleKind; }
    if (code == 23) { return std::reflect::Kind::FuncKind; }
    return std::reflect::Kind::InvalidKind;
}

/// Obtain the runtime `Type` descriptor for static type `T`.
std::reflect::Type std::reflect::type_of<T>() {
    T zero;
    std::any ptr = &zero;
    return std::low::asm<std::reflect::Type>(
        "std__reflect__Type{raw: reflect.TypeOf(ptr).Elem()}"
    );
}

/// Obtain the runtime `Type` descriptor from an expression of type `T`.
std::reflect::Type std::reflect::type_of<T>(T val) {
    T copy = val;
    std::any ptr = &copy;
    return std::low::asm<std::reflect::Type>(
        "std__reflect__Type{raw: reflect.TypeOf(ptr).Elem()}"
    );
}

/// Look up a registered runtime `Type` by its Glang or Go name (supports trailing `*` and `[]`).
std::Option<std::reflect::Type> std::reflect::type_by_name(std::string type_name) {
    std::reflect::Type found = std::low::asm<std::reflect::Type>(
        "func() std__reflect__Type { if t := __glang_rt_type_by_name(type_name); t != nil { return std__reflect__Type{raw: t} }; return std__reflect__Type{} }()"
    );
    if (!found.is_valid()) {
        return none<std::reflect::Type>();
    }
    return some(found);
}

/// Report whether `self` represents a valid runtime type.
bool std::reflect::Type::is_valid(std::reflect::Type self) =>
    std::low::asm<bool>(
        "func() bool { t, ok := self.raw.(reflect.Type); return ok && t != nil }()"
    );

/// Report whether two `Type` descriptors refer to the exact same runtime type.
bool std::reflect::Type::equals(std::reflect::Type self, std::reflect::Type other) =>
    std::low::asm<bool>(
        "func() bool { a, okA := self.raw.(reflect.Type); b, okB := other.raw.(reflect.Type); return okA && okB && a != nil && b != nil && a == b }()"
    );

bool std::reflect::same_type(std::reflect::Type a, std::reflect::Type b) => a.equals(b);

/// Return the `Kind` of `self`.
std::reflect::Kind std::reflect::Type::kind(std::reflect::Type self) {
    int code = std::low::asm<int>(
        "func() int32 {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil { return 0 }\n  if __glang_rt_union_meta(t) != nil { return 20 }\n  if __glang_rt_enum_meta(t) != nil { return 21 }\n  switch t.Kind() {\n  case reflect.Bool: return 1\n  case reflect.Uint8: return 3\n  case reflect.Int16: return 4\n  case reflect.Uint16: return 5\n  case reflect.Int32: return 6\n  case reflect.Uint32: return 7\n  case reflect.Int64: return 8\n  case reflect.Uint64: return 9\n  case reflect.Uint: return 10\n  case reflect.Int:\n    if t.Bits() == 32 { return 6 }\n    return 8\n  case reflect.Float32: return 11\n  case reflect.Float64: return 12\n  case reflect.String: return 13\n  case reflect.Interface:\n    if t.NumMethod() == 0 { return 14 }\n    return 0\n  case reflect.Ptr: return 15\n  case reflect.Array: return 16\n  case reflect.Slice: return 17\n  case reflect.Func: return 23\n  case reflect.Struct:\n    if strings.HasPrefix(t.Name(), \"__GlangMap[\") { return 18 }\n    if t.Name() == \"\" && t.NumField() > 0 && t.Field(0).Name == \"F0\" { return 22 }\n    return 19\n  }\n  return 0\n}()"
    );
    return reflect_kind_from_code(code);
}

std::reflect::Kind std::reflect::kind(std::reflect::Type t) => t.kind();

/// Return the Glang type name of `self`.
std::string std::reflect::Type::name(std::reflect::Type self) =>
    std::low::asm<std::string>(
        "func() string { t, ok := self.raw.(reflect.Type); if !ok || t == nil { return \"invalid\" }; return __glang_rt_type_name(t) }()"
    );

std::string std::reflect::name(std::reflect::Type t) => t.name();

/// Return the underlying Go type string of `self`.
std::string std::reflect::Type::go_name(std::reflect::Type self) =>
    std::low::asm<std::string>(
        "func() string { t, ok := self.raw.(reflect.Type); if !ok || t == nil { return \"<invalid>\" }; return t.String() }()"
    );

/// Return the size in bytes of a value of type `self`.
ulong std::reflect::Type::size(std::reflect::Type self) =>
    std::low::asm<ulong>(
        "func() uint64 { t, ok := self.raw.(reflect.Type); if !ok || t == nil { return 0 }; return uint64(t.Size()) }()"
    );

/// Return the alignment in bytes of type `self`.
ulong std::reflect::Type::align(std::reflect::Type self) =>
    std::low::asm<ulong>(
        "func() uint64 { t, ok := self.raw.(reflect.Type); if !ok || t == nil { return 0 }; return uint64(t.Align()) }()"
    );

bool std::reflect::Type::is_bool(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::BoolKind;

bool std::reflect::Type::is_signed_int(std::reflect::Type self) {
    std::reflect::Kind k = self.kind();
    return k == std::reflect::Kind::CharKind || k == std::reflect::Kind::ShortKind ||
           k == std::reflect::Kind::IntKind || k == std::reflect::Kind::LongKind;
}

bool std::reflect::Type::is_unsigned_int(std::reflect::Type self) {
    std::reflect::Kind k = self.kind();
    return k == std::reflect::Kind::UCharKind || k == std::reflect::Kind::UShortKind ||
           k == std::reflect::Kind::UIntKind || k == std::reflect::Kind::ULongKind ||
           k == std::reflect::Kind::SizeTKind;
}

bool std::reflect::Type::is_integer(std::reflect::Type self) =>
    self.is_signed_int() || self.is_unsigned_int();

bool std::reflect::Type::is_float(std::reflect::Type self) {
    std::reflect::Kind k = self.kind();
    return k == std::reflect::Kind::FloatKind || k == std::reflect::Kind::DoubleKind;
}

bool std::reflect::Type::is_numeric(std::reflect::Type self) =>
    self.is_integer() || self.is_float();

bool std::reflect::Type::is_string(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::StringKind;

bool std::reflect::Type::is_primitive(std::reflect::Type self) =>
    self.is_bool() || self.is_numeric() || self.is_string();

bool std::reflect::Type::is_any(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::AnyKind;

bool std::reflect::Type::is_pointer(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::PointerKind;

bool std::reflect::Type::is_array(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::ArrayKind;

bool std::reflect::Type::is_slice(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::SliceKind;

bool std::reflect::Type::is_map(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::MapKind;

bool std::reflect::Type::is_struct(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::StructKind;

bool std::reflect::Type::is_union(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::UnionKind;

bool std::reflect::Type::is_enum(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::EnumKind;

bool std::reflect::Type::is_tuple(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::TupleKind;

bool std::reflect::Type::is_func(std::reflect::Type self) =>
    self.kind() == std::reflect::Kind::FuncKind;

bool std::reflect::Type::is_list(std::reflect::Type self) =>
    self.is_struct() && std::string::has_prefix(self.name(), "std::List<");

bool std::reflect::Type::is_option(std::reflect::Type self) =>
    self.is_union() && std::string::has_prefix(self.name(), "std::Option<");

bool std::reflect::Type::is_result(std::reflect::Type self) =>
    self.is_union() && std::string::has_prefix(self.name(), "std::Result<");

/// Return the element type of a Pointer, Slice, Array, or `std::List<T>`, or `None`.
std::Option<std::reflect::Type> std::reflect::Type::elem(std::reflect::Type self) {
    if (self.is_list()) {
        std::reflect::FieldInfo[] fs = self.fields();
        if (fs.length > 0) {
            return fs[0].field_type.elem();
        }
        return none<std::reflect::Type>();
    }
    std::reflect::Type out = std::low::asm<std::reflect::Type>(
        "func() std__reflect__Type {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil { return std__reflect__Type{} }\n  if t.Kind() == reflect.Ptr || t.Kind() == reflect.Slice || t.Kind() == reflect.Array {\n    return std__reflect__Type{raw: t.Elem()}\n  }\n  return std__reflect__Type{}\n}()"
    );
    if (!out.is_valid()) {
        return none<std::reflect::Type>();
    }
    return some(out);
}

/// Return the key type of a Map `V[K]`, or `None`.
std::Option<std::reflect::Type> std::reflect::Type::key_type(std::reflect::Type self) {
    if (!self.is_map()) {
        return none<std::reflect::Type>();
    }
    std::reflect::Type out = std::low::asm<std::reflect::Type>(
        "func() std__reflect__Type {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil || t.Kind() != reflect.Struct { return std__reflect__Type{} }\n  if ef, ok := t.FieldByName(\"entries\"); ok && ef.Type.Kind() == reflect.Slice {\n    if kf, okK := ef.Type.Elem().FieldByName(\"key\"); okK {\n      return std__reflect__Type{raw: kf.Type}\n    }\n  }\n  return std__reflect__Type{}\n}()"
    );
    if (!out.is_valid()) {
        return none<std::reflect::Type>();
    }
    return some(out);
}

/// Return the value/element type of a Map, Pointer, Slice, Array, or List, or `None`.
std::Option<std::reflect::Type> std::reflect::Type::value_type(std::reflect::Type self) {
    if (self.is_map()) {
        std::reflect::Type out = std::low::asm<std::reflect::Type>(
            "func() std__reflect__Type {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil || t.Kind() != reflect.Struct { return std__reflect__Type{} }\n  if ef, ok := t.FieldByName(\"entries\"); ok && ef.Type.Kind() == reflect.Slice {\n    if vf, okV := ef.Type.Elem().FieldByName(\"value\"); okV {\n      return std__reflect__Type{raw: vf.Type}\n    }\n  }\n  return std__reflect__Type{}\n}()"
        );
        if (!out.is_valid()) {
            return none<std::reflect::Type>();
        }
        return some(out);
    }
    return self.elem();
}

/// Return the fixed length of an Array type, or `None`.
std::Option<int> std::reflect::Type::array_len(std::reflect::Type self) {
    if (!self.is_array()) {
        return none<int>();
    }
    int n = std::low::asm<int>(
        "func() int32 { t, ok := self.raw.(reflect.Type); if !ok || t == nil || t.Kind() != reflect.Array { return -1 }; return int32(t.Len()) }()"
    );
    if (n < 0) {
        return none<int>();
    }
    return some(n);
}

/// Return metadata for all fields of a Struct type.
std::reflect::FieldInfo[] std::reflect::Type::fields(std::reflect::Type self) {
    if (!self.is_struct()) {
        return [];
    }
    return std::low::asm<std::reflect::FieldInfo[]>(
        "func() []std__reflect__FieldInfo {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil || t.Kind() != reflect.Struct { return nil }\n  meta := __glang_rt_struct_meta(t)\n  n := t.NumField()\n  out := make([]std__reflect__FieldInfo, 0, n)\n  for i := 0; i < n; i++ {\n    f := t.Field(i)\n    gName := f.Name\n    glangType := __glang_rt_type_name(f.Type)\n    if meta != nil && i < len(meta.Fields) {\n      gName = meta.Fields[i].Name\n      if meta.Fields[i].GlangType != \"\" { glangType = meta.Fields[i].GlangType }\n    }\n    out = append(out, std__reflect__FieldInfo{\n      name: gName,\n      go_name: f.Name,\n      index: int32(i),\n      field_type: std__reflect__Type{raw: f.Type},\n      glang_type: glangType,\n      offset: uint64(f.Offset),\n    })\n  }\n  return out\n}()"
    );
}

std::reflect::FieldInfo[] std::reflect::fields(std::reflect::Type t) => t.fields();

/// Return the number of fields of a Struct type.
int std::reflect::Type::num_fields(std::reflect::Type self) => self.fields().length;

/// Return metadata for field at `index`, or `None`.
std::Option<std::reflect::FieldInfo> std::reflect::Type::field(std::reflect::Type self, int index) {
    std::reflect::FieldInfo[] fs = self.fields();
    if (index < 0 || index >= fs.length) {
        return none<std::reflect::FieldInfo>();
    }
    return some(fs[index]);
}

/// Look up field metadata by Glang or Go field name, returning `None` if absent.
std::Option<std::reflect::FieldInfo> std::reflect::Type::field_by_name(std::reflect::Type self, std::string field_name) {
    std::reflect::FieldInfo[] fs = self.fields();
    for (int i = 0; i < fs.length; i += 1) {
        if (fs[i].name == field_name || fs[i].go_name == field_name) {
            return some(fs[i]);
        }
    }
    return none<std::reflect::FieldInfo>();
}

/// Return element types for a Tuple type.
std::reflect::Type[] std::reflect::Type::tuple_elements(std::reflect::Type self) {
    if (!self.is_tuple()) {
        return [];
    }
    return std::low::asm<std::reflect::Type[]>(
        "func() []std__reflect__Type {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil || t.Kind() != reflect.Struct { return nil }\n  n := t.NumField()\n  out := make([]std__reflect__Type, n)\n  for i := 0; i < n; i++ { out[i] = std__reflect__Type{raw: t.Field(i).Type} }\n  return out\n}()"
    );
}

/// Return variant descriptors for a tagged Union type.
std::reflect::UnionVariantInfo[] std::reflect::Type::union_variants(std::reflect::Type self) {
    if (!self.is_union()) {
        return [];
    }
    return std::low::asm<std::reflect::UnionVariantInfo[]>(
        "func() []std__reflect__UnionVariantInfo {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil { return nil }\n  um := __glang_rt_union_meta(t)\n  if um == nil { return nil }\n  out := make([]std__reflect__UnionVariantInfo, len(um.Variants))\n  for i, v := range um.Variants {\n    out[i] = std__reflect__UnionVariantInfo{\n      tag: v.Tag,\n      name: v.Name,\n      go_name: v.GoName,\n      variant_type: std__reflect__Type{raw: v.Type},\n    }\n  }\n  return out\n}()"
    );
}

std::reflect::UnionVariantInfo[] std::reflect::union_variants(std::reflect::Type t) =>
    t.union_variants();

/// Return member descriptors for an Enum type.
std::reflect::EnumMemberInfo[] std::reflect::Type::enum_members(std::reflect::Type self) {
    if (!self.is_enum()) {
        return [];
    }
    return std::low::asm<std::reflect::EnumMemberInfo[]>(
        "func() []std__reflect__EnumMemberInfo {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil { return nil }\n  em := __glang_rt_enum_meta(t)\n  if em == nil { return nil }\n  out := make([]std__reflect__EnumMemberInfo, len(em.Members))\n  for i, m := range em.Members {\n    out[i] = std__reflect__EnumMemberInfo{name: m.Name, value: m.Value}\n  }\n  return out\n}()"
    );
}

std::reflect::EnumMemberInfo[] std::reflect::enum_members(std::reflect::Type t) =>
    t.enum_members();

/// Return parameter types for a Function type.
std::reflect::Type[] std::reflect::Type::param_types(std::reflect::Type self) {
    if (!self.is_func()) {
        return [];
    }
    return std::low::asm<std::reflect::Type[]>(
        "func() []std__reflect__Type {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil || t.Kind() != reflect.Func { return nil }\n  out := make([]std__reflect__Type, t.NumIn())\n  for i := 0; i < t.NumIn(); i++ { out[i] = std__reflect__Type{raw: t.In(i)} }\n  return out\n}()"
    );
}

/// Return the return type of a Function type, or `None` for `void` functions.
std::Option<std::reflect::Type> std::reflect::Type::return_type(std::reflect::Type self) {
    if (!self.is_func()) {
        return none<std::reflect::Type>();
    }
    std::reflect::Type out = std::low::asm<std::reflect::Type>(
        "func() std__reflect__Type {\n  t, ok := self.raw.(reflect.Type)\n  if !ok || t == nil || t.Kind() != reflect.Func || t.NumOut() == 0 { return std__reflect__Type{} }\n  return std__reflect__Type{raw: t.Out(0)}\n}()"
    );
    if (!out.is_valid()) {
        return none<std::reflect::Type>();
    }
    return some(out);
}
