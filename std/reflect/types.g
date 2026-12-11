import std.prelude;
import std.container.list;
import std.option;
import std.string.string;
import std.string.compare;

struct std::reflect {}

type reflect = std::reflect;

/// Runtime kind tag matching Go-style `reflect.Kind`.
/// Discriminator order is coupled to `CppCodeGen::registerRttiType`.
enum std::reflect::Kind {
    Invalid,
    Bool,
    Int,
    Uint,
    Short,
    Ushort,
    Long,
    Ulong,
    Char,
    Uchar,
    Float,
    Double,
    SizeT,
    NullPtr,
    String,
    Pointer,
    Array,
    Slice,
    List,
    Ref,
    Option,
    Map,
    Tuple,
    Struct,
    Union,
    Enum,
    Func,
    Void
}

struct std::reflect::StructField {
    const char* name;
    ulong type_id;
    ulong offset;
    int index;
    bool is_const;
}

struct std::reflect::EnumEntry {
    const char* name;
    long value;
}

/// Runtime descriptor of a Glang type (Go `reflect.Type` equivalent).
struct std::reflect::Type {
    ulong id;
}

// Compiler runtime reflection intrinsics (lowered directly by CppCodeGen).
[[private, extern]] ulong __reflect_type_id<T>();
[[private, extern]] ulong __reflect_type_count();
[[private, extern]] ulong __reflect_type_id_at(int index);
[[private, extern]] int __reflect_t_kind(ulong tid);
[[private, extern]] const char* __reflect_t_name(ulong tid);
[[private, extern]] const char* __reflect_t_full_name(ulong tid);
[[private, extern]] ulong __reflect_t_size(ulong tid);
[[private, extern]] ulong __reflect_t_align(ulong tid);
[[private, extern]] bool __reflect_t_is_const(ulong tid);
[[private, extern]] bool __reflect_t_comparable(ulong tid);
[[private, extern]] ulong __reflect_t_elem(ulong tid);
[[private, extern]] ulong __reflect_t_key(ulong tid);
[[private, extern]] int __reflect_t_len(ulong tid);
[[private, extern]] ulong __reflect_t_unqual(ulong tid);
[[private, extern]] int __reflect_t_num_field(ulong tid);
[[private, extern]] const char* __reflect_t_field_name(ulong tid, int index);
[[private, extern]] ulong __reflect_t_field_type(ulong tid, int index);
[[private, extern]] ulong __reflect_t_field_offset(ulong tid, int index);
[[private, extern]] bool __reflect_t_field_is_const(ulong tid, int index);
[[private, extern]] int __reflect_t_num_enum(ulong tid);
[[private, extern]] const char* __reflect_t_enum_name(ulong tid, int index);
[[private, extern]] long __reflect_t_enum_value(ulong tid, int index);
[[private, extern]] int __reflect_t_num_in(ulong tid);
[[private, extern]] ulong __reflect_t_in(ulong tid, int index);
[[private, extern]] ulong __reflect_t_out(ulong tid);

const char* std::reflect::kind_name(std::reflect::Kind kind) {
    if (kind == std::reflect::Kind::Bool) { return "bool"; }
    if (kind == std::reflect::Kind::Int) { return "int"; }
    if (kind == std::reflect::Kind::Uint) { return "uint"; }
    if (kind == std::reflect::Kind::Short) { return "short"; }
    if (kind == std::reflect::Kind::Ushort) { return "ushort"; }
    if (kind == std::reflect::Kind::Long) { return "long"; }
    if (kind == std::reflect::Kind::Ulong) { return "ulong"; }
    if (kind == std::reflect::Kind::Char) { return "char"; }
    if (kind == std::reflect::Kind::Uchar) { return "uchar"; }
    if (kind == std::reflect::Kind::Float) { return "float"; }
    if (kind == std::reflect::Kind::Double) { return "double"; }
    if (kind == std::reflect::Kind::SizeT) { return "size_t"; }
    if (kind == std::reflect::Kind::NullPtr) { return "nullptr_t"; }
    if (kind == std::reflect::Kind::String) { return "String"; }
    if (kind == std::reflect::Kind::Pointer) { return "ptr"; }
    if (kind == std::reflect::Kind::Array) { return "array"; }
    if (kind == std::reflect::Kind::Slice) { return "slice"; }
    if (kind == std::reflect::Kind::List) { return "list"; }
    if (kind == std::reflect::Kind::Ref) { return "ref"; }
    if (kind == std::reflect::Kind::Option) { return "option"; }
    if (kind == std::reflect::Kind::Map) { return "map"; }
    if (kind == std::reflect::Kind::Tuple) { return "tuple"; }
    if (kind == std::reflect::Kind::Struct) { return "struct"; }
    if (kind == std::reflect::Kind::Union) { return "union"; }
    if (kind == std::reflect::Kind::Enum) { return "enum"; }
    if (kind == std::reflect::Kind::Func) { return "func"; }
    if (kind == std::reflect::Kind::Void) { return "void"; }
    return "invalid";
}

