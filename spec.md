# Glang Language and Backend Specification

**Status:** Current implementation  
**Frontend:** C++ compiler frontend  
**Backend:** Go source generation and the Go toolchain  

This specification describes the language and standard library currently
present in the repository. It does not describe the removed C++ backend or the
former C++ standard library. The compiler and standard library are evolving;
the smoke program in `examples/tagged_union.g` and source files under `std/`
are the executable reference for implemented behavior.

## 1. Compilation and modules

The compiler pipeline lexes and parses Glang, resolves imports and types,
generates Go source, and invokes Go to build or run the result.

```text
gcli build program.g -o program.exe
gcli build program.g --go -o program.go
gcli run program.g
nob test
```

`--go` writes generated Go source instead of invoking `go build`. `gcli run`
generates temporary Go source and uses `go run`. `nob test` builds the
compiler and runs the tagged-union/standard-library smoke program.

Imports use dotted names mapped to `.g` files: `std.fs.file` maps to
`std/fs/file.g`. The compiler resolves modules relative to the project and
repository standard-library paths. Public standard-library APIs are generally
written in Glang; selected runtime or OS operations use inline Go.

## 2. Lexical and literal rules

Identifiers begin with an ASCII letter or `_` and continue with ASCII letters,
digits, or `_`. Whitespace separates tokens. The language supports `//`
comments, block comments, and documentation comments.

Literal forms include:

- Decimal integers and decimal floating-point values. Integer literals may
  contain `_` separators; radix prefixes and exponent notation are not
  currently supported by the lexer.
- Double-quoted strings and single-quoted character literals with escapes.
- `true`, `false`, and `nullptr`.
- User-defined suffix literals, resolved through `[[user_literal]]`.
- Colon-delimited `std::symbol` literals, for example `:A, B, C:`. Their
  contents are split into whitespace-separated parts; punctuation remains
  attached to each part.

The token `in` is not a range-loop separator. Range-based loops use `:`.

## 3. Core syntax

The following EBNF summarizes declaration and statement syntax. Expression
precedence and context-sensitive parsing are described after the grammar.

```ebnf
program             = { import | declaration | statement } ;
import              = "import" module_path [ ":" import_names ] [ ";" ] ;
module_path         = identifier { "." identifier } ;
import_names        = identifier { "," identifier } ;

declaration         = { attribute }
                      ( struct_decl | union_decl | enum_decl | type_alias
                      | function_decl | variable_decl ) ;
attribute           = "[" attribute_list "]" | "[[" attribute_list "]]" ;
attribute_list      = attribute_item { "," attribute_item } ;
attribute_item      = identifier [ "(" [ expression_list ] ")" ] ;

type_parameters     = "<" type_parameter { "," type_parameter } ">" ;
type_parameter      = identifier | "const" type identifier ;
type_arguments      = "<" type_argument { "," type_argument } ">" ;
type_argument       = type | integer_literal | char_literal
                    | "true" | "false" ;

struct_decl         = "struct" qualified_name [ type_parameters ]
                      "{" { field_decl | type_alias } "}" ;
union_decl          = "union" qualified_name [ type_parameters ]
                      "{" [ type_list ] "}" ;
enum_decl           = "enum" qualified_name "{"
                      identifier { "," identifier } [ "," ] "}" ;
field_decl          = type identifier [ "=" expression ] ";" ;
type_alias          = "type" qualified_name [ type_parameters ]
                      "=" type [ ";" ] ;

function_decl       = type qualified_name [ type_parameters ]
                      "(" [ parameter_list ] ")"
                      ( block | "=>" expression [ ";" ] | ";" ) ;
parameter_list      = parameter { "," parameter } ;
parameter           = type [ "..." ] [ identifier ] ;

type                = qualified_name [ type_arguments ]
                      { "*" | "[]" | "[" type "]" }
                    | tuple_type
                    | function_pointer_type ;
function_pointer_type
                    = qualified_name [ type_arguments ] { "*" }
                      "(*" [ identifier ] ")" "("
                      [ type_list | type_list "," "..." ] ")" ;
tuple_type          = "(" type { "," type } ")" ;
type_list           = type { "," type } ;
qualified_name      = identifier { "::" identifier } ;

variable_decl       = [ "const" | "static" ] type identifier
                      [ "=" expression ] ";" ;
statement           = block | variable_decl | type_alias
                    | "return" [ expression ] [ ";" ]
                    | "yield" expression [ ";" ]
                    | "break" [ ";" ] | "continue" [ ";" ]
                    | "defer" statement
                    | "if" "(" expression ")" statement [ "else" statement ]
                    | "while" "(" expression ")" statement
                    | "do" statement "while" "(" expression ")" [ ";" ]
                    | c_for | range_for | expression [ ";" ] ;
block               = "{" { statement } "}" ;
c_for               = "for" "(" [ statement | expression ] ";"
                      [ expression ] ";" [ expression ] ")" statement ;
range_for           = "for" "(" [ "auto" | type ] identifier ":"
                      expression ")" statement ;
```

