# The Glang Language Guide

Welcome to Glang—an experimental statically typed systems and application programming language that transpiles to modern C++26. Glang pairs C-like control over memory and native FFI with ergonomic features such as generics, UFCS, type packs, custom operators, `defer`, pipelines, and compile-time attribute reflection.

---

## Table of Contents

1. [Getting Started](#1-getting-started)
2. [Modules and Imports](#2-modules-and-imports)
3. [Variables, Types, and Literals](#3-variables-types-and-literals)
4. [Functions, Overloading, UFCS, and Lambdas](#4-functions-overloading-ufcs-and-lambdas)
5. [Control Flow, Loops, and `defer`](#5-control-flow-loops-and-defer)
6. [Structs, Unions, Enums, and Tuples](#6-structs-unions-enums-and-tuples)
7. [Pointers, Arrays, Slices, and Maps](#7-pointers-arrays-slices-and-maps)
8. [Generics and Variadic Type Packs](#8-generics-and-variadic-type-packs)
9. [Custom Operators, Pipelines, and User Literals](#9-custom-operators-pipelines-and-user-literals)
10. [Custom Attributes and Reflection](#10-custom-attributes-and-reflection)
11. [Memory Management and the Standard Library](#11-memory-management-and-the-standard-library)
12. [C and C++ Interoperability](#12-c-and-c-interoperability)
13. [Common Pitfalls and Current Compiler Quirks](#13-common-pitfalls-and-current-compiler-quirks)

---

## 1. Getting Started

Glang source files use the `.g` extension (legacy tests also use `.cl`). A minimal program imports `std.io.print` and defines `main`:

```glang
import std.io.print;

void main() {
    println("Hello, {}!", "Glang");
}
```

### Compiling and Running

Using the `gcli` compiler driver:

```bash
# Compile directly to a native executable
gcli build hello.g -o hello

# Emit generated C++26 only
gcli build hello.g --cpp -o hello.cpp

# Inspect generated C++ on stdout
gcli build hello.g --cpp --so

# Pass native C/C++ include dirs, library dirs, and libraries
gcli build app.g -o app -I./include -L./lib -lm
```

`main` may return `void` or `int`, use a block `{ ... }` or expression shorthand `=>`, and small scripts can even place statements directly at top level without declaring `main`.

---

## 2. Modules and Imports

Dotted module names map directly to files on disk (for example, `std.string.format` maps to `std/string/format.g`, and `std.container` maps to `std/container.g`).

```glang
import std.io.print;                  // Bring all public symbols into scope
import std.io.print: print, println;  // Selective import
import std.result, std.option;        // Multiple modules in one statement
```

Key rules:
- **Private symbols**: Mark internal module helpers with `[private]` so they are not exported to importers.
- **Operators are always imported**: `[prefix_operator]`, `[infix_operator]`, `[postfix_operator]`, `[assign_operator]`, and `[index_operator]` declarations are imported wholesale and transitively across re-exports, even when you write a selective import list.

---

## 3. Variables, Types, and Literals

### Scalar Types

Glang exposes C-style scalar types backed by your target C++ toolchain:
- Boolean & character: `bool`, `char`, `uchar`
- Signed integers: `short`, `int`, `long`
- Unsigned integers: `ushort`, `uint`, `ulong`, `size_t` (via `std.types.size`)
- Floating point: `float`, `double`
- Special types: `void`, `auto` (local type inference)

### Bindings and Qualifiers

```glang
int count = 10;
auto ratio = 0.75;           // Inferred as double
const int MAX_ITEMS = 128;   // Constant binding
static int call_counter = 0; // Static storage duration
```

### Literals and Casts

```glang
int dec = 1_000_000;
int hex = 0xFF_00;
int bin = 0b1010_0101;
int oct = 0o755;
double eps = 1.5e-6;
char nl = '\n';
const char* msg = "line 1\nline 2";
int* p = nullptr;

// Explicit cast with `as`
double exact = (count as double) / 3.0;
```

---

## 4. Functions, Overloading, UFCS, and Lambdas

### Declarations and Expression Bodies

Functions use `ReturnType name(params)` syntax. Short single-expression functions can use `=>`:

```glang
int add(int a, int b) {
    return a + b;
}

int square(int x) => x * x;

(int, int) swap(int a, int b) => (b, a);
```

> **Note:** Inside a `=>` shorthand body, if a line starts with `(` or `[`, the parser stops postfix chaining so the next declaration (such as a tuple return type or `[attribute]`) is not mistaken for a call or index.

### Overloading and Methods (`::`)

Functions can be overloaded by parameter types. Namespaced/associated methods use `Owner::method`:

```glang
struct Counter {
    int value;
}

Counter Counter::new(int start) => Counter{value: start};

void Counter::inc(Counter* self, int delta) {
    self.value += delta; // Auto-dereferences `self`
}
```

### Uniform Function Call Syntax (UFCS)

Any free function or `Owner::` method whose first parameter matches `expr` (or `expr*`) can be called using method syntax:

```glang
auto c = Counter::new(10);
c.inc(5);          // Calls Counter::inc(&c, 5)
println(c.value);  // 15
```

### Function Types and Lambdas

Glang has two callable type forms:
- **Closures / general callables**: `(Arg1, Arg2) -> Ret` (lowered to `std::function`; supports captures)
- **C function pointers**: `Ret (*)(Arg1, Arg2)` (for `c_abi` callbacks and interop)

```glang
type Transform = (int) -> int;

int apply(int x, Transform fn) => fn(x);

void main() {
    int bias = 10;

    // Braced lambda (with or without explicit parameter types)
    Transform add_bias = { int x -> x + bias; };

    // Arrow lambda
    Transform doubled = (x) -> x * 2;

    // Trailing closure syntax
    int a = apply(5) { int x -> x + 1; };
    int b = apply(5, doubled);
}
```

---

## 5. Control Flow, Loops, and `defer`

### `if` and `switch` Expressions

Both `if` and `switch` work as statements or value-producing expressions (using `yield` in multi-statement branches):

```glang
int abs_val = if (x < 0) { yield -x; } else { yield x; };

const char* label = switch (score) {
    case 0..59 -> "needs work"
    case 60..89 -> "passing"
    case 90..100 -> "excellent"
    default -> "out of range"
};
```

> **Caution:** If an `if` expression omits `else` and the condition is false, it produces a default-initialized value. If a `switch` expression has no `default` and no `case` matches, it throws `std::logic_error` at runtime.

### Loops and Range-Based `for`

```glang
// C-style for loop
for (int i = 0; i < 5; ++i) {
    print("{} ", i);
}

// Range-based `for` over arrays, Lists, Strings, iterators, or tuples/packs
int[3] nums = [10, 20, 30];
for (auto n : nums) {
    println(n);
}

// `in` is also accepted as an alias for `:`
for (ch in "abc") {
    println(ch);
}
```

How range-`for` works under the hood:
- Over **tuples and `<T...>` type packs**, the compiler statically unrolls the loop at compile time so each iteration can have a different type.
- Over **iterators and containers**, if the value already implements `has_next()`/`next()`, it iterates directly; otherwise it calls `.iter()` (defined for slices, `List<T>`, `String`, `const char*`, `Lazy<T>`, etc.).

### `defer`

`defer` registers cleanup code to run when the enclosing lexical block exits, in reverse registration order (LIFO):

```glang
void process_file() {
    auto res = std::memory::alloc<char>(256).unwrap();
    defer res.release();

    // Even on early return, res.release() runs automatically
    if (true) {
        return;
    }
}
```

---

## 6. Structs, Unions, Enums, and Tuples

### Structs, Associated Aliases, and Literals

```glang
struct Point {
    type Scalar = double;
    Scalar x = 0.0;
    Scalar y = 0.0;
}

Point a = Point{1.0, 2.0};        // Positional
Point b = Point{y: 4.0, x: 3.0};  // Named
Point c = Point{x: 5.0};          // `y` defaults to 0.0
Point::Scalar dist_x = b.x - a.x;
```

### Unions and Enums

- **`union`** overlays fields without a compiler-managed tag (`std.variant` / `std.result` store an explicit `enum` tag alongside a union/wrapper). When a union contains non-trivial types like `Ref<T>`, manage initialization and destruction explicitly via `placement_init` / `placement_move` / `destroy_at` inside the owning struct's lifecycle hooks (`[[destructor]]`, `[[copy_constructor]]`, `[[move_constructor]]`, `[[eq]]`, `[[hash]]`).
- **`enum`** defines scoped constants accessed via `EnumName::Member`.

```glang
enum Color { Red, Green, Blue }

Color favorite = Color::Green;
```

### Tuples and Structural Binding

Tuples group heterogeneous values and destructure cleanly:

```glang
(int, bool) pair = (42, true);
int num = pair.0;

// Structural binding works on tuples, structs, fixed arrays, and slices
auto (value, ok) = pair;
auto (px, py) = Point{3.0, 4.0};
auto (first, second) = [10, 20];
```

---

## 7. Pointers, Arrays, Slices, and Maps

### Pointers (`T*`)

Take addresses with `&` and dereference with `*`. Both `.` and `->` automatically dereference pointers (`p.field` and `p->field`). Pointer and fixed-size array indexing (`ptr[i]`, `arr[i]`) are implemented in `std.index` (imported by `std.prelude`) via `[[index_operator]]` `` `&[]` `` overloads.

### Fixed Arrays (`T[N]`), `Array<T, const N>`, and Slices (`T[]` / `Slice<T>`)

```glang
import std.prelude;
import std.container.array;

int[4] arr = [1, 2, 3, 4];
int len = arr.length;          // 4

// Generic fixed-size array wrapper from std.container.array
Array<int, 4> ga = Array<int, 4>::filled(7);
ga[1] = 20;

// Slices are `Slice<T>` values from std.container.slice (`T[]` is syntax sugar)
int[] slice = arr;             // Non-owning view { data: &arr[0], length: 4 }
int[] middle = slice[1..3];    // Elements [2, 3]; slice[1:3] also works
int[] prefix = slice[..2];
int[] suffix = slice[2..];

// C-style decay: both T[N] and T[] implicitly convert to T*
int* raw = arr;
```

`Slice<T>` provides `Slice<T>::new(ptr, count)`, `from_ptr(ptr, count)`, `to_pointer(s)`, `[[index_operator]]` `` `&[]` ``, and `[[infix_operator]]` `==` / `!=`. Runtime-sized local arrays (`int[n] buf;`) are supported inside functions; do not return slices pointing to local stack/array storage.

### Hash Maps (`Value[Key]`)

Map types write value type before `[key_type]`:

```glang
int[const char*] ages = ["alice": 30, "bob": 25];
int[const char*] empty = [:];

ages["carol"] = 28; // Insert or update

// Reading yields (value, found) without inserting missing keys
auto (age, found) = ages["alice"];
if (found) {
    println("Alice is {}", age);
}
```

Struct keys are hashed recursively by field values, and `const char*` keys hash and compare by string contents. Hash maps and compile-time tuple indexing remain built into the compiler, while container, array, pointer, slice, and string indexing live in the standard library.

---

## 8. Generics, Const Literal Generics, and Variadic Type Packs

### Generic Declarations and Implicit Type Parameters

```glang
struct RefPair<A, B> {
    A first;
    B second;
}

T identity<T>(T value) => value;

// Single-letter undeclared uppercase names become implicit generic parameters
T pick_first(T a, T b) => a;
```

Type parameters are inferred from call arguments **and** expected result types (such as variable types or `return` targets). Supply explicit `<...>` when context cannot infer a type (e.g., `List<int>::new()`).

### Const Literal Generics (`const N: Type`)

Generic structs, functions, methods, and type aliases can parameterize over compile-time constant values (`int`, `ulong`, `bool`, `char`, etc.) and specialize with integer (including negative), boolean, or character literal arguments:

```glang
import std.container.array;

struct FixedBuf<T, const N: int> {
    T[N] items;
}

int sum_static<const N: int>(int[N] arr) {
    int total = 0;
    for (int i = 0; i < N; i += 1) {
        total += arr[i];
    }
    return total;
}

int offset_by<const K: int>(int x) => x + K;
bool flag_val<const B: bool>() => B;
char tag_char<const C: char>() => C;

void example() {
    int[3] raw = [10, 20, 30];
    int s = sum_static(raw);            // Infers N = 3 from int[3]
    int shifted = offset_by<-5>(42);    // 37
    Array<double, 4> vec = Array<double, 4>::filled(1.0);
}
```

### Homogeneous Variadics vs Type Packs (`<T...>`)

Glang supports two distinct variadic mechanisms:

1. **Homogeneous variadic slice (`T... args`)**: Packs any number of `T` values into a `T[]` (`Slice<T>`):
   ```glang
   int sum_all(int... nums) {
       int total = 0;
       for (int n : nums) { total += n; }
       return total;
   }
   ```
2. **Heterogeneous variadic type pack (`<T...>`, `T... args`)**: Captures mixed argument types at compile time, iterates over them with compile-time-unrolled `for (auto arg : args)`, and forwards them with `args...`:
   ```glang
   void log_all<T...>(const char* tag, T... args) {
       print("[{}] ", tag);
       for (auto item : args) {
           print("{} ", item);
       }
       println();
   }

   void log_info<T...>(T... args) => log_all("INFO", args...);
   ```

---

## 9. Custom Operators, Pipelines, and User Literals

### Custom Operators

Annotate functions with `[infix_operator]`, `[prefix_operator]`, `[postfix_operator]`, `[assign_operator]`, or `[index_operator]`. Quote symbol names in backticks when declaring them; use them bare in expressions:

```glang
struct Vec { double x; double y; }

[[infix_operator]]
Vec `+`(Vec a, Vec b) => Vec{a.x + b.x, a.y + b.y};

[[infix_operator]]
double dot(Vec a, Vec b) => a.x * b.x + a.y * b.y; // Identifier infix operator

[[assign_operator]]
void `+=`(Vec* self, Vec rhs) {
    self.x += rhs.x;
    self.y += rhs.y;
}

[[index_operator]]
double* `&[]`(Vec* self, int axis) => if (axis == 0) { yield &self.x; } else { yield &self.y; };
```

Supported operator forms:
- **Assignment (`[[assign_operator]]`)**: Two-parameter functions for `=`, `+=`, `-=`, `*=`, `/=`, `%=`, `<<=`, `>>=`, `&=`, `|=`, and `^=` (`(Target* self, Rhs value)`).
- **Indexing (`[[index_operator]]`)**:
  - `` `[]`(target, idx) `` (2 params): Value read (`target[idx]`).
  - `` `[]=`(target, idx, value) `` (3 params): Index write (`target[idx] = value`; also supports compound assignments like `target[idx] += delta` when `` `[]` `` is defined).
  - `` `&[]`(target, idx) `` (2 params returning `Elem*` or `const Elem*`): Addressable element lookup supporting reads, writes, compound assignments, and address-of (`&target[idx]`). `const` targets and `const` pointer returns reject mutation.

> **Precedence reminder:** Custom infix operators parse **below** `||` and **above** `=`. Wrap mixed comparisons in parentheses: `(v1 dot v2) > 0.0`.

Use `[no_custom_operators]` on a function if you need guaranteed built-in operator resolution inside its body. Null checks (`ptr == nullptr`) always use built-in pointer equality.

### Pipelines (`|>`)

`x |> f(a)` lowers syntactically to `f(x, a)`, letting you chain transformations cleanly:

```glang
import std.pipe;

int add_one(int x) => x + 1;
int mul(int x, int k) => x * k;

void main() {
    int res = 5 |> add_one |> mul(3); // 18
}
```

### User-Defined Literals (`[user_literal]`)

Attach `[user_literal]` to a single-argument conversion function (note the snake_case attribute name `user_literal`):

```glang
struct Meters { double value; }

[[user_literal]]
Meters m(double v) => Meters{v};

void main() {
    auto d = 12.5m;
    println(d.value);
}
```

---

## 10. Custom Attributes and Reflection

You can define typed compile-time metadata schemas using `[[attribute]]` on non-generic structs, attach them to declarations or variables, and inspect them at runtime via `std.reflect.attributes`.

```glang
import std.io.print;
import std.reflect.attributes;

enum HttpMethod { Get, Post }

[[attribute]]
struct Route {
    HttpMethod method;
    const char* path;
}

[[Route(HttpMethod::Get, "/health")]]
void health_check() {
    println("ok");
}

void main() {
    auto all = Reflect::get_attributes();
    for (auto info : all) {
        if (info.is_function && has(info.data, "path")) {
            println("Route {} -> {}", info.target_name, as_string(get(info.data, "path")));
        }
    }
}
```

Constraints for `[[attribute]]` structs:
- Must be a non-generic `struct` (no `union`, `enum`, or `type` alias).
- Allowed field types: scalar primitives (not `void`/`auto`), `const char*`, `enum` types, and nested non-generic `[[attribute]]` structs.
- Argument expressions must be compile-time constants (literals, unary `-/+/!`, enum members, nested attribute literals), passed positionally or with `field: val` / `field = val`.

---

## 11. Memory Management and the Standard Library

### Choosing an Ownership Strategy

| Type | Ownership Model | Key Operations |
|---|---|---|
| `Ref<T>` (`std.memory.rc`) | Reference-counted nullable heap handle (`std::shared_ptr<T>`) | `Ref<T>::null()`, `Ref<T>::new()`, `Ref<T>::from(v)`, `Ref<T>::array(n)`, `Ref<T>::adopt(p, del)`, `.use_count()`, `.is_null()`, `.is_unique()`, `.reset()`, `.clone_value()`, `.downgrade()`, `placement_init`, `placement_move`, `destroy_at` |
| `Weak<T>` (`std.memory.rc`) | Non-owning weak observer (`std::weak_ptr<T>`) breaking cycles | `Weak<T>::null()`, `Weak<T>::from(r)`, `downgrade(r)`, `.lock()` / `lock(w)`, `.expired()`, `.use_count()`, `.reset()` |
| `Owned<T>` (`std.memory.owned`) | Manual exclusive buffer handle (`ptr`, `count`) | `alloc<T>(n)`, `.clone()`, `.resize(n)`, `.release()`, `.take()` |
| `T*` / `T[]` (`Slice<T>`) | Non-owning raw pointer / slice view | `&x`, `*p`, `arr[a..b]`, `Slice<T>::new(p, n)`, `from_ptr(p, n)` |

### Essential Standard Library Types

- **`String` & `format` (`std.string`, `std.string.format`)**: Value-semantic string with union-backed storage (`StringStorage` overlays `char[40]` and `Ref<char>` in 40 bytes, keeping `sizeof(String) == 48`) and copy-on-write heap sharing. Up to 39 characters live inline (`SSO_CAPACITY = 39`, excluding the terminating NUL); longer strings switch the union to heap `Ref<char>` automatically. Struct lifecycle/value hooks (`[[destructor]]`, `[[copy_constructor]]`, `[[move_constructor]]`, `[[eq]]`, `[[hash]]`) handle union teardown, COW cloning, and content-based hashing/equality in `List<String>` and hash maps. Supports `+`, `==`, `!=`, `[i]` character indexing (`[]` / `[]=`, detaching COW heap buffers on write), `.push()`, `.clone()`, `.c_str()`, and type-safe `format("{} {}", a, b)`.
- **`List<T>` (`std.container.list`)**: Dynamic array backed by `Ref<T>`. Copying a `List<T>` shares its backing handle; call `.clone()` for an independent copy. Supports `[i]` mutable/`const` indexing via `` `&[]` ``, `.push()`, `.pop()` -> `(T, bool)`, `.as_slice()`, `.release()`, and `for (x : list)`.
- **`Array<T, const N: ulong>` (`std.container.array`)**: Fixed-size stack-allocated generic array wrapper with `.new()`, `.filled(v)`, `.len()`, `.data()`, `.fill(v)`, `.get(i)`, `.set(i, v)`, `.iter()`, and mutable/`const` `[i]` indexing.
- **`Slice<T>` & `std.index` (`std.container.slice`, `std.index`, imported via `std.prelude`)**: `T[]` resolves to `Slice<T>`. `std.index` supplies pointer and fixed-array indexing (`T*`, `T[N]`), while `std.container.slice` supplies `Slice<T>::new`, `from_ptr`, `to_pointer`, slice indexing, and `==` / `!=` comparison.
- **`Lazy<T>` (`std.algo.lazy.seq`)**: Single-pass pull-based sequence pipelines from `range(a, b)` or `.to_lazy()` with `map`, `filter`, `take`, `drop`, `flat_map`, `enumerate`, `zip`, `fold`, `to_list`.
- **`Option<T>` & `Result<T>` (`std.option`, `std.result`)**:
  ```glang
  import std.result;

  Result<int> divide(int a, int b) {
      if (b == 0) {
          return std::error<int>("division by zero");
      }
      return std::ok(a / b);
  }

  void main() {
      auto r = divide(10, 2);
      if (is_error(r)) {
          println("Error: {}", r.unwrap_err());
      } else {
          println("Result: {}", r?); // `?` unwraps or panics; `??` supplies fallback
      }
  }
  ```
- **`Date`, `TimeOfDay`, `DateTime`, `Duration`, `Clock` (`std.time`)**: Proleptic Gregorian calendar values with millisecond precision. Dates and times normalize out-of-range fields, epoch conversions cover pre-1970 timestamps, `Duration` keeps signed fractional seconds, and ISO 8601/RFC 3339 text plus `strftime`-style patterns (`%Y`, `%m`, `%d`, `%H`, `%M`, `%S`, `%L`, ...) are supported. `DateTime::now()` and `Date::today()` use the C wall clock at one-second resolution; `DateTime::now_at_offset(minutes)` applies a fixed offset.
- **Other std modules**: `std.fs` (`Path` with `/` composition, `read_to_string`, `write`), `std.string.builder` (`StringBuilder`), `std.container` (`Set`, `Stack`, `Queue`, `BitSet`, `Heap`, `Pair`), `std.encoding` (`hex`, `base64`), `std.hash` (FNV-1a, djb2), `std.math` (including xorshift64 `Rng`), `std.geom` (`Vec2`, `Vec3`, `Rect`), `std.cui` (immediate-mode UI bindings).

---

## 12. C and C++ Interoperability

Combine `[[extern]]`, `c_abi`, `link_name`, and `cpp_include` to call native C/C++ libraries cleanly:

```glang
[[cpp_include("math.h")]]

[[extern, c_abi, link_name("cos")]]
double c_cos(double radians);

type Callback = void (*)(int);

[[extern, c_abi]]
void register_hook(Callback cb);
```

- `[[extern, c_abi]]` emits `extern "C"` linkage.
- `[[link_name("...")]]` lets you expose an ergonomic or namespaced Glang name mapped to any native symbol.
- `[[cpp_include("...")]]` inserts `#include "..."` directly into the generated C++ output.

---

## 13. Common Pitfalls and Current Compiler Quirks

Because Glang is under active development, keep these current compiler behaviors in mind:

1. **Loose assignment/pointer checking**: The type checker currently permits `any -> void*`, `T* <-> U*`, and `T[N] / T[] -> U*` without explicit casts, and passes `-fpermissive` to `g++`. Treat pointer types carefully and add explicit `as` casts when converting types intentionally.
2. **Use `[user_literal]`, not `[userLiteral]`**: Although `userLiteral` appears in some diagnostics, only `user_literal` activates user-defined literal resolution.
3. **`std.result` uses `is_error` / `is_ok`**: Some older tests in `tests/` still reference pre-refactor spellings (`isErr`/`is_err`); `std/result.g` defines `is_ok` and `is_error`.
4. **`List<T>` copy vs clone**: Assigning `auto b = a;` shares `Ref<T>` storage between `a` and `b`. Call `a.clone()` when you want an independent mutable copy.
5. **Lazy sequences**: Import `std.algo.lazy.seq` (and `std.algo.range`) directly—`std.container.lazy` references an older `std.container.sequence` path.
