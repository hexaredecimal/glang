import std.prelude;
import std.container.list;
import std.memory.rc;
import std.option;
import std.panic;
import std.string.string;
import std.string.compare;
import std.string.len;
import std.reflect.types;

/// Runtime handle to a typed Glang value (Go `reflect.Value` equivalent).
/// Holds an internal `Ref<void>` owner when backing memory is boxed or
/// dynamically allocated via `new_of`/`zero_of`, so copies remain memory-safe.
struct std::reflect::Value {
    ulong type_id;
    void* ptr;
    bool writable;
    Ref<void> owner;
}

struct std::reflect::MapEntry {
    std::reflect::Value key;
    std::reflect::Value value;
}

// Runtime reflection value intrinsics (lowered directly by CppCodeGen).
[[private, extern]] Ref<void> __reflect_box<T>(T value);
[[private, extern]] void* __reflect_to_void_ptr<T>(T* ptr);
[[private, extern]] T __reflect_deref_as<T>(void* ptr);
[[private, extern]] void* __reflect_ref_ptr(Ref<void> r);
[[private, extern]] Ref<void> __reflect_make_zero(ulong tid);
[[private, extern]] Ref<void> __reflect_clone_ptr(ulong tid, void* ptr);
[[private, extern]] bool __reflect_assign_ptr(ulong tid, void* dst, void* src);
[[private, extern]] bool __reflect_equals_ptr(ulong tid, void* a, void* b);
[[private, extern]] bool __reflect_get_bool(ulong tid, void* ptr);
[[private, extern]] bool __reflect_set_bool(ulong tid, void* ptr, bool v);
[[private, extern]] long __reflect_get_int(ulong tid, void* ptr);
[[private, extern]] bool __reflect_set_int(ulong tid, void* ptr, long v);
[[private, extern]] ulong __reflect_get_uint(ulong tid, void* ptr);
[[private, extern]] bool __reflect_set_uint(ulong tid, void* ptr, ulong v);
[[private, extern]] double __reflect_get_float(ulong tid, void* ptr);
[[private, extern]] bool __reflect_set_float(ulong tid, void* ptr, double v);
[[private, extern]] const char* __reflect_get_string(ulong tid, void* ptr);
[[private, extern]] bool __reflect_set_string(ulong tid, void* ptr, const char* v);
[[private, extern]] void* __reflect_field_ptr(ulong tid, void* ptr, int index);
[[private, extern]] int __reflect_seq_len(ulong tid, void* ptr);
[[private, extern]] void* __reflect_seq_elem_ptr(ulong tid, void* ptr, int index);
[[private, extern]] bool __reflect_seq_append(ulong tid, void* ptr, void* elem);
[[private, extern]] bool __reflect_seq_resize(ulong tid, void* ptr, int n);
[[private, extern]] void* __reflect_deref_ptr(ulong tid, void* ptr);
[[private, extern]] bool __reflect_ref_is_null(ulong tid, void* ptr);
[[private, extern]] bool __reflect_ref_alloc(ulong tid, void* ptr);
[[private, extern]] bool __reflect_opt_is_some(ulong tid, void* ptr);
[[private, extern]] void* __reflect_opt_val_ptr(ulong tid, void* ptr);
[[private, extern]] bool __reflect_opt_set_some(ulong tid, void* ptr, void* val);
[[private, extern]] bool __reflect_opt_set_none(ulong tid, void* ptr);
[[private, extern]] long __reflect_enum_get(ulong tid, void* ptr);
[[private, extern]] bool __reflect_enum_set(ulong tid, void* ptr, long val);
[[private, extern]] int __reflect_map_len(ulong tid, void* ptr);
[[private, extern]] Ref<void> __reflect_map_snapshot(ulong tid, void* ptr);
[[private, extern]] int __reflect_map_snapshot_len(Ref<void> snap);
[[private, extern]] void* __reflect_map_snapshot_key(Ref<void> snap, int index);
[[private, extern]] void* __reflect_map_snapshot_val(Ref<void> snap, int index);
[[private, extern]] void* __reflect_map_lookup(ulong tid, void* ptr, void* key);
[[private, extern]] bool __reflect_map_set(ulong tid, void* ptr, void* key, void* val);
[[private, extern]] bool __reflect_map_delete(ulong tid, void* ptr, void* key);