Function pointer types use C-style syntax, such as `int (*callback)(int)` and
`int (*callback)(int, ...)`. Arrow-style function types such as
`(int) -> int` are not accepted. Arrow syntax remains available in lambda
expressions; it is not a type form.

Generic parameter packs (`<T...>`) and argument spreading (`args...`) are not
supported. A `T ... values` parameter declares a variadic parameter; its
arguments are packed into a slice.

## 4. Types and values

### 4.1 Built-in and standard types

| Glang type | Generated Go type |
| --- | --- |
| `bool` | `bool` |
| `char`, `uchar` | `rune`, `uint8` |
| `short`, `ushort` | `int16`, `uint16` |
| `int`, `uint` | `int32`, `uint32` |
| `long`, `ulong` | `int64`, `uint64` |
| `float`, `double` | `float32`, `float64` |
| `std::string`, `std::any` | `string`, `any` |
| `T*`, `T[N]`, `T[]` | `*T`, `[N]T`, `[]T` |

`auto` is local type inference. `void` is used for functions without a return
value. `Value[Key]` is the compiler-provided hashmap syntax.

### 4.2 Aggregate and callable types

- Structs are emitted as Go structs. Struct literals accept positional or
  named field initializers.
- `union Name { A, B }` is a tagged sum type. The generated value stores a
  tag and the active payload. `switch` can match alternatives by type or
  literal pattern. A value of any listed alternative type implicitly converts
  to the union type, including in function arguments and struct fields.
- Enums provide scoped named values.
- Tuples are fixed-size heterogeneous values with numeric fields (`.0`, `.1`).
  Structural-binding statements are not implemented by Go code generation.
- C-style function pointer types are emitted as Go function types. Variadic
  function pointers receive a trailing slice parameter.
- Lambda expressions can produce closures, including captured values.

### 4.3 Equality and hashmap keys

Built-in `==` and `!=` work for supported values without a user-defined
operator. Aggregate equality is structural. Compiler-managed hashmap support
uses corresponding equality and hashing behavior, including aggregate keys.
Hashmap indexing returns `(value, found)` and does not insert a missing key.
The map literal for an empty hashmap is `[:]`.

## 5. Functions, generics, and control flow

Functions can have block bodies or expression bodies (`=>`). Overloads are
selected by parameter types. Associated functions use `Type::function`; UFCS
allows a matching first parameter to be called as `value.function(...)`.

Generic type and function parameters use `<T, U>`. Const literal parameters
use `const type name` in the parameter list and accept supported compile-time
integer, boolean, or character arguments. Specializations are generated when
needed.

For `T ... values`, the function receives a `T[]` slice. For heterogeneous
values, declare `std::any ... values`; the generated parameter is `[]any`.
Callers pass ordinary comma-separated values; the compiler packs them into the
slice, including an empty slice when no trailing values are supplied.

Control flow includes `if`, `switch`, `while`, `do ... while`, C-style `for`,
colon-based range `for`, `break`, `continue`, and `defer`. Range loops iterate
arrays, slices, strings, the standard containers, maps, and custom values that
provide `iter()` and an iterator with `has_next()`/`next()`.

