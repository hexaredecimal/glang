import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.string;
import std.container.list;
import std.container.map;
import std.reflect.types;

/// Runtime handle to a reflected value.
///
/// Wraps an addressable Go `reflect.Value` (when created by `value_of`,
/// `value_from_ptr`, `zero_value`, or member access) so fields, elements,
/// unions, maps, and enums can be inspected and mutated safely.
struct std::reflect::Value {
    std::any handle;
}

/// Key/value entry returned by `map_entries`.
struct std::reflect::MapEntry {
    std::reflect::Value key;
    std::reflect::Value value;
}

struct std::reflect::ValueResult {
    std::reflect::Value value;
    std::string error;
}

struct std::reflect::OptValueResult {
    bool has_value;
    std::reflect::Value value;
    std::string error;
}

struct std::reflect::BoolResult {
    bool value;
    std::string error;
}

struct std::reflect::IntResult {
    long value;
    std::string error;
}

struct std::reflect::UIntResult {
    ulong value;
    std::string error;
}

struct std::reflect::FloatResult {
    double value;
    std::string error;
}

struct std::reflect::StringResult {
    std::string value;
    std::string error;
}

struct std::reflect::EntriesResult {
    std::reflect::MapEntry[] entries;
    std::string error;
}

/// Wrap a copy of `val` into a mutable, addressable runtime `Value`.
std::reflect::Value std::reflect::value_of<T>(T val) {
    T copy = val;
    std::any ptr = &copy;
    return std::low::asm<std::reflect::Value>(
        "func() std__reflect__Value {\n  rv := reflect.ValueOf(ptr).Elem()\n  addr := reflect.New(rv.Type()).Elem()\n  addr.Set(rv)\n  return std__reflect__Value{handle: addr}\n}()"
    );
}

/// Wrap the concrete runtime value stored inside a `std::any` box.
///
/// Returns an invalid `Value` if `v` is `nullptr`/nil.
std::reflect::Value std::reflect::value_of_any(std::any v) =>
    std::low::asm<std::reflect::Value>(
        "func() std__reflect__Value {\n  if v == nil { return std__reflect__Value{} }\n  rv := reflect.ValueOf(v)\n  addr := reflect.New(rv.Type()).Elem()\n  addr.Set(rv)\n  return std__reflect__Value{handle: addr}\n}()"
    );

/// Create a `Value` aliasing `*ptr` in place so mutations update the caller's variable.
std::reflect::Value std::reflect::value_from_ptr<T>(T* ptr) {
    std::any raw_ptr = ptr;
    return std::low::asm<std::reflect::Value>(
        "func() std__reflect__Value {\n  if raw_ptr == nil { return std__reflect__Value{} }\n  rv := reflect.ValueOf(raw_ptr)\n  if rv.Kind() != reflect.Ptr || rv.IsNil() { return std__reflect__Value{} }\n  return std__reflect__Value{handle: rv.Elem()}\n}()"
    );
}