std::reflect::Value std::reflect::Value::invalid() =>
    std::reflect::Value{
        type_id: 0 as ulong,
        ptr: nullptr,
        writable: false,
        owner: Ref<void>::null()
    };

/// Wrap a value copy as a non-addressable `Value` (Go `reflect.ValueOf(v)`).
std::reflect::Value std::reflect::value_of<T>(T val) {
    ulong tid = __reflect_type_id<T>();
    Ref<void> owner = __reflect_box<T>(val);
    void* raw = __reflect_ref_ptr(owner);
    return std::reflect::Value{
        type_id: tid,
        ptr: raw,
        writable: false,
        owner: owner
    };
}

/// Wrap a pointer target as an addressable, settable `Value` (Go `reflect.ValueOf(&v).Elem()`).
std::reflect::Value std::reflect::value_of_ptr<T>(T* ptr) {
    ulong tid = __reflect_type_id<T>();
    void* raw = __reflect_to_void_ptr<T>(ptr);
    auto t = std::reflect::Type::from_id(tid);
    return std::reflect::Value{
        type_id: tid,
        ptr: raw,
        writable: raw != nullptr && !t.is_const(),
        owner: Ref<void>::null()
    };
}

/// Wrap a raw `(Type, void*)` pair as an addressable `Value`.
std::reflect::Value std::reflect::value_at(std::reflect::Type t, void* ptr) {
    if (!t.is_valid() || ptr == nullptr) {
        return std::reflect::Value::invalid();
    }
    return std::reflect::Value{
        type_id: t.id,
        ptr: ptr,
        writable: !t.is_const(),
        owner: Ref<void>::null()
    };
}

/// Allocate a new zero-initialized, settable `Value` for type `t` (Go `reflect.New(t).Elem()`).
std::reflect::Value std::reflect::new_of(std::reflect::Type t) {
    if (!t.is_valid()) {
        return std::reflect::Value::invalid();
    }
    ulong baseId = t.unqual().id;
    Ref<void> owner = __reflect_make_zero(baseId);
    void* raw = __reflect_ref_ptr(owner);
    if (raw == nullptr) {
        return std::reflect::Value::invalid();
    }
    return std::reflect::Value{
        type_id: baseId,
        ptr: raw,
        writable: true,
        owner: owner
    };
}

std::reflect::Value std::reflect::new_of<T>() =>
    std::reflect::new_of(std::reflect::type_of<T>());

/// Return a read-only zero `Value` for type `t` (Go `reflect.Zero(t)`).
std::reflect::Value std::reflect::zero_of(std::reflect::Type t) {
    auto v = std::reflect::new_of(t);
    v.writable = false;
    return v;
}

std::reflect::Value std::reflect::zero_of<T>() =>
    std::reflect::zero_of(std::reflect::type_of<T>());

std::reflect::Type std::reflect::Value::rtype(std::reflect::Value* self) {
    if (self == nullptr) {
        return std::reflect::Type::invalid();
    }
    return std::reflect::Type::from_id(self.type_id);
}

std::reflect::Kind std::reflect::Value::kind(std::reflect::Value* self) =>
    self.rtype().kind();

bool std::reflect::Value::is_valid(std::reflect::Value* self) =>
    self != nullptr && self.type_id != (0 as ulong) && self.ptr != nullptr;

bool std::reflect::Value::can_set(std::reflect::Value* self) =>
    self.is_valid() && self.writable;

bool std::reflect::Value::can_addr(std::reflect::Value* self) =>
    self.is_valid();

void* std::reflect::Value::raw_ptr(std::reflect::Value* self) {
    if (self == nullptr) {
        return nullptr;
    }
    return self.ptr;
}

bool std::reflect::Value::is_nil(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return true;
    }
    auto k = self.kind();
    if (k == std::reflect::Kind::NullPtr) {
        return true;
    }
    if (k == std::reflect::Kind::Pointer) {
        return __reflect_deref_ptr(self.type_id, self.ptr) == nullptr;
    }
    if (k == std::reflect::Kind::Ref) {
        return __reflect_ref_is_null(self.type_id, self.ptr);
    }
    if (k == std::reflect::Kind::Option) {
        return !__reflect_opt_is_some(self.type_id, self.ptr);
    }
    return false;
}