std::reflect::Type std::reflect::Type::invalid() =>
    std::reflect::Type{id: 0 as ulong};

std::reflect::Type std::reflect::Type::from_id(ulong tid) =>
    std::reflect::Type{id: tid};

/// Return the runtime type descriptor for `T`.
std::reflect::Type std::reflect::type_of<T>() =>
    std::reflect::Type{id: __reflect_type_id<T>()};

/// Return the runtime type descriptor for the static type of `val`.
std::reflect::Type std::reflect::type_of_val<T>(T val) =>
    std::reflect::Type{id: __reflect_type_id<T>()};

/// Return the unique runtime type ID for `T`.
ulong std::reflect::type_id<T>() => __reflect_type_id<T>();

/// Return every type registered in the program's runtime reflection table.
List<std::reflect::Type> std::reflect::all_types() {
    List<std::reflect::Type> list = List<std::reflect::Type>::new();
    ulong n = __reflect_type_count();
    int count = n as int;
    list.reserve(count);
    for (int i = 0; i < count; i = i + 1) {
        ulong tid = __reflect_type_id_at(i);
        if (tid != (0 as ulong)) {
            list.push(std::reflect::Type::from_id(tid));
        }
    }
    return list;
}

std::reflect::Type std::reflect::StructField::rtype(std::reflect::StructField* self) {
    if (self == nullptr) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(self.type_id);
}

bool std::reflect::Type::is_valid(std::reflect::Type* self) =>
    self != nullptr && self.id != (0 as ulong);

std::reflect::Kind std::reflect::Type::kind(std::reflect::Type* self) {
    if (self == nullptr) {
        return std::reflect::Kind::Invalid;
    }
    return __reflect_t_kind(self.id) as std::reflect::Kind;
}

const char* std::reflect::Type::name(std::reflect::Type* self) {
    if (self == nullptr) {
        return "";
    }
    return __reflect_t_name(self.id);
}

const char* std::reflect::Type::full_name(std::reflect::Type* self) {
    if (self == nullptr) {
        return "";
    }
    return __reflect_t_full_name(self.id);
}

const char* std::reflect::Type::string(std::reflect::Type* self) =>
    self.full_name();

ulong std::reflect::Type::size(std::reflect::Type* self) {
    if (self == nullptr) {
        return 0 as ulong;
    }
    return __reflect_t_size(self.id);
}

ulong std::reflect::Type::align(std::reflect::Type* self) {
    if (self == nullptr) {
        return 0 as ulong;
    }
    return __reflect_t_align(self.id);
}

bool std::reflect::Type::is_const(std::reflect::Type* self) {
    if (self == nullptr) {
        return false;
    }
    return __reflect_t_is_const(self.id);
}

bool std::reflect::Type::comparable(std::reflect::Type* self) {
    if (self == nullptr) {
        return false;
    }
    return __reflect_t_comparable(self.id);
}

std::reflect::Type std::reflect::Type::unqual(std::reflect::Type* self) {
    if (self == nullptr) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(__reflect_t_unqual(self.id));
}

bool std::reflect::Type::equals(std::reflect::Type* self, std::reflect::Type other) {
    if (self == nullptr) {
        return other.id == (0 as ulong);
    }
    return self.id == other.id;
}

[[infix_operator]]
bool `==`(std::reflect::Type a, std::reflect::Type b) => a.id == b.id;

[[infix_operator]]
bool `!=`(std::reflect::Type a, std::reflect::Type b) => a.id != b.id;

