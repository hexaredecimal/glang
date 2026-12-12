# The Glang Language Guide

Glang is a statically typed language with C++-style declarations and a Go
backend. The compiler frontend is written in C++; it emits Go source, which is
then built or run by the Go toolchain. The standard library is primarily
written in Glang, with inline Go reserved for operations that need Go runtime
or standard-library access.

## Contents

1. [Build and run](#1-build-and-run)
2. [Modules and imports](#2-modules-and-imports)
3. [Types, variables, and literals](#3-types-variables-and-literals)
4. [Functions and calls](#4-functions-and-calls)
5. [Control flow and iteration](#5-control-flow-and-iteration)
6. [Structs, unions, enums, and tuples](#6-structs-unions-enums-and-tuples)
7. [Arrays, slices, strings, and maps](#7-arrays-slices-strings-and-maps)
8. [Generics and variadic functions](#8-generics-and-variadic-functions)
9. [Operators and symbols](#9-operators-and-symbols)
10. [Standard library](#10-standard-library)
11. [Inline Go and current limits](#11-inline-go-and-current-limits)

## 1. Build and run

```glang
void main() {
}
```

Use the `gcli` driver to build an executable, emit Go source, or run a source
file:

```text
gcli build hello.g -o hello.exe
gcli build hello.g --go -o hello.go
gcli run hello.g
```

`main` may return `void` or `int`. The `nob` build tool also provides the
repository smoke test:

```text
nob test
```

## 2. Modules and imports

Dotted import paths map to `.g` files. For example, `import std.string;` loads
`std/string.g`; nested modules use directories, such as `std.fs.path` for
`std/fs/path.g`.

```glang
import std.assert;
import std.print;
import std.string;

void main() {
    std::string message = std::format("hello, {}", "Glang");
    std::println("{}", message);
    assert(message == "hello, Glang", "formatting");
}
```

The standard library APIs are generally under the `std::` namespace. Modules
can also expose free functions; UFCS (described below) lets those functions be
called with method syntax.

## 3. Types, variables, and literals

### Built-in types

| Glang type | Go representation |
| --- | --- |
| `bool` | `bool` |
| `char` | `rune` |
| `uchar` | `uint8` |
| `short`, `ushort` | `int16`, `uint16` |
| `int`, `uint` | `int32`, `uint32` |
| `long`, `ulong` | `int64`, `uint64` |
| `float`, `double` | `float32`, `float64` |
| `std::string` | `string` |
| `std::any` | `any` |

`void` denotes no return value. `auto` infers a local variable's type from its
initializer.

```glang
int count = 10;
auto ratio = 0.75;
const int limit = 100;
std::string message = "line one\nline two";
int* pointer = nullptr;
```

Integer literals are decimal and support digit separators (`_`). The current
lexer does not support hexadecimal, binary, octal, or exponent notation.
String and character literals support common backslash escapes. `nullptr`,
`true`, and `false` are literals.

### Compound types

- `T*` is a pointer.
- `T[N]` is a fixed-size array.
- `T[]` is a slice.
- `Value[Key]` is the compiler-provided hashmap type.
- `(T1, T2)` is a tuple.
- `struct Name { ... }` declares a struct.
- `union Name { A, B }` declares a tagged union whose alternatives are the
  listed types.
- `enum Name { A, B }` declares an enum with scoped members such as
  `Name::A`.

Go's runtime provides bounds checks for generated array and slice accesses.
Raw pointers and slices still require the programmer to manage valid addresses
and lifetimes.

## 4. Functions and calls

Functions may use block bodies or expression bodies with `=>`. Overloads are
selected by parameter types. Associated functions use `Owner::name`; free
functions and associated methods whose first parameter matches an expression
can also be called with UFCS.

```glang
struct Counter {
    int value;
}

Counter Counter::new(int start) => Counter{value: start};

void increment(Counter* self, int amount) {
    self.value += amount;
}

void main() {
    Counter counter = Counter::new(1);
    counter.increment(2);
}
```

### Function pointers and lambdas

Function pointer types use C-style declarators:

```glang
int (*transform)(int);
int (*callback)(int, ...);
```

The `...` form is variadic and receives its trailing arguments as a slice (for
heterogeneous values, `[]any`), not Go's `...T` calling convention. Arrow-style
function *types*, such as `(int) -> int`, are not supported. Lambda expressions
remain available as expressions, including capturing lambdas.

```glang
int double_value(int value) => value * 2;

void main() {
    int (*transform)(int) = double_value;
    int result = transform(21);
}
```

## 5. Control flow and iteration

Glang supports `if`, `switch`, `while`, `do ... while`, C-style `for`, and
range-based `for`.

```glang
int[3] values = [10, 20, 30];
int total = 0;
for (int value : values) {
    total += value;
}
```

Range loops use a colon; `for (value in values)` is not valid syntax. Iterable
values provide `iter()`, or are themselves iterators with `has_next()` and
`next()`. The standard library implements iteration for strings, arrays,
slices, lists, sets, stacks, queues, and hashmaps.

`switch` can be used as a statement or expression. It supports tagged-union
alternatives and `std::symbol` literals as cases, in addition to ordinary
values. `defer` schedules a statement to run when the
current function returns.

## 6. Structs, unions, enums, and tuples

Struct literals can use positional or named fields. Omitted fields are
value-initialized.

```glang
struct Point {
    int x;
    int y;
}

Point origin = Point{x: 0, y: 0};
```

Unions are tagged sum types. The active alternative is selected by the
initializer and can be matched with `switch`:

```glang
struct Text {}
struct Number {}
union Value { Text, Number };

int classify(Value value) =>
    switch (value) {
        case Text{} -> 1
        case Number{} -> 2
    };
```

Tuple values are accessed by numeric field (`pair.0`, `pair.1`):

```glang
(int, bool) pair = (7, true);
int number = pair.0;
bool valid = pair.1;
```

Tuple structural-binding statements are not implemented by Go code generation.

## 7. Arrays, slices, strings, and maps

```glang
import std.container.array;
import std.container.list;
import std.fs.path;

int[3] fixed = [1, 2, 3];
int[] view = fixed[1..3];
std::Array<int, 3> array = std::Array<int, 3>::new();
std::List<int> list = std::List<int>::new();

std::string path = "build" / "result.txt";
```

Slice expressions accept `..` ranges, including `value[start..end]`,
`value[..end]`, and `value[start..]`. String indexing and slicing use byte
offsets; the string iterator yields Unicode code points as `char` values.

Hashmaps retain their literal syntax: `[:]` creates an empty map and
`[key: value]` entries initialize one. Indexing returns a tuple `(value, found)`
without inserting a missing key:

```glang
int[std::string] scores = ["Glang": 10];
auto (score, found) = scores["Glang"];
```

`std.container.map` supplies `set`, `get`, `contains`, `remove`, `size`, and
iteration helpers for the built-in hashmap. The hashmap runtime supports
structural equality and hashing for aggregate keys.

Built-in value equality works without defining a custom `==` operator.
Aggregate values use structural equality; the same runtime support is used
when hashing hashmap keys.

## 8. Generics and variadic functions

Generic types and functions use angle-bracketed parameters. Const literal
parameters support values such as array sizes:

```glang
std::Array<int, 3> values = std::Array<int, 3>::new();
```

A parameter declared `T ... values` is a homogeneous variadic parameter and
is represented inside the function as a slice. Call arguments are packed into
that slice automatically. Use `std::any ... values` when the values may have
different types:

```glang
import std.print;

void main() {
    std::println("{} {} {}", 42, true, "Glang");
}
```

Heterogeneous type packs (`<T...>`) and argument-spread syntax (`args...`) are
not supported. A variadic C-style function pointer, `R (*fn)(Fixed, ...)`,
also receives its trailing values as a slice.

## 9. Operators and symbols

Custom operators are declared with attributes such as `[[infix_operator]]`,
`[[prefix_operator]]`, `[[postfix_operator]]`, `[[assign_operator]]`, and
`[[index_operator]]`. Symbol operator names are quoted with backticks in
declarations:

```glang
struct Vector { int x; int y; }

[[infix_operator]]
Vector `+`(Vector left, Vector right) =>
    Vector{left.x + right.x, left.y + right.y};
```

Import `std.string` to use string concatenation operators. The module defines
both `+` as an infix operator and `+=` as an assignment operator in Glang;
string concatenation is not a compiler-provided operator.

Pipeline syntax `value |> function(args)` inserts the value as the first
argument. User-defined literal suffixes can be implemented with
`[[user_literal]]`.

`sizeof(Type)` returns the generated Go representation's size in bytes as
`ulong`. It supports generic type parameters and aggregate, pointer, array,
slice, tuple, map, and callable types; the size follows Go's target layout and
is not a C/C++ ABI guarantee.

`std::symbol` is a code-generated type backed by `List<std::string>`. Its
colon-delimited literals split on whitespace while keeping punctuation
attached to each part:

```glang
std::symbol query = :users, name:;
std::string first = query.part(0);
```

## 10. Standard library

The current source modules under `std/` are:

| Import | Provides |
| --- | --- |
| `std.any` | `std::any`, emitted as Go `any`. |
| `std.assert` | `assert(condition)` and `assert(condition, message)`. |
| `std.prelude` | `std::string` and core slice/equality runtime declarations. |
| `std.string` | Length, trim, case conversion, search, prefix/suffix, replace, split, join, and string iteration. |
| `std.print` | `std::format` and `std::println`; `{}` placeholders use Go `fmt.Sprint`. |
| `std.string_builder` | `std::StringBuilder`, append, append-line, clear, length, and conversion to string. |
| `std.symbol` | `std::symbol`, part lookup, search, conversion, and first/last access. |
| `std.iter` | `std::Iterator<T>` and iteration over arrays and slices. |
| `std.container` | Re-exports the array, list, map, pair, set, stack, and queue modules. |
| `std.container.array` | Fixed-size `std::Array<T, N>`. |
| `std.container.list` | Dynamic `std::List<T>`. |
| `std.container.map` | Helpers for the built-in `Value[Key]` hashmap. |
| `std.container.pair` | `std::Pair<First, Second>` and `pair(...)`. |
| `std.container.set` | `std::Set<T>`. |
| `std.container.stack` | `std::Stack<T>`. |
| `std.container.queue` | `std::Queue<T>`. |
| `std.option` | Tagged `std::Option<T>`, `some`, `none`, and unwrapping helpers. |
| `std.result` | Tagged `std::Result<T>`, `ok`, `err`, and result helpers. |
| `std.math` | Generic arithmetic helpers including `abs`, `min`, `max`, `clamp`, `sqrt`, `pow`, and `factorial`. |
| `std.panic` | `panic` and `panic_value<T>`. |
| `std.fs` | Convenience filesystem functions returning `std::Result`. |
| `std.fs.file` | File read/write/append/remove, directory creation, file-kind queries, and line helpers. |
| `std.fs.path` | Path clean/join/name/parent/extension/absolute helpers and `/` joining. |
| `std.low` | `std::asm` and typed `std::low::asm<T>` for inline Go. |

`std::Option<T>` uses `std::Some<T>`/`std::None`; `std::Result<T>` uses
`std::Ok<T>`/`std::Err`. Filesystem functions return these result values so
errors remain explicit.

## 11. Inline Go and current limits

Import `std.low` for Go source that cannot yet be expressed in Glang:

```glang
import std.low;

void example() {
    std::asm("_ = 1");
    int count = std::low::asm<int>("int32(len(\"hello\"))");
}
```

The source argument must be a string literal and is copied into generated Go.
`std::asm` emits statements; `std::low::asm<T>` emits an expression with the
specified Glang result type. Inline source is not checked by the Glang
typechecker, so errors are reported by Go.

The Go backend does not provide native C/C++ ABI interoperability. A small
number of compiler hooks remain for core runtime operations, including slice
append/access, equality, hashmap support, and panic/exit; ordinary library
functions are implemented in Glang wherever practical. Filesystem wrappers use
inline Go around Go's `os` and `filepath` APIs.