bool std::reflect::Value::equals(std::reflect::Value* self, std::reflect::Value other) {
    if (!self.is_valid() && !other.is_valid()) {
        return true;
    }
    if (!self.is_valid() || !other.is_valid()) {
        return false;
    }
    if (self.rtype().unqual().id != other.rtype().unqual().id) {
        return false;
    }
    return __reflect_equals_ptr(self.type_id, self.ptr, other.ptr);
}

std::reflect::Value std::reflect::Value::clone_value(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return std::reflect::Value::invalid();
    }
    Ref<void> cloned = __reflect_clone_ptr(self.type_id, self.ptr);
    void* raw = __reflect_ref_ptr(cloned);
    if (raw == nullptr) {
        return std::reflect::Value::invalid();
    }
    auto unq = self.rtype().unqual();
    return std::reflect::Value{
        type_id: unq.id,
        ptr: raw,
        writable: true,
        owner: cloned
    };
}

bool std::reflect::Value::set(std::reflect::Value* self, std::reflect::Value src) {
    if (!self.can_set() || !src.is_valid()) {
        return false;
    }
    if (self.rtype().unqual().id != src.rtype().unqual().id) {
        return false;
    }
    return __reflect_assign_ptr(self.type_id, self.ptr, src.ptr);
}

bool std::reflect::Value::get_bool(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return false;
    }
    return __reflect_get_bool(self.type_id, self.ptr);
}

bool std::reflect::Value::set_bool(std::reflect::Value* self, bool v) {
    if (!self.can_set()) {
        return false;
    }
    return __reflect_set_bool(self.type_id, self.ptr, v);
}

long std::reflect::Value::get_int(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return 0 as long;
    }
    if (self.kind() == std::reflect::Kind::Enum) {
        return __reflect_enum_get(self.type_id, self.ptr);
    }
    return __reflect_get_int(self.type_id, self.ptr);
}

bool std::reflect::Value::set_int(std::reflect::Value* self, long v) {
    if (!self.can_set()) {
        return false;
    }
    if (self.kind() == std::reflect::Kind::Enum) {
        return __reflect_enum_set(self.type_id, self.ptr, v);
    }
    return __reflect_set_int(self.type_id, self.ptr, v);
}

ulong std::reflect::Value::get_uint(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return 0 as ulong;
    }
    return __reflect_get_uint(self.type_id, self.ptr);
}

bool std::reflect::Value::set_uint(std::reflect::Value* self, ulong v) {
    if (!self.can_set()) {
        return false;
    }
    return __reflect_set_uint(self.type_id, self.ptr, v);
}

double std::reflect::Value::get_float(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return 0.0;
    }
    auto t = self.rtype();
    if (t.is_float()) {
        return __reflect_get_float(self.type_id, self.ptr);
    }
    if (t.is_signed_int()) {
        return (__reflect_get_int(self.type_id, self.ptr)) as double;
    }
    if (t.is_unsigned_int()) {
        return (__reflect_get_uint(self.type_id, self.ptr)) as double;
    }
    return 0.0;
}

bool std::reflect::Value::set_float(std::reflect::Value* self, double v) {
    if (!self.can_set()) {
        return false;
    }
    return __reflect_set_float(self.type_id, self.ptr, v);
}

const char* std::reflect::Value::get_cstr(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return "";
    }
    return __reflect_get_string(self.type_id, self.ptr);
}

String std::reflect::Value::get_string(std::reflect::Value* self) =>
    String::from(self.get_cstr());

bool std::reflect::Value::set_string(std::reflect::Value* self, const char* v) {
    if (!self.can_set()) {
        return false;
    }
    return __reflect_set_string(self.type_id, self.ptr, v);
}

bool std::reflect::Value::set_string(std::reflect::Value* self, String v) =>
    self.set_string(v.c_str());

int std::reflect::Value::num_field(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return 0;
    }
    return self.rtype().num_field();
}

const char* std::reflect::Value::field_name(std::reflect::Value* self, int index) {
    if (!self.is_valid()) {
        return "";
    }
    return self.rtype().field(index).name;
}