bool std::reflect::Type::is_bool(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Bool;

bool std::reflect::Type::is_signed_int(std::reflect::Type* self) {
    auto k = self.kind();
    return k == std::reflect::Kind::Int ||
           k == std::reflect::Kind::Short ||
           k == std::reflect::Kind::Long ||
           k == std::reflect::Kind::Char;
}

bool std::reflect::Type::is_unsigned_int(std::reflect::Type* self) {
    auto k = self.kind();
    return k == std::reflect::Kind::Uint ||
           k == std::reflect::Kind::Ushort ||
           k == std::reflect::Kind::Ulong ||
           k == std::reflect::Kind::Uchar ||
           k == std::reflect::Kind::SizeT;
}

bool std::reflect::Type::is_int(std::reflect::Type* self) =>
    self.is_signed_int() || self.is_unsigned_int();

bool std::reflect::Type::is_float(std::reflect::Type* self) {
    auto k = self.kind();
    return k == std::reflect::Kind::Float || k == std::reflect::Kind::Double;
}

bool std::reflect::Type::is_numeric(std::reflect::Type* self) =>
    self.is_int() || self.is_float();

bool std::reflect::Type::is_string(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::String;

bool std::reflect::Type::is_cstr(std::reflect::Type* self) {
    if (self.kind() != std::reflect::Kind::Pointer) {
        return false;
    }
    return self.elem().kind() == std::reflect::Kind::Char;
}

bool std::reflect::Type::is_pointer(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Pointer;

bool std::reflect::Type::is_array(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Array;

bool std::reflect::Type::is_slice(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Slice;

bool std::reflect::Type::is_list(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::List;

bool std::reflect::Type::is_ref(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Ref;

bool std::reflect::Type::is_option(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Option;

bool std::reflect::Type::is_map(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Map;

bool std::reflect::Type::is_tuple(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Tuple;

bool std::reflect::Type::is_struct(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Struct;

bool std::reflect::Type::is_union(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Union;

bool std::reflect::Type::is_enum(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Enum;

bool std::reflect::Type::is_func(std::reflect::Type* self) =>
    self.kind() == std::reflect::Kind::Func;

std::reflect::Type std::reflect::Type::elem(std::reflect::Type* self) {
    if (self == nullptr) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(__reflect_t_elem(self.id));
}

std::reflect::Type std::reflect::Type::key(std::reflect::Type* self) {
    if (self == nullptr) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(__reflect_t_key(self.id));
}

int std::reflect::Type::len(std::reflect::Type* self) {
    if (self == nullptr) {
        return 0;
    }
    return __reflect_t_len(self.id);
}

int std::reflect::Type::num_field(std::reflect::Type* self) {
    if (self == nullptr) {
        return 0;
    }
    return __reflect_t_num_field(self.id);
}

std::reflect::StructField std::reflect::Type::field(std::reflect::Type* self, int index) {
    if (self == nullptr || index < 0 || index >= self.num_field()) {
        return std::reflect::StructField{
            name: "", type_id: 0 as ulong, offset: 0 as ulong, index: -1, is_const: false
        };
    }
    return std::reflect::StructField{
        name: __reflect_t_field_name(self.id, index),
        type_id: __reflect_t_field_type(self.id, index),
        offset: __reflect_t_field_offset(self.id, index),
        index: index,
        is_const: __reflect_t_field_is_const(self.id, index)
    };
}

std::Option<std::reflect::StructField> std::reflect::Type::field_by_name(
    std::reflect::Type* self, const char* name) {
    if (self == nullptr || name == nullptr) {
        return std::none();
    }
    int n = self.num_field();
    for (int i = 0; i < n; i = i + 1) {
        auto f = self.field(i);
        if (std::string::compare(f.name, name) == 0) {
            return std::some(f);
        }
    }
    return std::none();
}

List<std::reflect::StructField> std::reflect::Type::fields(std::reflect::Type* self) {
    List<std::reflect::StructField> list = List<std::reflect::StructField>::new();
    int n = self.num_field();
    list.reserve(n);
    for (int i = 0; i < n; i = i + 1) {
        list.push(self.field(i));
    }
    return list;
}

int std::reflect::Type::num_enum(std::reflect::Type* self) {
    if (self == nullptr) {
        return 0;
    }
    return __reflect_t_num_enum(self.id);
}

std::reflect::EnumEntry std::reflect::Type::enum_entry(std::reflect::Type* self, int index) {
    if (self == nullptr || index < 0 || index >= self.num_enum()) {
        return std::reflect::EnumEntry{name: "", value: 0 as long};
    }
    return std::reflect::EnumEntry{
        name: __reflect_t_enum_name(self.id, index),
        value: __reflect_t_enum_value(self.id, index)
    };
}

std::Option<long> std::reflect::Type::enum_value_by_name(
    std::reflect::Type* self, const char* name) {
    if (self == nullptr || name == nullptr) {
        return std::none();
    }
    int n = self.num_enum();
    for (int i = 0; i < n; i = i + 1) {
        auto entry = self.enum_entry(i);
        if (std::string::compare(entry.name, name) == 0) {
            return std::some(entry.value);
        }
    }
    return std::none();
}

std::Option<const char*> std::reflect::Type::enum_name_by_value(
    std::reflect::Type* self, long value) {
    if (self == nullptr) {
        return std::none();
    }
    int n = self.num_enum();
    for (int i = 0; i < n; i = i + 1) {
        auto entry = self.enum_entry(i);
        if (entry.value == value) {
            return std::some(entry.name);
        }
    }
    return std::none();
}

List<std::reflect::EnumEntry> std::reflect::Type::enum_entries(std::reflect::Type* self) {
    List<std::reflect::EnumEntry> list = List<std::reflect::EnumEntry>::new();
    int n = self.num_enum();
    list.reserve(n);
    for (int i = 0; i < n; i = i + 1) {
        list.push(self.enum_entry(i));
    }
    return list;
}

int std::reflect::Type::num_in(std::reflect::Type* self) {
    if (self == nullptr) {
        return 0;
    }
    return __reflect_t_num_in(self.id);
}

std::reflect::Type std::reflect::Type::in_type(std::reflect::Type* self, int index) {
    if (self == nullptr || index < 0 || index >= self.num_in()) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(__reflect_t_in(self.id, index));
}

std::reflect::Type std::reflect::Type::out_type(std::reflect::Type* self) {
    if (self == nullptr) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(__reflect_t_out(self.id));
}

int std::reflect::Type::num_out(std::reflect::Type* self) {
    auto ret = self.out_type();
    if (!ret.is_valid() || ret.kind() == std::reflect::Kind::Void) {
        return 0;
    }
    return 1;
}