`switch` is usable as a statement or expression. It handles tagged-union
alternatives and `std::symbol` literals as well as ordinary cases.

## 6. Operators, lambdas, and literals

Built-in arithmetic, comparison, logical, bitwise, assignment, member, call,
index, and slice expressions are supported. Slice ranges accept `..` and `:`
separators; `value[start..end]`, `value[..end]`, and `value[start..]` are
supported forms.

Custom operators use attributes including `[[infix_operator]]`,
`[[prefix_operator]]`, `[[postfix_operator]]`, `[[assign_operator]]`, and
`[[index_operator]]`. Symbol operator names are quoted with backticks in their
declarations. The `|>` pipeline operator is not supported by the current
parser.

`sizeof(Type)` returns the size of the generated Go type as `ulong`. It is
lowered through Go's `unsafe.Sizeof`, so results follow the selected Go target
and do not promise C or C++ ABI layout.

The `std.string` module defines string `+` as an infix operator and string
`+=` as an assignment operator. These operators are standard-library
definitions, not compiler-provided string concatenation.

Lambda expressions include arrow and braced forms. The arrow expression form
does not make `(Args) -> Result` valid as a type.

User-defined literal suffixes are resolved with `[[user_literal]]`. The
`std::symbol` literal syntax is `:words separated by whitespace:`; its parts
are available as strings and may be used in `switch` cases.

## 7. Standard library

The current module set is the source tree under `std/`:

| Module | API area |
| --- | --- |
| `std.prelude`, `std.any` | String and any type declarations plus core runtime operations. |
| `std.assert`, `std.panic` | Assertions and panic helpers. |
| `std.print` | `std::format` and `std::println`, with sequential `{}` placeholders. |
| `std.string` | String operations and iteration. Length/index/slice offsets are byte-based; iteration yields Unicode code points. |
| `std.string_builder` | Mutable string builder operations. |
| `std.symbol` | Symbol parts, lookup, membership, conversion, first/last. |
| `std.iter` | Iterator type and array/slice iteration. |
| `std.container` | Re-exports the available container modules. |
| `std.container.array`, `list`, `pair`, `set`, `stack`, `queue` | Fixed array, dynamic list, pair, set, stack, and queue. |
| `std.container.map` | Helpers for the built-in hashmap: `set`, `get`, `contains`, `remove`, `size`, and iteration. |
| `std.option`, `std.result` | Tagged `Option<T>` and `Result<T>` values and helper functions. |
| `std.math` | Generic arithmetic helpers. |
| `std.fs`, `std.fs.file`, `std.fs.path` | Result-returning file/directory operations and path operations. The path module defines string `/` joining. |
| `std.low` | `std::asm` and typed `std::low::asm<T>` for inline Go. |

`std::format` and `std::println` replace each `{}` in order using Go's
`fmt.Sprint`; placeholders with no matching argument remain unchanged, and
extra arguments are ignored. `std::println` adds a newline.

Filesystem functions return `std::Result<T>` with `std::Ok<T>` or
`std::Err`. Filesystem implementation lives in Glang modules and uses inline
Go around Go's `os` and `filepath` APIs.

## 8. Inline Go and interoperability

`std::asm("...")` emits its string-literal argument as Go statements in the
current function. `std::low::asm<T>("...")` emits a Go expression with result
type `T`. The source is copied into generated Go and is not typechecked by
Glang; Go reports syntax, name, or type errors.

The Go backend does not provide general native C or C++ ABI interoperability.
Compiler-specific hooks remain for core runtime operations such as slice
access/append, equality, maps, and panic/exit. Ordinary standard-library
functions are implemented as Glang source wherever practical.

## 9. Current limitations

- Arrow-style function type syntax is unsupported; use C-style function
  pointer declarators.
- Heterogeneous generic type packs and call-site argument spreading are
  unsupported; use `std::any ... args`.
- Range-based `for` requires `:`; `in` is not an alias.
- Inline Go is backend-specific and bypasses Glang type checking.
- General C/C++ FFI, the former C++ ownership/runtime library, and modules not
  present under `std/` are not part of the current Go backend API.