std::reflect::Value std::reflect::Value::field(std::reflect::Value* self, int index) {
    if (!self.is_valid() || index < 0 || index >= self.num_field()) {
        return std::reflect::Value::invalid();
    }
    auto fInfo = self.rtype().field(index);
    void* fPtr = __reflect_field_ptr(self.type_id, self.ptr, index);
    if (fPtr == nullptr || fInfo.type_id == (0 as ulong)) {
        return std::reflect::Value::invalid();
    }
    return std::reflect::Value{
        type_id: fInfo.type_id,
        ptr: fPtr,
        writable: self.writable && !fInfo.is_const,
        owner: self.owner
    };
}

std::Option<std::reflect::Value> std::reflect::Value::field_by_name(
    std::reflect::Value* self, const char* name) {
    if (!self.is_valid() || name == nullptr) {
        return std::none();
    }
    auto opt = self.rtype().field_by_name(name);
    if (opt.is_none()) {
        return std::none();
    }
    auto fInfo = opt.unwrap();
    auto v = self.field(fInfo.index);
    if (!v.is_valid()) {
        return std::none();
    }
    return std::some(v);
}

int std::reflect::Value::len(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return 0;
    }
    auto k = self.kind();
    if (k == std::reflect::Kind::Array ||
        k == std::reflect::Kind::Slice ||
        k == std::reflect::Kind::List) {
        return __reflect_seq_len(self.type_id, self.ptr);
    }
    if (k == std::reflect::Kind::Map) {
        return __reflect_map_len(self.type_id, self.ptr);
    }
    if (k == std::reflect::Kind::Tuple) {
        return self.num_field();
    }
    if (k == std::reflect::Kind::String || self.rtype().is_cstr()) {
        return self.get_cstr().length() as int;
    }
    return 0;
}

std::reflect::Value std::reflect::Value::index(std::reflect::Value* self, int i) {
    if (!self.is_valid() || i < 0) {
        return std::reflect::Value::invalid();
    }
    auto k = self.kind();
    if (k == std::reflect::Kind::Tuple) {
        return self.field(i);
    }
    if (k != std::reflect::Kind::Array &&
        k != std::reflect::Kind::Slice &&
        k != std::reflect::Kind::List) {
        return std::reflect::Value::invalid();
    }
    int n = __reflect_seq_len(self.type_id, self.ptr);
    if (i >= n) {
        return std::reflect::Value::invalid();
    }
    void* ePtr = __reflect_seq_elem_ptr(self.type_id, self.ptr, i);
    auto elemT = self.rtype().elem();
    if (ePtr == nullptr || !elemT.is_valid()) {
        return std::reflect::Value::invalid();
    }
    return std::reflect::Value{
        type_id: elemT.id,
        ptr: ePtr,
        writable: self.writable && !elemT.is_const(),
        owner: self.owner
    };
}

bool std::reflect::Value::append(std::reflect::Value* self, std::reflect::Value elem) {
    if (!self.can_set() || !elem.is_valid()) {
        return false;
    }
    auto k = self.kind();
    if (k != std::reflect::Kind::List && k != std::reflect::Kind::Slice) {
        return false;
    }
    if (self.rtype().elem().unqual().id != elem.rtype().unqual().id) {
        return false;
    }
    return __reflect_seq_append(self.type_id, self.ptr, elem.ptr);
}

bool std::reflect::Value::resize(std::reflect::Value* self, int n) {
    if (!self.can_set() || n < 0) {
        return false;
    }
    auto k = self.kind();
    if (k != std::reflect::Kind::List && k != std::reflect::Kind::Slice) {
        return false;
    }
    return __reflect_seq_resize(self.type_id, self.ptr, n);
}

std::reflect::Value std::reflect::Value::append_zero(std::reflect::Value* self) {
    if (!self.can_set()) {
        return std::reflect::Value::invalid();
    }
    auto k = self.kind();
    if (k != std::reflect::Kind::List && k != std::reflect::Kind::Slice) {
        return std::reflect::Value::invalid();
    }
    int oldLen = self.len();
    if (!self.resize(oldLen + 1)) {
        return std::reflect::Value::invalid();
    }
    return self.index(oldLen);
}