/// Allocate a zero-initialized, mutable `Value` of runtime type `t`.
std::Result<std::reflect::Value> std::reflect::zero_value(std::reflect::Type t) {
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rt, ok := t.raw.(reflect.Type)\n  if !ok || rt == nil { return std__reflect__ValueResult{error: \"reflect: invalid type\"} }\n  addr := reflect.New(rt).Elem()\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Allocate a new pointer `Value` of type `t*` pointing to a zero-initialized `t`.
std::Result<std::reflect::Value> std::reflect::new_ptr(std::reflect::Type t) {
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rt, ok := t.raw.(reflect.Type)\n  if !ok || rt == nil { return std__reflect__ValueResult{error: \"reflect: invalid type\"} }\n  ptrVal := reflect.New(rt)\n  addr := reflect.New(ptrVal.Type()).Elem()\n  addr.Set(ptrVal)\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Report whether `self` holds a valid runtime value.
bool std::reflect::Value::is_valid(std::reflect::Value self) =>
    std::low::asm<bool>(
        "func() bool { rv, ok := self.handle.(reflect.Value); return ok && rv.IsValid() }()"
    );

/// Report whether `self` can be mutated in place.
bool std::reflect::Value::can_set(std::reflect::Value self) =>
    std::low::asm<bool>(
        "func() bool { rv, ok := self.handle.(reflect.Value); return ok && rv.IsValid() && rv.CanSet() }()"
    );

/// Return the runtime `Type` of `self`.
std::reflect::Type std::reflect::Value::get_type(std::reflect::Value self) =>
    std::low::asm<std::reflect::Type>(
        "func() std__reflect__Type {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__Type{} }\n  return std__reflect__Type{raw: rv.Type()}\n}()"
    );

std::reflect::Type std::reflect::value_type(std::reflect::Value v) => v.get_type();

/// Return the `Kind` of `self`.
std::reflect::Kind std::reflect::Value::kind(std::reflect::Value self) =>
    self.get_type().kind();

std::reflect::Kind std::reflect::kind(std::reflect::Value v) => v.kind();

/// Report whether `self` is a nil pointer, slice, map, func, or `std::any`.
bool std::reflect::Value::is_nil(std::reflect::Value self) =>
    std::low::asm<bool>(
        "func() bool {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return true }\n  switch rv.Kind() {\n  case reflect.Ptr, reflect.Slice, reflect.Interface, reflect.Func:\n    return rv.IsNil()\n  case reflect.Struct:\n    if strings.HasPrefix(rv.Type().Name(), \"__GlangMap[\") {\n      if ef, ok := rv.Type().FieldByName(\"entries\"); ok {\n        if !rv.CanAddr() { tmp := reflect.New(rv.Type()).Elem(); tmp.Set(rv); rv = tmp }\n        ev := reflect.NewAt(ef.Type, unsafe.Add(rv.Addr().UnsafePointer(), ef.Offset)).Elem()\n        return ev.Len() == 0\n      }\n    }\n  }\n  return false\n}()"
    );

/// Unwrap the concrete value stored inside a `std::any` `Value`, or `None` if nil or not `std::any`.
std::Option<std::reflect::Value> std::reflect::Value::unwrap_any(std::reflect::Value self) {
    if (self.kind() != std::reflect::Kind::AnyKind) {
        return none<std::reflect::Value>();
    }
    std::reflect::Value out = std::low::asm<std::reflect::Value>(
        "func() std__reflect__Value {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() || rv.Kind() != reflect.Interface || rv.IsNil() { return std__reflect__Value{} }\n  elem := rv.Elem()\n  addr := reflect.New(elem.Type()).Elem()\n  addr.Set(elem)\n  return std__reflect__Value{handle: addr}\n}()"
    );
    if (!out.is_valid()) {
        return none<std::reflect::Value>();
    }
    return some(out);
}

/// Return the value boxed as `std::any` (returns `nullptr` if invalid).
std::any std::reflect::Value::to_any(std::reflect::Value self) =>
    std::low::asm<std::any>(
        "func() any {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return nil }\n  if !rv.CanInterface() {\n    tmp := reflect.New(rv.Type()).Elem()\n    if !rv.CanAddr() { return nil }\n    tmp = reflect.NewAt(rv.Type(), rv.Addr().UnsafePointer()).Elem()\n    return tmp.Interface()\n  }\n  return rv.Interface()\n}()"
    );

/// Format `self` as a human-readable string for debugging/inspection.
std::string std::reflect::Value::display(std::reflect::Value self) =>
    std::low::asm<std::string>(
        "func() string {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return \"<invalid>\" }\n  if !rv.CanInterface() && rv.CanAddr() {\n    rv = reflect.NewAt(rv.Type(), rv.Addr().UnsafePointer()).Elem()\n  }\n  return fmt.Sprint(rv.Interface())\n}()"
    );

/// Extract a `bool` from `self`, or `Err` if not a boolean.
std::Result<bool> std::reflect::Value::as_bool(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::BoolResult>(
        "func() std__reflect__BoolResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__BoolResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Interface && !rv.IsNil() { rv = rv.Elem() }\n  if rv.Kind() != reflect.Bool {\n    return std__reflect__BoolResult{error: \"reflect: expected bool, got \" + __glang_rt_type_name(rv.Type())}\n  }\n  return std__reflect__BoolResult{value: rv.Bool()}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<bool>(res.error);
    }
    return ok(res.value);
}

/// Extract a signed integer (`long`) from `self`, or `Err`.
std::Result<long> std::reflect::Value::as_int(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::IntResult>(
        "func() std__reflect__IntResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__IntResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Interface && !rv.IsNil() { rv = rv.Elem() }\n  switch rv.Kind() {\n  case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:\n    return std__reflect__IntResult{value: rv.Int()}\n  case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64:\n    u := rv.Uint()\n    if u > 9223372036854775807 { return std__reflect__IntResult{error: \"reflect: unsigned integer overflows long\"} }\n    return std__reflect__IntResult{value: int64(u)}\n  }\n  return std__reflect__IntResult{error: \"reflect: expected integer, got \" + __glang_rt_type_name(rv.Type())}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<long>(res.error);
    }
    return ok(res.value);
}

/// Extract a `char` from `self`, or `Err`.
std::Result<char> std::reflect::Value::as_char(std::reflect::Value self) {
    std::Result<long> r = self.as_int();
    if (is_error(r)) {
        return err<char>(unwrap_error(r));
    }
    return ok(unwrap(r) as char);
}

/// Extract an unsigned integer (`ulong`) from `self`, or `Err`.
std::Result<ulong> std::reflect::Value::as_uint(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::UIntResult>(
        "func() std__reflect__UIntResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__UIntResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Interface && !rv.IsNil() { rv = rv.Elem() }\n  switch rv.Kind() {\n  case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64:\n    return std__reflect__UIntResult{value: rv.Uint()}\n  case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:\n    v := rv.Int()\n    if v < 0 { return std__reflect__UIntResult{error: \"reflect: negative value cannot convert to ulong\"} }\n    return std__reflect__UIntResult{value: uint64(v)}\n  }\n  return std__reflect__UIntResult{error: \"reflect: expected unsigned integer, got \" + __glang_rt_type_name(rv.Type())}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<ulong>(res.error);
    }
    return ok(res.value);
}

/// Extract a floating-point number (`double`) from `self` (`float` or `double`), or `Err`.
std::Result<double> std::reflect::Value::as_float(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::FloatResult>(
        "func() std__reflect__FloatResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__FloatResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Interface && !rv.IsNil() { rv = rv.Elem() }\n  if rv.Kind() != reflect.Float32 && rv.Kind() != reflect.Float64 {\n    return std__reflect__FloatResult{error: \"reflect: expected float/double, got \" + __glang_rt_type_name(rv.Type())}\n  }\n  return std__reflect__FloatResult{value: rv.Float()}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<double>(res.error);
    }
    return ok(res.value);
}

/// Extract any numeric `Value` (signed/unsigned integer or float/double) as `double`.
std::Result<double> std::reflect::Value::as_number(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::FloatResult>(
        "func() std__reflect__FloatResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__FloatResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Interface && !rv.IsNil() { rv = rv.Elem() }\n  switch rv.Kind() {\n  case reflect.Float32, reflect.Float64: return std__reflect__FloatResult{value: rv.Float()}\n  case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64: return std__reflect__FloatResult{value: float64(rv.Int())}\n  case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64: return std__reflect__FloatResult{value: float64(rv.Uint())}\n  }\n  return std__reflect__FloatResult{error: \"reflect: expected numeric value, got \" + __glang_rt_type_name(rv.Type())}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<double>(res.error);
    }
    return ok(res.value);
}

/// Extract a `std::string` from `self`, or `Err`.
std::Result<std::string> std::reflect::Value::as_string(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::StringResult>(
        "func() std__reflect__StringResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__StringResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Interface && !rv.IsNil() { rv = rv.Elem() }\n  if rv.Kind() != reflect.String {\n    return std__reflect__StringResult{error: \"reflect: expected std::string, got \" + __glang_rt_type_name(rv.Type())}\n  }\n  return std__reflect__StringResult{value: rv.String()}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Copy or convert `src` into destination `dst`.
std::Result<bool> std::reflect::set_value(std::reflect::Value dst, std::reflect::Value src) {
    std::string err_msg = std::low::asm<std::string>(
        "func() string {\n  dstRv, okD := dst.handle.(reflect.Value)\n  srcRv, okS := src.handle.(reflect.Value)\n  if !okD || !dstRv.IsValid() { return \"reflect: invalid destination value\" }\n  if !okS || !srcRv.IsValid() { return \"reflect: invalid source value\" }\n  if !dstRv.CanSet() { return \"reflect: destination value is not settable\" }\n  dstT := dstRv.Type()\n  if dstT.Kind() == reflect.Interface && dstT.NumMethod() == 0 {\n    if !srcRv.CanInterface() && srcRv.CanAddr() {\n      srcRv = reflect.NewAt(srcRv.Type(), srcRv.Addr().UnsafePointer()).Elem()\n    }\n    if srcRv.Kind() == reflect.Interface && srcRv.IsNil() {\n      dstRv.Set(reflect.Zero(dstT))\n      return \"\"\n    }\n    dstRv.Set(srcRv)\n    return \"\"\n  }\n  if srcRv.Kind() == reflect.Interface {\n    if srcRv.IsNil() {\n      if dstT.Kind() == reflect.Ptr || dstT.Kind() == reflect.Slice || dstT.Kind() == reflect.Func {\n        dstRv.Set(reflect.Zero(dstT))\n        return \"\"\n      }\n      return \"reflect: cannot assign nil std::any to \" + __glang_rt_type_name(dstT)\n    }\n    srcRv = srcRv.Elem()\n  }\n  if !srcRv.CanInterface() && srcRv.CanAddr() {\n    srcRv = reflect.NewAt(srcRv.Type(), srcRv.Addr().UnsafePointer()).Elem()\n  }\n  srcT := srcRv.Type()\n  if srcT.AssignableTo(dstT) {\n    dstRv.Set(srcRv)\n    return \"\"\n  }\n  isNum := func(k reflect.Kind) bool {\n    switch k {\n    case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64,\n         reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64,\n         reflect.Float32, reflect.Float64:\n      return true\n    }\n    return false\n  }\n  if isNum(dstT.Kind()) && isNum(srcT.Kind()) && __glang_rt_enum_meta(dstT) == nil && __glang_rt_enum_meta(srcT) == nil {\n    dstRv.Set(srcRv.Convert(dstT))\n    return \"\"\n  }\n  return \"reflect: cannot assign \" + __glang_rt_type_name(srcT) + \" to \" + __glang_rt_type_name(dstT)\n}()"
    );
    if (!is_empty(err_msg)) {
        return err<bool>(err_msg);
    }
    return ok(true);
}

std::Result<bool> std::reflect::Value::set_bool(std::reflect::Value self, bool v) =>
    std::reflect::set_value(self, std::reflect::value_of(v));

std::Result<bool> std::reflect::Value::set_int(std::reflect::Value self, long v) =>
    std::reflect::set_value(self, std::reflect::value_of(v));

std::Result<bool> std::reflect::Value::set_uint(std::reflect::Value self, ulong v) =>
    std::reflect::set_value(self, std::reflect::value_of(v));

std::Result<bool> std::reflect::Value::set_float(std::reflect::Value self, double v) =>
    std::reflect::set_value(self, std::reflect::value_of(v));

std::Result<bool> std::reflect::Value::set_string(std::reflect::Value self, std::string v) =>
    std::reflect::set_value(self, std::reflect::value_of(v));

/// Reconstruct a statically-typed Glang value `T` from a runtime `Value`.
std::Result<T> std::reflect::reconstruct<T>(std::reflect::Value val) {
    T zero;
    std::any target_ptr = &zero;
    std::reflect::Value dst = std::low::asm<std::reflect::Value>(
        "std__reflect__Value{handle: reflect.ValueOf(target_ptr).Elem()}"
    );
    std::Result<bool> r = std::reflect::set_value(dst, val);
    if (is_error(r)) {
        return err<T>(unwrap_error(r));
    }
    return ok(zero);
}

/// Alias for `reconstruct<T>(val)`.
std::Result<T> std::reflect::to<T>(std::reflect::Value val) =>
    std::reflect::reconstruct<T>(val);

/// Dereference a pointer `Value`, returning an error if not a pointer or if nil.
std::Result<std::reflect::Value> std::reflect::Value::deref(std::reflect::Value self) {
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() != reflect.Ptr { return std__reflect__ValueResult{error: \"reflect: deref requires pointer, got \" + __glang_rt_type_name(rv.Type())} }\n  if rv.IsNil() { return std__reflect__ValueResult{error: \"reflect: cannot dereference nil pointer\"} }\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: rv.Elem()}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Create a pointer `Value` (`T*`) pointing to a copy of `target`.
std::Result<std::reflect::Value> std::reflect::make_ptr(std::reflect::Value target) {
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := target.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid value\"} }\n  ptrVal := reflect.New(rv.Type())\n  if !rv.CanInterface() && rv.CanAddr() {\n    rv = reflect.NewAt(rv.Type(), rv.Addr().UnsafePointer()).Elem()\n  }\n  ptrVal.Elem().Set(rv)\n  addr := reflect.New(ptrVal.Type()).Elem()\n  addr.Set(ptrVal)\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Read a struct field by Glang or Go field name (auto-dereferences non-nil struct pointers).
std::Result<std::reflect::Value> std::reflect::Value::get_field(std::reflect::Value self, std::string field_name) {
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Ptr {\n    if rv.IsNil() { return std__reflect__ValueResult{error: \"reflect: cannot access field on nil pointer\"} }\n    rv = rv.Elem()\n  }\n  if rv.Kind() != reflect.Struct || __glang_rt_union_meta(rv.Type()) != nil || strings.HasPrefix(rv.Type().Name(), \"__GlangMap[\") {\n    return std__reflect__ValueResult{error: \"reflect: get_field requires struct, got \" + __glang_rt_type_name(rv.Type())}\n  }\n  if !rv.CanAddr() {\n    tmp := reflect.New(rv.Type()).Elem()\n    tmp.Set(rv)\n    rv = tmp\n  }\n  t := rv.Type()\n  idx := -1\n  if meta := __glang_rt_struct_meta(t); meta != nil {\n    for i, mf := range meta.Fields {\n      if mf.Name == field_name || mf.GoName == field_name { idx = i; break }\n    }\n  } else {\n    for i := 0; i < t.NumField(); i++ {\n      if t.Field(i).Name == field_name { idx = i; break }\n    }\n  }\n  if idx < 0 || idx >= t.NumField() {\n    return std__reflect__ValueResult{error: \"reflect: struct \" + __glang_rt_type_name(t) + \" has no field '\" + field_name + \"'\"}\n  }\n  sf := t.Field(idx)\n  fv := reflect.NewAt(sf.Type, unsafe.Add(rv.Addr().UnsafePointer(), sf.Offset)).Elem()\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: fv}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Read a struct field by 0-based index.
std::Result<std::reflect::Value> std::reflect::Value::get_field_at(std::reflect::Value self, int index) {
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() == reflect.Ptr {\n    if rv.IsNil() { return std__reflect__ValueResult{error: \"reflect: cannot access field on nil pointer\"} }\n    rv = rv.Elem()\n  }\n  if rv.Kind() != reflect.Struct || __glang_rt_union_meta(rv.Type()) != nil || strings.HasPrefix(rv.Type().Name(), \"__GlangMap[\") {\n    return std__reflect__ValueResult{error: \"reflect: get_field_at requires struct, got \" + __glang_rt_type_name(rv.Type())}\n  }\n  if !rv.CanAddr() {\n    tmp := reflect.New(rv.Type()).Elem()\n    tmp.Set(rv)\n    rv = tmp\n  }\n  t := rv.Type()\n  if index < 0 || int(index) >= t.NumField() {\n    return std__reflect__ValueResult{error: \"reflect: field index out of bounds\"}\n  }\n  sf := t.Field(int(index))\n  fv := reflect.NewAt(sf.Type, unsafe.Add(rv.Addr().UnsafePointer(), sf.Offset)).Elem()\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: fv}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Set a struct field by Glang or Go name to `val`.
std::Result<bool> std::reflect::Value::set_field(std::reflect::Value self, std::string field_name, std::reflect::Value val) {
    std::Result<std::reflect::Value> f_res = self.get_field(field_name);
    if (is_error(f_res)) {
        return err<bool>(unwrap_error(f_res));
    }
    return std::reflect::set_value(unwrap(f_res), val);
}

/// Set a struct field by 0-based index to `val`.
std::Result<bool> std::reflect::Value::set_field_at(std::reflect::Value self, int index, std::reflect::Value val) {
    std::Result<std::reflect::Value> f_res = self.get_field_at(index);
    if (is_error(f_res)) {
        return err<bool>(unwrap_error(f_res));
    }
    return std::reflect::set_value(unwrap(f_res), val);
}

/// Construct a new struct `Value` of type `t` and populate any fields present in `field_values`.
std::Result<std::reflect::Value> std::reflect::construct_struct(
    std::reflect::Type t,
    std::reflect::Value[std::string] field_values
) {
    if (!t.is_struct()) {
        return err<std::reflect::Value>("reflect: construct_struct requires struct type, got " + t.name());
    }
    std::Result<std::reflect::Value> inst_res = std::reflect::zero_value(t);
    if (is_error(inst_res)) {
        return inst_res;
    }
    std::reflect::Value inst = unwrap(inst_res);
    std::string[] ks = keys(field_values);
    for (int i = 0; i < ks.length; i += 1) {
        std::string k = ks[i];
        std::reflect::Value fv = get(field_values, k);
        std::Result<bool> sr = inst.set_field(k, fv);
        if (is_error(sr)) {
            return err<std::reflect::Value>(unwrap_error(sr));
        }
    }
    return ok(inst);
}

/// Return the length of a Slice, Array, String, Map, or `std::List<T>` (`-1` if unsupported).
int std::reflect::Value::len(std::reflect::Value self) {
    if (self.get_type().is_list()) {
        std::Result<std::reflect::Value> items_res = self.get_field("items");
        if (is_ok(items_res)) {
            return unwrap(items_res).len();
        }
        return -1;
    }
    return std::low::asm<int>(
        "func() int32 {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return -1 }\n  switch rv.Kind() {\n  case reflect.Slice, reflect.Array, reflect.String:\n    return int32(rv.Len())\n  case reflect.Struct:\n    if strings.HasPrefix(rv.Type().Name(), \"__GlangMap[\") {\n      if ef, ok := rv.Type().FieldByName(\"entries\"); ok {\n        if !rv.CanAddr() { tmp := reflect.New(rv.Type()).Elem(); tmp.Set(rv); rv = tmp }\n        ev := reflect.NewAt(ef.Type, unsafe.Add(rv.Addr().UnsafePointer(), ef.Offset)).Elem()\n        return int32(ev.Len())\n      }\n    }\n  }\n  return -1\n}()"
    );
}

/// Read element at `index` from a Slice, Array, or `std::List<T>`.
std::Result<std::reflect::Value> std::reflect::Value::get_index(std::reflect::Value self, int index) {
    if (self.get_type().is_list()) {
        std::Result<std::reflect::Value> items_res = self.get_field("items");
        if (is_error(items_res)) {
            return items_res;
        }
        return unwrap(items_res).get_index(index);
    }
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid value\"} }\n  if rv.Kind() != reflect.Slice && rv.Kind() != reflect.Array {\n    return std__reflect__ValueResult{error: \"reflect: get_index requires slice, array, or List, got \" + __glang_rt_type_name(rv.Type())}\n  }\n  if rv.Kind() == reflect.Array && !rv.CanAddr() {\n    tmp := reflect.New(rv.Type()).Elem()\n    tmp.Set(rv)\n    rv = tmp\n  }\n  if index < 0 || int(index) >= rv.Len() {\n    return std__reflect__ValueResult{error: \"reflect: index out of bounds\"}\n  }\n  elem := rv.Index(int(index))\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: elem}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Set element at `index` on a Slice, Array, or `std::List<T>`.
std::Result<bool> std::reflect::Value::set_index(std::reflect::Value self, int index, std::reflect::Value elem) {
    std::Result<std::reflect::Value> elem_res = self.get_index(index);
    if (is_error(elem_res)) {
        return err<bool>(unwrap_error(elem_res));
    }
    return std::reflect::set_value(unwrap(elem_res), elem);
}

/// Create a slice `Value` of `slice_type` (`T[]`) with length `length`.
std::Result<std::reflect::Value> std::reflect::make_slice(std::reflect::Type slice_type, int length) {
    if (!slice_type.is_slice()) {
        return err<std::reflect::Value>("reflect: make_slice requires slice type, got " + slice_type.name());
    }
    if (length < 0) {
        return err<std::reflect::Value>("reflect: negative slice length");
    }
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rt, ok := slice_type.raw.(reflect.Type)\n  if !ok || rt == nil || rt.Kind() != reflect.Slice {\n    return std__reflect__ValueResult{error: \"reflect: invalid slice type\"}\n  }\n  sl := reflect.MakeSlice(rt, int(length), int(length))\n  addr := reflect.New(rt).Elem()\n  addr.Set(sl)\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Create a slice `Value` of `slice_type` (`T[]`) populated from `elems`.
std::Result<std::reflect::Value> std::reflect::make_slice_from(std::reflect::Type slice_type, std::reflect::Value[] elems) {
    std::Result<std::reflect::Value> sl_res = std::reflect::make_slice(slice_type, elems.length);
    if (is_error(sl_res)) {
        return sl_res;
    }
    std::reflect::Value sl = unwrap(sl_res);
    for (int i = 0; i < elems.length; i += 1) {
        std::Result<bool> sr = sl.set_index(i, elems[i]);
        if (is_error(sr)) {
            return err<std::reflect::Value>(unwrap_error(sr));
        }
    }
    return ok(sl);
}

/// Create an Array `Value` of fixed-size `array_type` (`T[N]`) populated from `elems`.
std::Result<std::reflect::Value> std::reflect::make_array(std::reflect::Type array_type, std::reflect::Value[] elems) {
    if (!array_type.is_array()) {
        return err<std::reflect::Value>("reflect: make_array requires array type, got " + array_type.name());
    }
    int expected_len = unwrap_option(array_type.array_len());
    if (elems.length != expected_len) {
        std::string tname = array_type.name();
        return err<std::reflect::Value>(
            std::format("reflect: array {} expects {} elements, got {}", tname, expected_len, elems.length)
        );
    }
    std::Result<std::reflect::Value> arr_res = std::reflect::zero_value(array_type);
    if (is_error(arr_res)) {
        return arr_res;
    }
    std::reflect::Value arr = unwrap(arr_res);
    for (int i = 0; i < elems.length; i += 1) {
        std::Result<bool> sr = arr.set_index(i, elems[i]);
        if (is_error(sr)) {
            return err<std::reflect::Value>(unwrap_error(sr));
        }
    }
    return ok(arr);
}

/// Create a `std::List<T>` `Value` populated from `elems`.
std::Result<std::reflect::Value> std::reflect::make_list(std::reflect::Type list_type, std::reflect::Value[] elems) {
    if (!list_type.is_list()) {
        return err<std::reflect::Value>("reflect: make_list requires std::List<T> type, got " + list_type.name());
    }
    std::Option<std::reflect::FieldInfo> items_f = list_type.field_by_name("items");
    if (is_none(items_f)) {
        return err<std::reflect::Value>("reflect: std::List missing items field");
    }
    std::reflect::Type slice_t = unwrap_option(items_f).field_type;
    std::Result<std::reflect::Value> sl_res = std::reflect::make_slice_from(slice_t, elems);
    if (is_error(sl_res)) {
        return sl_res;
    }
    std::Result<std::reflect::Value> list_res = std::reflect::zero_value(list_type);
    if (is_error(list_res)) {
        return list_res;
    }
    std::reflect::Value list_val = unwrap(list_res);
    std::Result<bool> sr = list_val.set_field("items", unwrap(sl_res));
    if (is_error(sr)) {
        return err<std::reflect::Value>(unwrap_error(sr));
    }
    return ok(list_val);
}

/// Append `elem` to a Slice or `std::List<T>`, updating `self` if settable and returning the updated `Value`.
std::Result<std::reflect::Value> std::reflect::Value::append_elem(std::reflect::Value self, std::reflect::Value elem) {
    if (self.get_type().is_list()) {
        std::Result<std::reflect::Value> items_res = self.get_field("items");
        if (is_error(items_res)) {
            return items_res;
        }
        std::Result<std::reflect::Value> app_res = unwrap(items_res).append_elem(elem);
        if (is_error(app_res)) {
            return app_res;
        }
        return ok(self);
    }
    if (!self.get_type().is_slice()) {
        return err<std::reflect::Value>("reflect: append_elem requires slice or List, got " + self.get_type().name());
    }
    std::Option<std::reflect::Type> elem_t_opt = self.get_type().elem();
    if (is_none(elem_t_opt)) {
        return err<std::reflect::Value>("reflect: slice has no element type");
    }
    std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(unwrap_option(elem_t_opt));
    if (is_error(slot_res)) {
        return slot_res;
    }
    std::reflect::Value slot = unwrap(slot_res);
    std::Result<bool> set_r = std::reflect::set_value(slot, elem);
    if (is_error(set_r)) {
        return err<std::reflect::Value>(unwrap_error(set_r));
    }
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, okS := self.handle.(reflect.Value)\n  ev, okE := slot.handle.(reflect.Value)\n  if !okS || !rv.IsValid() || rv.Kind() != reflect.Slice { return std__reflect__ValueResult{error: \"reflect: invalid slice\"} }\n  if !okE || !ev.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid element\"} }\n  updated := reflect.Append(rv, ev)\n  if rv.CanSet() {\n    rv.Set(updated)\n    return std__reflect__ValueResult{value: std__reflect__Value{handle: rv}}\n  }\n  addr := reflect.New(rv.Type()).Elem()\n  addr.Set(updated)\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Create a zero-initialized empty Map `Value` of `map_type` (`V[K]`).
std::Result<std::reflect::Value> std::reflect::make_map(std::reflect::Type map_type) {
    if (!map_type.is_map()) {
        return err<std::reflect::Value>("reflect: make_map requires map type, got " + map_type.name());
    }
    return std::reflect::zero_value(map_type);
}

/// Return all `(key, value)` entries stored in a Map `Value`.
std::Result<std::reflect::MapEntry[]> std::reflect::Value::map_entries(std::reflect::Value self) {
    if (!self.get_type().is_map()) {
        return err<std::reflect::MapEntry[]>("reflect: map_entries requires map, got " + self.get_type().name());
    }
    auto res = std::low::asm<std::reflect::EntriesResult>(
        "func() std__reflect__EntriesResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__EntriesResult{error: \"reflect: invalid map\"} }\n  if !rv.CanAddr() { tmp := reflect.New(rv.Type()).Elem(); tmp.Set(rv); rv = tmp }\n  ef, okE := rv.Type().FieldByName(\"entries\")\n  if !okE { return std__reflect__EntriesResult{error: \"reflect: missing map entries field\"} }\n  entriesVal := reflect.NewAt(ef.Type, unsafe.Add(rv.Addr().UnsafePointer(), ef.Offset)).Elem()\n  n := entriesVal.Len()\n  out := make([]std__reflect__MapEntry, 0, n)\n  if n == 0 { return std__reflect__EntriesResult{entries: out} }\n  entryT := ef.Type.Elem()\n  kf, okK := entryT.FieldByName(\"key\")\n  vf, okV := entryT.FieldByName(\"value\")\n  if !okK || !okV { return std__reflect__EntriesResult{error: \"reflect: malformed map entry\"} }\n  for i := 0; i < n; i++ {\n    e := entriesVal.Index(i)\n    kVal := reflect.NewAt(kf.Type, unsafe.Add(e.Addr().UnsafePointer(), kf.Offset)).Elem()\n    vVal := reflect.NewAt(vf.Type, unsafe.Add(e.Addr().UnsafePointer(), vf.Offset)).Elem()\n    out = append(out, std__reflect__MapEntry{\n      key: std__reflect__Value{handle: kVal},\n      value: std__reflect__Value{handle: vVal},\n    })\n  }\n  return std__reflect__EntriesResult{entries: out}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::MapEntry[]>(res.error);
    }
    return ok(res.entries);
}

/// Look up `key` in a Map `Value`, returning `None` if absent or invalid.
std::Option<std::reflect::Value> std::reflect::Value::map_get(std::reflect::Value self, std::reflect::Value key) {
    if (!self.get_type().is_map()) {
        return none<std::reflect::Value>();
    }
    std::Option<std::reflect::Type> kt_opt = self.get_type().key_type();
    if (is_none(kt_opt)) {
        return none<std::reflect::Value>();
    }
    std::Result<std::reflect::Value> kslot_res = std::reflect::zero_value(unwrap_option(kt_opt));
    if (is_error(kslot_res)) {
        return none<std::reflect::Value>();
    }
    std::reflect::Value kslot = unwrap(kslot_res);
    if (is_error(std::reflect::set_value(kslot, key))) {
        return none<std::reflect::Value>();
    }
    auto res = std::low::asm<std::reflect::OptValueResult>(
        "func() std__reflect__OptValueResult {\n  rv, okM := self.handle.(reflect.Value)\n  kv, okK := kslot.handle.(reflect.Value)\n  if !okM || !rv.IsValid() || !okK || !kv.IsValid() { return std__reflect__OptValueResult{} }\n  if !rv.CanAddr() { tmp := reflect.New(rv.Type()).Elem(); tmp.Set(rv); rv = tmp }\n  ef, okE := rv.Type().FieldByName(\"entries\")\n  if !okE { return std__reflect__OptValueResult{} }\n  entriesVal := reflect.NewAt(ef.Type, unsafe.Add(rv.Addr().UnsafePointer(), ef.Offset)).Elem()\n  entryT := ef.Type.Elem()\n  kf, _ := entryT.FieldByName(\"key\")\n  vf, _ := entryT.FieldByName(\"value\")\n  targetKey := kv.Interface()\n  for i := 0; i < entriesVal.Len(); i++ {\n    e := entriesVal.Index(i)\n    ek := reflect.NewAt(kf.Type, unsafe.Add(e.Addr().UnsafePointer(), kf.Offset)).Elem()\n    if reflect.DeepEqual(ek.Interface(), targetKey) {\n      ev := reflect.NewAt(vf.Type, unsafe.Add(e.Addr().UnsafePointer(), vf.Offset)).Elem()\n      return std__reflect__OptValueResult{has_value: true, value: std__reflect__Value{handle: ev}}\n    }\n  }\n  return std__reflect__OptValueResult{}\n}()"
    );
    if (!res.has_value) {
        return none<std::reflect::Value>();
    }
    return some(res.value);
}

/// Insert or update `key -> val` in a mutable Map `Value`.
std::Result<bool> std::reflect::Value::map_set(std::reflect::Value self, std::reflect::Value key, std::reflect::Value val) {
    if (!self.get_type().is_map()) {
        return err<bool>("reflect: map_set requires map, got " + self.get_type().name());
    }
    std::Option<std::reflect::Type> kt_opt = self.get_type().key_type();
    std::Option<std::reflect::Type> vt_opt = self.get_type().value_type();
    if (is_none(kt_opt) || is_none(vt_opt)) {
        return err<bool>("reflect: malformed map type");
    }
    std::Result<std::reflect::Value> kslot_res = std::reflect::zero_value(unwrap_option(kt_opt));
    std::Result<std::reflect::Value> vslot_res = std::reflect::zero_value(unwrap_option(vt_opt));
    if (is_error(kslot_res)) { return err<bool>(unwrap_error(kslot_res)); }
    if (is_error(vslot_res)) { return err<bool>(unwrap_error(vslot_res)); }
    std::reflect::Value kslot = unwrap(kslot_res);
    std::reflect::Value vslot = unwrap(vslot_res);
    std::Result<bool> kr = std::reflect::set_value(kslot, key);
    if (is_error(kr)) { return kr; }
    std::Result<bool> vr = std::reflect::set_value(vslot, val);
    if (is_error(vr)) { return vr; }

    std::string err_msg = std::low::asm<std::string>(
        "func() string {\n  rv, okM := self.handle.(reflect.Value)\n  kv, okK := kslot.handle.(reflect.Value)\n  vv, okV := vslot.handle.(reflect.Value)\n  if !okM || !rv.IsValid() || !rv.CanAddr() { return \"reflect: map value is not addressable\" }\n  if !okK || !okV { return \"reflect: invalid key or value\" }\n  ef, okE := rv.Type().FieldByName(\"entries\")\n  if !okE { return \"reflect: missing map entries field\" }\n  entriesVal := reflect.NewAt(ef.Type, unsafe.Add(rv.Addr().UnsafePointer(), ef.Offset)).Elem()\n  entryT := ef.Type.Elem()\n  kf, _ := entryT.FieldByName(\"key\")\n  vf, _ := entryT.FieldByName(\"value\")\n  targetKey := kv.Interface()\n  for i := 0; i < entriesVal.Len(); i++ {\n    e := entriesVal.Index(i)\n    ek := reflect.NewAt(kf.Type, unsafe.Add(e.Addr().UnsafePointer(), kf.Offset)).Elem()\n    if reflect.DeepEqual(ek.Interface(), targetKey) {\n      ev := reflect.NewAt(vf.Type, unsafe.Add(e.Addr().UnsafePointer(), vf.Offset)).Elem()\n      ev.Set(vv)\n      return \"\"\n    }\n  }\n  newEntry := reflect.New(entryT).Elem()\n  reflect.NewAt(kf.Type, unsafe.Add(newEntry.Addr().UnsafePointer(), kf.Offset)).Elem().Set(kv)\n  reflect.NewAt(vf.Type, unsafe.Add(newEntry.Addr().UnsafePointer(), vf.Offset)).Elem().Set(vv)\n  entriesVal.Set(reflect.Append(entriesVal, newEntry))\n  return \"\"\n}()"
    );
    if (!is_empty(err_msg)) {
        return err<bool>(err_msg);
    }
    return ok(true);
}

/// Remove `key` from a mutable Map `Value` (`true` if removed).
std::Result<bool> std::reflect::Value::map_delete(std::reflect::Value self, std::reflect::Value key) {
    if (!self.get_type().is_map()) {
        return err<bool>("reflect: map_delete requires map, got " + self.get_type().name());
    }
    std::Option<std::reflect::Type> kt_opt = self.get_type().key_type();
    if (is_none(kt_opt)) {
        return err<bool>("reflect: malformed map type");
    }
    std::Result<std::reflect::Value> kslot_res = std::reflect::zero_value(unwrap_option(kt_opt));
    if (is_error(kslot_res)) { return err<bool>(unwrap_error(kslot_res)); }
    std::reflect::Value kslot = unwrap(kslot_res);
    std::Result<bool> kr = std::reflect::set_value(kslot, key);
    if (is_error(kr)) { return kr; }

    auto res = std::low::asm<std::reflect::BoolResult>(
        "func() std__reflect__BoolResult {\n  rv, okM := self.handle.(reflect.Value)\n  kv, okK := kslot.handle.(reflect.Value)\n  if !okM || !rv.IsValid() || !rv.CanAddr() { return std__reflect__BoolResult{error: \"reflect: map is not addressable\"} }\n  if !okK { return std__reflect__BoolResult{error: \"reflect: invalid key\"} }\n  ef, okE := rv.Type().FieldByName(\"entries\")\n  if !okE { return std__reflect__BoolResult{error: \"reflect: missing entries field\"} }\n  entriesVal := reflect.NewAt(ef.Type, unsafe.Add(rv.Addr().UnsafePointer(), ef.Offset)).Elem()\n  entryT := ef.Type.Elem()\n  kf, _ := entryT.FieldByName(\"key\")\n  targetKey := kv.Interface()\n  n := entriesVal.Len()\n  for i := 0; i < n; i++ {\n    e := entriesVal.Index(i)\n    ek := reflect.NewAt(kf.Type, unsafe.Add(e.Addr().UnsafePointer(), kf.Offset)).Elem()\n    if reflect.DeepEqual(ek.Interface(), targetKey) {\n      next := reflect.MakeSlice(ef.Type, 0, n-1)\n      for j := 0; j < n; j++ {\n        if j != i { next = reflect.Append(next, entriesVal.Index(j)) }\n      }\n      entriesVal.Set(next)\n      return std__reflect__BoolResult{value: true}\n    }\n  }\n  return std__reflect__BoolResult{value: false}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<bool>(res.error);
    }
    return ok(res.value);
}

/// Return the number of elements in a Tuple `Value` (`-1` if not a tuple).
int std::reflect::Value::tuple_len(std::reflect::Value self) {
    if (!self.get_type().is_tuple()) {
        return -1;
    }
    return self.get_type().tuple_elements().length;
}

/// Read the `index`-th element of a Tuple `Value`.
std::Result<std::reflect::Value> std::reflect::Value::tuple_get(std::reflect::Value self, int index) {
    if (!self.get_type().is_tuple()) {
        return err<std::reflect::Value>("reflect: tuple_get requires tuple, got " + self.get_type().name());
    }
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid value\"} }\n  if !rv.CanAddr() {\n    tmp := reflect.New(rv.Type()).Elem()\n    tmp.Set(rv)\n    rv = tmp\n  }\n  if index < 0 || int(index) >= rv.NumField() { return std__reflect__ValueResult{error: \"reflect: tuple index out of bounds\"} }\n  sf := rv.Type().Field(int(index))\n  fv := reflect.NewAt(sf.Type, unsafe.Add(rv.Addr().UnsafePointer(), sf.Offset)).Elem()\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: fv}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Set the `index`-th element of a Tuple `Value`.
std::Result<bool> std::reflect::Value::tuple_set(std::reflect::Value self, int index, std::reflect::Value elem) {
    std::Result<std::reflect::Value> f_res = self.tuple_get(index);
    if (is_error(f_res)) {
        return err<bool>(unwrap_error(f_res));
    }
    return std::reflect::set_value(unwrap(f_res), elem);
}

/// Construct a Tuple `Value` of `tuple_type` from `elems`.
std::Result<std::reflect::Value> std::reflect::make_tuple(std::reflect::Type tuple_type, std::reflect::Value[] elems) {
    if (!tuple_type.is_tuple()) {
        return err<std::reflect::Value>("reflect: make_tuple requires tuple type, got " + tuple_type.name());
    }
    std::reflect::Type[] expected = tuple_type.tuple_elements();
    if (elems.length != expected.length) {
        std::string tname = tuple_type.name();
        return err<std::reflect::Value>(
            std::format("reflect: tuple {} expects {} elements, got {}", tname, expected.length, elems.length)
        );
    }
    std::Result<std::reflect::Value> tup_res = std::reflect::zero_value(tuple_type);
    if (is_error(tup_res)) {
        return tup_res;
    }
    std::reflect::Value tup = unwrap(tup_res);
    for (int i = 0; i < elems.length; i += 1) {
        std::Result<bool> sr = tup.tuple_set(i, elems[i]);
        if (is_error(sr)) {
            return err<std::reflect::Value>(unwrap_error(sr));
        }
    }
    return ok(tup);
}

/// Return the active variant tag index of a tagged Union `Value`.
std::Result<int> std::reflect::Value::union_tag(std::reflect::Value self) {
    if (!self.get_type().is_union()) {
        return err<int>("reflect: union_tag requires union, got " + self.get_type().name());
    }
    auto res = std::low::asm<std::reflect::IntResult>(
        "func() std__reflect__IntResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__IntResult{error: \"reflect: invalid union value\"} }\n  if !rv.CanAddr() { tmp := reflect.New(rv.Type()).Elem(); tmp.Set(rv); rv = tmp }\n  tf, okT := rv.Type().FieldByName(\"tag\")\n  if !okT { return std__reflect__IntResult{error: \"reflect: missing tag field\"} }\n  tv := reflect.NewAt(tf.Type, unsafe.Add(rv.Addr().UnsafePointer(), tf.Offset)).Elem()\n  return std__reflect__IntResult{value: tv.Int()}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<int>(res.error);
    }
    return ok(res.value as int);
}

/// Return the active variant Glang type name of a tagged Union `Value`.
std::Result<std::string> std::reflect::Value::union_variant_name(std::reflect::Value self) {
    std::Result<int> tag_res = self.union_tag();
    if (is_error(tag_res)) {
        return err<std::string>(unwrap_error(tag_res));
    }
    int tag = unwrap(tag_res);
    std::reflect::UnionVariantInfo[] vars = self.get_type().union_variants();
    for (int i = 0; i < vars.length; i += 1) {
        if (vars[i].tag == tag) {
            return ok(vars[i].name);
        }
    }
    return err<std::string>("reflect: unknown union variant tag");
}

/// Extract the active payload `Value` stored inside a tagged Union `Value`.
std::Result<std::reflect::Value> std::reflect::Value::union_payload(std::reflect::Value self) {
    if (!self.get_type().is_union()) {
        return err<std::reflect::Value>("reflect: union_payload requires union, got " + self.get_type().name());
    }
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rv, ok := self.handle.(reflect.Value)\n  if !ok || !rv.IsValid() { return std__reflect__ValueResult{error: \"reflect: invalid union value\"} }\n  if !rv.CanAddr() { tmp := reflect.New(rv.Type()).Elem(); tmp.Set(rv); rv = tmp }\n  vf, okV := rv.Type().FieldByName(\"value\")\n  if !okV { return std__reflect__ValueResult{error: \"reflect: missing union payload field\"} }\n  vv := reflect.NewAt(vf.Type, unsafe.Add(rv.Addr().UnsafePointer(), vf.Offset)).Elem()\n  if vv.Kind() == reflect.Interface {\n    if vv.IsNil() { return std__reflect__ValueResult{error: \"reflect: union payload is nil\"} }\n    vv = vv.Elem()\n  }\n  addr := reflect.New(vv.Type()).Elem()\n  addr.Set(vv)\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Construct a tagged Union `Value` of `union_type` at variant `tag` holding `payload`.
std::Result<std::reflect::Value> std::reflect::make_union(
    std::reflect::Type union_type,
    int tag,
    std::reflect::Value payload
) {
    if (!union_type.is_union()) {
        return err<std::reflect::Value>("reflect: make_union requires union type, got " + union_type.name());
    }
    std::reflect::UnionVariantInfo[] vars = union_type.union_variants();
    std::Option<std::reflect::UnionVariantInfo> matched = none<std::reflect::UnionVariantInfo>();
    for (int i = 0; i < vars.length; i += 1) {
        if (vars[i].tag == tag) {
            matched = some(vars[i]);
            break;
        }
    }
    if (is_none(matched)) {
        std::string tname = union_type.name();
        return err<std::reflect::Value>(
            std::format("reflect: invalid tag {} for union {}", tag, tname)
        );
    }
    std::reflect::UnionVariantInfo variant = unwrap_option(matched);
    std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(variant.variant_type);
    if (is_error(slot_res)) {
        return slot_res;
    }
    std::reflect::Value slot = unwrap(slot_res);
    std::Result<bool> sr = std::reflect::set_value(slot, payload);
    if (is_error(sr)) {
        return err<std::reflect::Value>(unwrap_error(sr));
    }
    std::Result<std::reflect::Value> u_res = std::reflect::zero_value(union_type);
    if (is_error(u_res)) {
        return u_res;
    }
    std::reflect::Value u_val = unwrap(u_res);
    std::string err_msg = std::low::asm<std::string>(
        "func() string {\n  urv, okU := u_val.handle.(reflect.Value)\n  prv, okP := slot.handle.(reflect.Value)\n  if !okU || !urv.CanAddr() || !okP { return \"reflect: invalid union construction\" }\n  tf, okT := urv.Type().FieldByName(\"tag\")\n  vf, okV := urv.Type().FieldByName(\"value\")\n  if !okT || !okV { return \"reflect: malformed union struct\" }\n  tv := reflect.NewAt(tf.Type, unsafe.Add(urv.Addr().UnsafePointer(), tf.Offset)).Elem()\n  vv := reflect.NewAt(vf.Type, unsafe.Add(urv.Addr().UnsafePointer(), vf.Offset)).Elem()\n  tv.SetInt(int64(tag))\n  vv.Set(prv)\n  return \"\"\n}()"
    );
    if (!is_empty(err_msg)) {
        return err<std::reflect::Value>(err_msg);
    }
    return ok(u_val);
}

/// Construct a tagged Union `Value` matching variant Glang/Go name (or unqualified suffix).
std::Result<std::reflect::Value> std::reflect::make_union_by_name(
    std::reflect::Type union_type,
    std::string variant_name,
    std::reflect::Value payload
) {
    if (!union_type.is_union()) {
        return err<std::reflect::Value>("reflect: make_union_by_name requires union type, got " + union_type.name());
    }
    std::reflect::UnionVariantInfo[] vars = union_type.union_variants();
    for (int i = 0; i < vars.length; i += 1) {
        if (vars[i].name == variant_name || vars[i].go_name == variant_name ||
            std::string::has_suffix(vars[i].name, "::" + variant_name)) {
            return std::reflect::make_union(union_type, vars[i].tag, payload);
        }
    }
    return err<std::reflect::Value>(
        "reflect: union " + union_type.name() + " has no variant '" + variant_name + "'"
    );
}

/// Return the enumerator name of an Enum `Value`.
std::Result<std::string> std::reflect::Value::enum_name(std::reflect::Value self) {
    if (!self.get_type().is_enum()) {
        return err<std::string>("reflect: enum_name requires enum, got " + self.get_type().name());
    }
    std::Result<long> ord_res = self.as_int();
    if (is_error(ord_res)) {
        return err<std::string>(unwrap_error(ord_res));
    }
    int ord = unwrap(ord_res) as int;
    std::reflect::EnumMemberInfo[] members = self.get_type().enum_members();
    for (int i = 0; i < members.length; i += 1) {
        if (members[i].value == ord) {
            return ok(members[i].name);
        }
    }
    return err<std::string>("reflect: invalid enum ordinal");
}

/// Return the integer ordinal of an Enum `Value`.
std::Result<int> std::reflect::Value::enum_ordinal(std::reflect::Value self) {
    if (!self.get_type().is_enum()) {
        return err<int>("reflect: enum_ordinal requires enum, got " + self.get_type().name());
    }
    std::Result<long> ord_res = self.as_int();
    if (is_error(ord_res)) {
        return err<int>(unwrap_error(ord_res));
    }
    return ok(unwrap(ord_res) as int);
}

/// Construct an Enum `Value` from its member name.
std::Result<std::reflect::Value> std::reflect::make_enum(std::reflect::Type enum_type, std::string member_name) {
    if (!enum_type.is_enum()) {
        return err<std::reflect::Value>("reflect: make_enum requires enum type, got " + enum_type.name());
    }
    std::reflect::EnumMemberInfo[] members = enum_type.enum_members();
    for (int i = 0; i < members.length; i += 1) {
        if (members[i].name == member_name) {
            return std::reflect::make_enum_int(enum_type, members[i].value);
        }
    }
    return err<std::reflect::Value>("reflect: enum " + enum_type.name() + " has no member '" + member_name + "'");
}

/// Construct an Enum `Value` from its integer ordinal.
std::Result<std::reflect::Value> std::reflect::make_enum_int(std::reflect::Type enum_type, int ordinal) {
    if (!enum_type.is_enum()) {
        return err<std::reflect::Value>("reflect: make_enum_int requires enum type, got " + enum_type.name());
    }
    std::reflect::EnumMemberInfo[] members = enum_type.enum_members();
    bool found = false;
    for (int i = 0; i < members.length; i += 1) {
        if (members[i].value == ordinal) {
            found = true;
            break;
        }
    }
    if (!found) {
        std::string tname = enum_type.name();
        return err<std::reflect::Value>(
            std::format("reflect: invalid ordinal {} for enum {}", ordinal, tname)
        );
    }
    auto res = std::low::asm<std::reflect::ValueResult>(
        "func() std__reflect__ValueResult {\n  rt, ok := enum_type.raw.(reflect.Type)\n  if !ok || rt == nil { return std__reflect__ValueResult{error: \"reflect: invalid enum type\"} }\n  ev := reflect.New(rt).Elem()\n  ev.SetInt(int64(ordinal))\n  return std__reflect__ValueResult{value: std__reflect__Value{handle: ev}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::reflect::Value>(res.error);
    }
    return ok(res.value);
}

/// Invoke a function `Value` dynamically with `args`.
///
/// Returns `Ok(Some(result))` for non-void functions, or `Ok(None)` for `void` functions.
std::Result<std::Option<std::reflect::Value>> std::reflect::Value::call(
    std::reflect::Value self,
    std::reflect::Value[] args
) {
    if (self.kind() != std::reflect::Kind::FuncKind) {
        return err<std::Option<std::reflect::Value>>(
            "reflect: call requires function value, got " + self.get_type().name()
        );
    }
    std::reflect::Type[] ptypes = self.get_type().param_types();
    if (args.length != ptypes.length) {
        return err<std::Option<std::reflect::Value>>(
            std::format("reflect: function expected {} arguments, got {}", ptypes.length, args.length)
        );
    }
    std::reflect::Value[] converted = [];
    std::List<std::reflect::Value> arg_list = std::List<std::reflect::Value>::new();
    for (int i = 0; i < args.length; i += 1) {
        std::Result<std::reflect::Value> slot_res = std::reflect::zero_value(ptypes[i]);
        if (is_error(slot_res)) {
            return err<std::Option<std::reflect::Value>>(unwrap_error(slot_res));
        }
        std::reflect::Value slot = unwrap(slot_res);
        std::Result<bool> sr = std::reflect::set_value(slot, args[i]);
        if (is_error(sr)) {
            return err<std::Option<std::reflect::Value>>(
                std::format("reflect: argument {}: {}", i, unwrap_error(sr))
            );
        }
        push_back(&arg_list, slot);
    }
    converted = as_slice(&arg_list);
    auto res = std::low::asm<std::reflect::OptValueResult>(
        "func() std__reflect__OptValueResult {\n  fnRv, okF := self.handle.(reflect.Value)\n  if !okF || !fnRv.IsValid() || fnRv.Kind() != reflect.Func || fnRv.IsNil() {\n    return std__reflect__OptValueResult{error: \"reflect: cannot call nil function\"}\n  }\n  inVals := make([]reflect.Value, len(converted))\n  for i, av := range converted {\n    argRv, okA := av.handle.(reflect.Value)\n    if !okA || !argRv.IsValid() { return std__reflect__OptValueResult{error: \"reflect: invalid argument\"} }\n    inVals[i] = argRv\n  }\n  outVals := fnRv.Call(inVals)\n  if len(outVals) == 0 { return std__reflect__OptValueResult{has_value: false} }\n  addr := reflect.New(outVals[0].Type()).Elem()\n  addr.Set(outVals[0])\n  return std__reflect__OptValueResult{has_value: true, value: std__reflect__Value{handle: addr}}\n}()"
    );
    if (!is_empty(res.error)) {
        return err<std::Option<std::reflect::Value>>(res.error);
    }
    if (!res.has_value) {
        return ok(none<std::reflect::Value>());
    }
    return ok(some(res.value));
}

std::Result<std::Option<std::reflect::Value>> std::reflect::call_func(
    std::any fn,
    std::reflect::Value[] args
) => std::reflect::value_of_any(fn).call(args);