std::reflect::Value std::reflect::Value::elem(std::reflect::Value* self) {
    if (!self.is_valid()) {
        return std::reflect::Value::invalid();
    }
    auto k = self.kind();
    auto elemT = self.rtype().elem();
    if (!elemT.is_valid()) {
        return std::reflect::Value::invalid();
    }
    if (k == std::reflect::Kind::Pointer) {
        void* inner = __reflect_deref_ptr(self.type_id, self.ptr);
        if (inner == nullptr) {
            return std::reflect::Value::invalid();
        }
        return std::reflect::Value{
            type_id: elemT.id,
            ptr: inner,
            writable: !elemT.is_const(),
            owner: Ref<void>::null()
        };
    }
    if (k == std::reflect::Kind::Ref) {
        void* inner = __reflect_deref_ptr(self.type_id, self.ptr);
        if (inner == nullptr) {
            return std::reflect::Value::invalid();
        }
        return std::reflect::Value{
            type_id: elemT.id,
            ptr: inner,
            writable: !elemT.is_const(),
            owner: self.owner
        };
    }
    if (k == std::reflect::Kind::Option) {
        void* inner = __reflect_opt_val_ptr(self.type_id, self.ptr);
        if (inner == nullptr) {
            return std::reflect::Value::invalid();
        }
        return std::reflect::Value{
            type_id: elemT.id,
            ptr: inner,
            writable: self.writable && !elemT.is_const(),
            owner: self.owner
        };
    }
    return std::reflect::Value::invalid();
}

bool std::reflect::Value::alloc(std::reflect::Value* self) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Ref) {
        return false;
    }
    return __reflect_ref_alloc(self.type_id, self.ptr);
}

bool std::reflect::Value::opt_is_some(std::reflect::Value* self) {
    if (!self.is_valid() || self.kind() != std::reflect::Kind::Option) {
        return false;
    }
    return __reflect_opt_is_some(self.type_id, self.ptr);
}

bool std::reflect::Value::opt_is_none(std::reflect::Value* self) =>
    !self.opt_is_some();

bool std::reflect::Value::opt_set_some(std::reflect::Value* self, std::reflect::Value val) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Option || !val.is_valid()) {
        return false;
    }
    if (self.rtype().elem().unqual().id != val.rtype().unqual().id) {
        return false;
    }
    return __reflect_opt_set_some(self.type_id, self.ptr, val.ptr);
}

bool std::reflect::Value::opt_set_some_zero(std::reflect::Value* self) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Option) {
        return false;
    }
    auto zeroVal = std::reflect::zero_of(self.rtype().elem());
    if (!zeroVal.is_valid()) {
        return false;
    }
    return __reflect_opt_set_some(self.type_id, self.ptr, zeroVal.ptr);
}

bool std::reflect::Value::opt_set_none(std::reflect::Value* self) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Option) {
        return false;
    }
    return __reflect_opt_set_none(self.type_id, self.ptr);
}

long std::reflect::Value::enum_value(std::reflect::Value* self) {
    if (!self.is_valid() || self.kind() != std::reflect::Kind::Enum) {
        return 0 as long;
    }
    return __reflect_enum_get(self.type_id, self.ptr);
}

const char* std::reflect::Value::enum_name(std::reflect::Value* self) {
    if (!self.is_valid() || self.kind() != std::reflect::Kind::Enum) {
        return "";
    }
    return __reflect_get_string(self.type_id, self.ptr);
}

bool std::reflect::Value::set_enum_value(std::reflect::Value* self, long v) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Enum) {
        return false;
    }
    return __reflect_enum_set(self.type_id, self.ptr, v);
}

bool std::reflect::Value::set_enum_name(std::reflect::Value* self, const char* name) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Enum || name == nullptr) {
        return false;
    }
    return __reflect_set_string(self.type_id, self.ptr, name);
}

List<std::reflect::Value> std::reflect::Value::map_keys(std::reflect::Value* self) {
    List<std::reflect::Value> keys = List<std::reflect::Value>::new();
    if (!self.is_valid() || self.kind() != std::reflect::Kind::Map) {
        return keys;
    }
    auto keyT = self.rtype().key();
    if (!keyT.is_valid()) {
        return keys;
    }
    Ref<void> snap = __reflect_map_snapshot(self.type_id, self.ptr);
    int n = __reflect_map_snapshot_len(snap);
    keys.reserve(n);
    for (int i = 0; i < n; i = i + 1) {
        void* kPtr = __reflect_map_snapshot_key(snap, i);
        if (kPtr != nullptr) {
            keys.push(std::reflect::Value{
                type_id: keyT.id,
                ptr: kPtr,
                writable: false,
                owner: snap
            });
        }
    }
    return keys;
}

List<std::reflect::MapEntry> std::reflect::Value::map_entries(std::reflect::Value* self) {
    List<std::reflect::MapEntry> entries = List<std::reflect::MapEntry>::new();
    if (!self.is_valid() || self.kind() != std::reflect::Kind::Map) {
        return entries;
    }
    auto keyT = self.rtype().key();
    auto valT = self.rtype().elem();
    if (!keyT.is_valid() || !valT.is_valid()) {
        return entries;
    }
    Ref<void> snap = __reflect_map_snapshot(self.type_id, self.ptr);
    int n = __reflect_map_snapshot_len(snap);
    entries.reserve(n);
    for (int i = 0; i < n; i = i + 1) {
        void* kPtr = __reflect_map_snapshot_key(snap, i);
        void* vPtr = __reflect_map_snapshot_val(snap, i);
        if (kPtr != nullptr && vPtr != nullptr) {
            entries.push(std::reflect::MapEntry{
                key: std::reflect::Value{
                    type_id: keyT.id,
                    ptr: kPtr,
                    writable: false,
                    owner: snap
                },
                value: std::reflect::Value{
                    type_id: valT.id,
                    ptr: vPtr,
                    writable: self.writable && !valT.is_const(),
                    owner: self.owner
                }
            });
        }
    }
    return entries;
}

std::Option<std::reflect::Value> std::reflect::Value::map_index(
    std::reflect::Value* self, std::reflect::Value key) {
    if (!self.is_valid() || self.kind() != std::reflect::Kind::Map || !key.is_valid()) {
        return std::none();
    }
    if (self.rtype().key().unqual().id != key.rtype().unqual().id) {
        return std::none();
    }
    void* vPtr = __reflect_map_lookup(self.type_id, self.ptr, key.ptr);
    if (vPtr == nullptr) {
        return std::none();
    }
    auto valT = self.rtype().elem();
    return std::some(std::reflect::Value{
        type_id: valT.id,
        ptr: vPtr,
        writable: self.writable && !valT.is_const(),
        owner: self.owner
    });
}

bool std::reflect::Value::map_set(
    std::reflect::Value* self, std::reflect::Value key, std::reflect::Value val) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Map ||
        !key.is_valid() || !val.is_valid()) {
        return false;
    }
    if (self.rtype().key().unqual().id != key.rtype().unqual().id ||
        self.rtype().elem().unqual().id != val.rtype().unqual().id) {
        return false;
    }
    return __reflect_map_set(self.type_id, self.ptr, key.ptr, val.ptr);
}

bool std::reflect::Value::map_delete(
    std::reflect::Value* self, std::reflect::Value key) {
    if (!self.can_set() || self.kind() != std::reflect::Kind::Map || !key.is_valid()) {
        return false;
    }
    if (self.rtype().key().unqual().id != key.rtype().unqual().id) {
        return false;
    }
    return __reflect_map_delete(self.type_id, self.ptr, key.ptr);
}

/// Extract the underlying typed value, panicking on invalid or mismatched type.
T std::reflect::get_as<T>(std::reflect::Value v) {
    if (!v.is_valid()) {
        std::panic("std::reflect::get_as<T>: invalid Value");
    }
    auto expected = std::reflect::type_of<T>().unqual();
    if (v.rtype().unqual().id != expected.id) {
        std::panic("std::reflect::get_as<T>: runtime type mismatch");
    }
    return __reflect_deref_as<T>(v.ptr);
}

/// Safely extract the underlying typed value if valid and matching `T`.
std::Option<T> std::reflect::try_get<T>(std::reflect::Value v) {
    if (!v.is_valid()) {
        return std::none();
    }
    auto expected = std::reflect::type_of<T>().unqual();
    if (v.rtype().unqual().id != expected.id) {
        return std::none();
    }
    return std::some(__reflect_deref_as<T>(v.ptr));
}
