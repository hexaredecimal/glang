# Glang Language Specification

**Status:** Implementation specification aligned with the `master` compiler sources (`src/`), standard library (`std/`), and test suite (`tests/`).  
**Backend:** Generated C++26 (`g++ -std=c++26 -Wno-write-strings -Wno-attributes -fpermissive`).  
**Conformance note:** Glang is an experimental systems/application language compiling via C++. This specification documents implemented behavior on `master`, distinguishes compiler-enforced guarantees from C++-inherited behavior, and explicitly calls out known compiler quirks and drifted standard-library/test items in Section 9.

---

## 1. Translation, Compilation, and Module Model

### 1.1 Pipeline
Each compilation runs in four stages:
1. **Lexing (`Lexer`)**: Tokenizes source text into tokens with source locations (`filename`, `line`, `column`) and collects doc comments.
2. **Parsing (`Parser`)**: Builds an AST for imports, declarations, top-level statements, and type expressions.
3. **Type Checking & Module Loading (`TypeChecker`)**: Recursively resolves `import`ed `.g` files, checks declarations and statements, specializes generics, resolves overloads/operators/UFCS, and collects `[[attribute]]` metadata.
4. **C++ Code Generation (`CppCodeGen`) & Native Linking (`gcli`)**: Emits a single C++26 translation unit (with runtime helper templates for `defer`, `std::map` hashing/equality, `Ref<T>`/`Weak<T>`, const generics, and reflection data) and invokes `g++` unless `--cpp` is passed.

### 1.2 Modules and Imports
Imports use dotted module paths mapped to filesystem paths relative to the entry file directory, the current working directory, and the repository `std/` tree (for example, `std.fs.read` resolves to `std/fs/read.g`, and `std.string` resolves to `std/string.g`).

- **Whole-module import**: `import std.io.print;`
- **Selective import**: `import std.io.print: print, println;`
- **Comma-separated import list**: `import std.io.print: println, std.result;`

Rules:
- Circular imports are guarded against re-inclusion.
- Selective imports restrict ordinary named symbols brought into the importer's scope, **except** operator declarations: `[prefix_operator]`, `[infix_operator]`, `[postfix_operator]`, `[assign_operator]`, and `[index_operator]` declarations are imported wholesale and transitively across re-exports because operator tokens cannot appear in selective import lists.
- Declarations marked `private` (attribute `[private]`) are restricted to their defining module.
- Imports do not install external native libraries or discover C/C++ header include directories automatically; use `[[cpp_include("...")]]` for headers and `-I` / `-L` / `-l` flags on `gcli build`.

---

## 2. Lexical Specification

### 2.1 Identifiers, Whitespace, and Comments
- **Identifiers**: Begin with an ASCII letter (`a`–`z`, `A`–`Z`) or `_`, followed by ASCII letters, digits (`0`–`9`), or `_`.
- **Whitespace**: Space, tab, `\r`, `\n` are insignificant except as token separators and in two parser disambiguations (postfix `(` / `[` after `=>` bodies, and struct/array literal context).
- **Comments**:
  - `// ...` single-line comment
  - `/* ... */` block comment (supports nesting if tracked, or standard C-style delimiters)
  - `/// ...` documentation comments attached by tooling (`SymbolQuery` / `LSPServer`)

### 2.2 Literals
- **Integer literals**: Decimal (`42`, `1_000_000`), hexadecimal (`0xFF_FF`), binary (`0b1010_0101`), octal (`0o755`), with optional numeric underscores `_`.
- **Floating-point literals**: Decimal with fractional part and/or exponent (`3.14`, `1_000.5`, `1e-3`, `2.5e+4`).
- **String literals**: Double-quoted `"..."`. Supports C-style escapes (`\n`, `\t`, `\r`, `\\`, `\"`, `\0`, `\xNN`, octal escapes). Strings are byte strings; C APIs treat the first NUL byte as terminator.
- **Character literals**: Single-quoted `'a'`, `'\n'`, `'\0'`, `'\x1b'`, representing a single target `char` byte (not a Unicode scalar value).
- **Boolean & null literals**: `true`, `false`, `nullptr`.
- **User-defined literal suffixes**: An identifier immediately following an integer, float, string, or character literal (e.g., `500ms`, `3.5km`, `"hello"s`, `'A'c`) is parsed as a `LiteralSuffix` expression and resolved to a matching `[user_literal]` function.

### 2.3 Keywords
`import`, `struct`, `union`, `enum`, `type`, `const`, `static`, `auto`, `void`, `bool`, `char`, `uchar`, `short`, `ushort`, `int`, `uint`, `long`, `ulong`, `float`, `double`, `if`, `else`, `switch`, `case`, `default`, `yield`, `return`, `while`, `do`, `for`, `in`, `break`, `continue`, `defer`, `as`, `sizeof`, `true`, `false`, `nullptr`.

### 2.4 Operators, Delimiters, and `>>` / Quoted Tokens
- **Delimiters**: `( ) { } [ ] , ; : :: . .. ... -> =>`
- **Built-in operators**: `+ - * / % ++ -- == != < <= > >= && || ! ~ & | ^ << >> = += -= *= /= %= <<= >>= &= |= ^=`
- **Special operator tokens**: `|>` (pipeline), `??`, `%%`, `^^`, `<=>`, `?` (postfix), and arbitrary user-defined symbol operators.
- **Generic `>>` splitting**: When parsing nested generic type arguments such as `List<Ref<int>>`, the parser splits a `>>` token into two `>` tokens as needed.
- **Backtick-quoted operator names**: In operator *declarations*, symbol-named operators must be enclosed in backticks (e.g. `` `+` ``, `` `<=` ``, `` `|>` ``, `` `+=` ``, `` `[]` ``, `` `[]=` ``, `` `&[]` ``, `` `*` ``) to avoid ambiguity with return pointer `*` or generic `<...>` lists. At call/use sites, backticks are omitted (`a + b`, `a |> f`, `arr[0]`, `arr[0] = v`). Empty (```` `` ````), unterminated, or invalid quoted operator names are diagnosed by the lexer.

---

## 3. Concrete Grammar (EBNF)

The following grammar reflects `Parser.cpp` on `master`. Nonterminals omitted for brevity (`identifier`, `string_literal`, `char_literal`, `int_literal`, `float_literal`) correspond to lexer tokens.

```ebnf
program             = { import_stmt | declaration | top_level_stmt } ;

module_path         = identifier { "." identifier } ;
import_item         = module_path [ ":" identifier { "," identifier } ] ;
import_stmt         = "import" import_item { "," import_item } [ ";" ] ;

declaration         = { attribute }
                      ( struct_decl
                      | union_decl
                      | enum_decl
                      | type_alias
                      | function_decl
                      | operator_decl
                      | var_decl ) ;

attribute           = "[" attribute_list "]" | "[[" attribute_list "]]" ;
attribute_list      = attribute_arg { "," attribute_arg } ;
attribute_arg       = identifier [ "(" [ attr_value { "," attr_value } ] ")" ] ;
attr_value          = [ identifier ( ":" | "=" ) ] expression ;

qualified_name      = identifier { "::" identifier } ;
type_parameters     = "<" type_param { "," type_param } ">" ;
type_param          = "const" identifier ":" type
                    | identifier [ "..." ] ;

struct_decl         = "struct" qualified_name [ type_parameters ] "{"
                        { field_decl | type_alias }
                      "}" ;
union_decl          = "union" qualified_name [ type_parameters ] "{"
                        { field_decl }
                      "}" ;
enum_decl           = "enum" qualified_name "{"
                        { identifier [ "=" expression ] [ "," | ";" ] }
                      "}" ;
field_decl          = type identifier [ "=" expression ] ";" ;
type_alias          = "type" identifier [ type_parameters ] "=" type [ ";" ] ;

function_decl       = type qualified_name [ type_parameters ] "(" parameters ")"
                      ( block | "=>" expression [ ";" ] | ";" ) ;
operator_decl       = type ( identifier | quoted_operator ) [ type_parameters ]
                      "(" parameters ")" ( block | "=>" expression [ ";" ] | ";" ) ;

parameters          = [ parameter { "," parameter } ] ;
parameter           = type [ "..." ] [ identifier ]
                    | type "(*" [ identifier ] ")" "(" [ type { "," type } ] ")" ;

type                = fn_ptr_type
                    | closure_type
                    | named_or_compound_type ;

closure_type        = "(" [ type { "," type } ] ")" "->" type ;
fn_ptr_type         = [ "const" ] qualified_name [ type_arguments ]
                      { "*" } "(*" [ identifier ] ")" "(" [ type { "," type } ] ")" ;
named_or_compound_type
                    = [ "const" ] ( tuple_type | qualified_name [ type_arguments ] )
                      { "*" | "[]" | "[" ( expression | type ) "]" } ;
tuple_type          = "(" type { "," type } ")" ;
type_arguments      = "<" type_arg { "," type_arg } ">" ;
type_arg            = type | [ "-" ] int_literal | "true" | "false" | char_literal ;

top_level_stmt      = statement ;
block               = "{" { statement } "}" ;

statement           = block
                    | { attribute } var_decl
                    | { attribute } structural_binding
                    | type_alias
                    | "return" [ expression ] [ ";" ]
                    | "yield" expression [ ";" ]
                    | "if" "(" expression ")" statement [ "else" statement ]
                    | "while" "(" expression ")" statement
                    | "do" statement "while" "(" expression ")" [ ";" ]
                    | c_for_stmt
                    | range_for_stmt
                    | "break" [ ";" ]
                    | "continue" [ ";" ]
                    | "defer" statement
                    | expression [ ";" ] ;

var_decl            = [ "const" | "static" ] type identifier [ "=" expression ] ";" ;
structural_binding  = ( "auto" | type ) "(" identifier { "," identifier } ")" "=" expression ";" ;

c_for_stmt          = "for" "(" [ var_decl | expression ] ";" [ expression ] ";" [ expression ] ")" statement ;
range_for_stmt      = "for" "(" [ ( "auto" [ "&" | "*" ] | type ) ] identifier ( ":" | "in" ) expression ")" statement ;

expression          = assignment_expr | if_expr | switch_expr | block ;
assignment_expr     = pipeline_expr [ assign_op assignment_expr ] ;
assign_op           = "=" | "+=" | "-=" | "*=" | "/=" | "%=" | "<<=" | ">>=" | "&=" | "|=" | "^=" ;

pipeline_expr       = custom_infix_expr { "|>" custom_infix_expr } ;
custom_infix_expr   = logical_or_expr { custom_infix_op logical_or_expr } ;
logical_or_expr     = logical_and_expr { "||" logical_and_expr } ;
logical_and_expr    = bit_or_expr { "&&" bit_or_expr } ;
bit_or_expr         = bit_xor_expr { "|" bit_xor_expr } ;
bit_xor_expr        = bit_and_expr { "^" bit_and_expr } ;
bit_and_expr        = equality_expr { "&" equality_expr } ;
equality_expr       = relational_expr { ( "==" | "!=" ) relational_expr } ;
relational_expr     = shift_expr { ( "<" | "<=" | ">" | ">=" ) shift_expr } ;
shift_expr          = additive_expr { ( "<<" | ">>" ) additive_expr } ;
additive_expr       = mult_expr { ( "+" | "-" ) mult_expr } ;
mult_expr           = cast_expr { ( "*" | "/" | "%" ) cast_expr } ;
cast_expr           = unary_expr { "as" type } ;
unary_expr          = ( "+" | "-" | "!" | "~" | "&" | "*" | "++" | "--" | "sizeof" | custom_prefix_op ) unary_expr
                    | postfix_expr ;

postfix_expr        = primary_expr {
                        "(" [ call_arg { "," call_arg } ] ")" [ trailing_lambda ]
                      | trailing_lambda
                      | ( "." | "->" ) identifier
                      | "[" ( [ expression ] ( ".." | ":" ) [ expression ] | expression ) "]"
                      | "++" | "--" | custom_postfix_op
                    } ;
call_arg            = expression [ "..." ] ;

primary_expr        = literal [ identifier ]
                    | "(" [ expression { "," expression } ] ")" [ "->" ( block | expression ) ]
                    | "[" [ map_or_array_elements ] "]"
                    | "{" [ lambda_body ] "}"
                    | qualified_name [ type_arguments ] [ struct_literal ]
                    | "if" "(" expression ")" expression [ "else" expression ]
                    | "switch" "(" expression ")" "{" { "case" expression [ ".." expression ] "->" expression [ ";" ] } [ "default" "->" expression [ ";" ] ] "}" ;

struct_literal      = "{" [ struct_field_init { "," struct_field_init } ] "}" ;
struct_field_init   = [ identifier ":" ] expression ;
map_or_array_elements
                    = ":"                                                    (* empty map [:] *)
                    | expression ":" expression { "," expression ":" expression }
                    | expression { "," expression } ;
```

Notes on grammar disambiguation:
- **Type packs**: Inside `<...>`, `T...` declares a variadic type parameter pack (`Parser.cpp:744`). In parameter lists, `T... args` can denote either a pack parameter (when `T` is declared with `T...`) or a homogeneous variadic slice (`T... vals` packed into `T[]` / `std::vector<T>`, or `void*... args` for C variadic externs).
- **Shorthand `=>` postfix rule**: After `=>`, if `(` or `[` begins on a new line, postfix call/indexing stops (`m_stopPostfixAtNewline`), so `(int, int) next_fn()` or `[attr]` on the following line begins a new declaration.
- **Postfix `trailing_lambda`**: `fn(a) { ... }` appends a lambda as the final argument; `fn { x -> ... }` passes a lambda as the sole argument.

---

## 4. Types, Declarations, and Visibility

### 4.1 Primitive and Built-in Types
- **Primitives**: `void`, `bool`, `char`, `uchar`, `short`, `ushort`, `int`, `uint`, `long`, `ulong`, `float`, `double`. Representations and widths follow the target C++26 toolchain. `size_t` is provided via `std.types.size`.
- **`auto`**: Performs local variable type inference from a required initializer, or accepts `auto item : iterable` in range-`for` loops.
- **Core Ref & Weak types (`[[core]] Ref<T>`, `[[core]] Weak<T>`)**: Reference-counted nullable heap wrapper lowered to `std::shared_ptr<T>` and non-owning weak observer lowered to `std::weak_ptr<T>`. `Ref<T>` supports `Ref<T>::null()`, `Ref<T>::new()`, `Ref<T>::new(deleter)`, `Ref<T>::adopt(ptr, deleter)`, `Ref<T>::array(count)`, `Ref<T>::from(val)`, `Ref<T>::use_count(&r)`, `Ref<T>::is_null(&r)`, `Ref<T>::is_unique(&r)`, `Ref<T>::reset(&r)`, `Ref<T>::clone_value(r)`, `Ref<T>::downgrade(r)`, and free functions `to_ref`/`make_ref`/`ptr`/`use_count`/`downgrade`. `Weak<T>` supports `Weak<T>::null()`, `Weak<T>::new()`, `Weak<T>::from(r)`, `Weak<T>::lock(w)` (`lock(w)`), `Weak<T>::expired(w)`, `Weak<T>::use_count(w)`, and `Weak<T>::reset(&w)`.

### 4.2 Compound and Derived Types
- **Pointers (`T*`)**: Raw, unchecked pointers. Dereferenced with `*p`, addressed with `&x`. Indexing `p[i]` resolves through `std.index` (`[[index_operator]]` `` `&[]` ``).
- **Fixed-size arrays (`T[N]`)**: Lowered to native C++ arrays `T name[N]` (supporting integer or `const` generic dimensions `N`). `.length` yields compile-time `N`. Value assignment emits element-wise copy; indexing resolves through `std.index`; passing `T[N]` to `T*` or `T[]` (`Slice<T>`) follows array decay / slice conversion.
- **Generic fixed arrays (`Array<T, const ulong N>`)**: Standard library container in `std.container.array` wrapping `T[N]` with `.new()`, `.filled(v)`, `.len()`, `.data()`, `.fill(v)`, `.get(i)`, `.set(i, v)`, `.iter()`, and mutable/`const` `` `&[]` `` indexing.
- **Runtime-sized local arrays (`T[expr]`)**: Lowered to local storage wrapped as `Slice<T>`. Do not return slices backed by local runtime arrays.
- **Slices (`T[]` / `Slice<T>`)**: Implemented in `std.container.slice` (re-exported via `std.prelude`) as `struct Slice<T> { T* data; int length; }`; `T[]` is syntax sugar for `Slice<T>`. Sub-slicing expressions (`s[a..b]`, `s[a:b]`, `s[..b]`, `s[a..]`, `s[..]`) construct `Slice<T>` values, and indexing resolves via `[[index_operator]]` `` `&[]` ``. `Slice<T>` also defines `==` and `!=` infix operators and decays/converts to `T*`.
- **Hash maps (`Value[Key]`)**: Lowered to `std::unordered_map` with Glang recursive equality and hashing helpers (`std::string` hash/eq for `const char*`, field-wise for structs, byte-representation for unions, element-wise for `Slice<T>`). Empty map literal is `[:]`. Indexing `m[k]` reads without inserting and returns `(Value, bool)`; assignment `m[k] = v` inserts or updates; `&m[k]` yields `Value*` (inserting default if absent). Map and tuple indexing remain compiler built-ins.
- **Tuples (`(T1, T2, ...)`)**: Fixed-length heterogeneous product types (`()` is the empty tuple). Fields are accessed positionally as `.0`, `.1`, etc., or destructured with structural binding.
- **Structs (`struct Name`)**: Named product types with fields (optional default initializers) and associated type aliases (`type Alias = Type;`). Missing fields in `Name{...}` literals are value-initialized. Supports both positional `Name{a, b}` and named `Name{x: a, y: b}` initializers. Pointer fields initialized with `nullptr` remain null pointers directly. Structs may declare explicit lifecycle and value-semantics hooks via associated methods: `[[destructor]] void Name::fn(Name* self)`, `[[copy_constructor]] void Name::fn(Name* self, const Name* other)`, `[[move_constructor]] void Name::fn(Name* self, Name* other)`, `[[eq]] bool Name::fn(const Name* self, const Name* other)`, and `[[hash]] size_t Name::fn(const Name* self)`.
- **Unions (`union Name`)**: Untagged C-style overlaid fields. Trivial unions remain C++ aggregates supporting designated initializers; unions containing non-trivial C++ members (e.g., `Ref<T>`) emit default trivial construction/destruction so enclosing structs can construct/destroy active variants explicitly via `Ref<T>::placement_init`, `Ref<T>::placement_move`, and `Ref<T>::destroy_at`. No active-variant tag is tracked by the compiler; union equality/hashing operates on object bytes.
- **Enums (`enum Name`)**: Scoped named constants accessed as `Name::Member` (with optional integer enumerator values).

### 4.3 Callable and Function Types
Glang provides two distinct callable type syntaxes:
1. **Closure / general callable type**: `(T1, T2) -> R` — lowered to `std::function<R(T1, T2)>`; accepts capturing lambdas, non-capturing lambdas, and function names.
2. **C function pointer type**: `R (*name)(T1, T2)` or `R (*)(T1, T2)` — lowered to a native C++ function pointer when used in `c_abi` contexts, aliases (`type CCallback = void (*)(int);`), struct fields, or casts.

### 4.4 Type Aliases and Visibility
- Top-level `type Alias<...> = Target;` and struct-scoped `type Alias = Target;` (accessed as `Owner::Alias`) are transparent to type checking and canonicalized before C++ generic emission.
- `const` defines constant bindings/qualifiers; `static` defines static duration bindings.
- `[private]` restricts declaration visibility to the module where it is defined.

### 4.5 Generics, Const Literal Generics, and Variadic Packs
- Explicit generics use `<T, U>` or const literal parameters `<T, const Type N>` on structs, unions, functions, methods, and type aliases. Literal arguments accept signed/unsigned integers (including `-N`), `true`/`false`, and character literals. Static array arguments (`int[N]`) deduce `const N`.
- **Implicit single-letter generics**: If a signature uses an undeclared single uppercase ASCII letter (e.g., `T`, `U`, `K`, `V`), the type checker automatically binds it as an implicit generic type parameter. Explicit `<T>` is preferred for clarity.
- **Type packs (`<T...>`, `T... args`)**: A type parameter written `T...` captures zero or more heterogeneous trailing argument types as a `std::tuple` pack. Forwarding `args...` expands the pack directly to a callee expecting a pack without re-wrapping.
- **Homogeneous variadics (`T... vals`)**: Without `T...` in `<...>`, trailing arguments of type `T` are packed into a `T[]` (`Slice<T>`).
- **Monomorphization**: Concrete specializations are instantiated on demand per binding set. Mutual and pointer-indirected recursive generics (e.g., `Node<T>*`, `Ref<Node<T>>`, `Weak<Node<T>>`) are supported; unbounded expansion with growing type arguments is diagnosed.

---

## 5. Statements, Scopes, and Control Flow

### 5.1 Bindings and Structural Destructuring
- `Type name = expr;` or `auto name = expr;` (`auto` requires an initializer).
- Structural binding: `auto (a, b) = expr;` (or typed `(T1, T2)` / aggregate types) destructures tuples, structs/unions positionally, fixed arrays (binding count must equal array length), and slices (assumes runtime length is sufficient).

### 5.2 Loops and Range-Based `for` Protocol
- `while (cond) stmt` and `do stmt while (cond);`
- **C-style `for`**: `for (init; cond; step) stmt`
- **Range-based `for`**: `for (item : xs)`, `for (auto item : xs)`, `for (Type item : xs)`, or `for (item in xs)` (`auto&` / `auto*` tokens are accepted by the parser and treated as `auto`).
  - **Over tuples / `<T...>` type packs**: Statically unrolled at compile time across indices `0..N-1` using `std::get<i>(...)`, allowing `item` to take a different concrete type on each iteration.
  - **Over iterators and iterables**: If the target expression already has a `.has_next()` method, it is iterated directly (`while (it.has_next()) { auto item = it.next(); ... }`). Otherwise, the compiler calls `.iter()` on the collection and consumes the returned iterator via `has_next()` and `next()`.
- `break` and `continue` apply to the innermost enclosing loop.

### 5.3 `if`, `switch`, and Block Expressions
- **`if`**: Usable as statement or expression (`if (cond) { yield a; } else { yield b; }`). An `if` expression without `else` defaults to a zero/default-initialized value if the condition is false.
- **`switch`**: Expression (also usable in statement position) matching `case val -> expr` and inclusive numeric ranges `case lo..hi -> expr`, with optional `default -> expr`. Arms may be blocks using `yield`. If no arm matches and no `default` is present, the generated helper throws `std::logic_error`.

### 5.4 `defer` and Top-Level Execution
- `defer stmt;` registers an RAII scope guard executing `stmt` when the enclosing C++ block exits (including early `return` or exceptions), in LIFO order.
- Top-level statements outside functions are permitted in entry files and lowered into `main`. `main` may be declared `void main()` or `int main()` (with block or `=>` body); a bare `return;` in `void main()` emits `return 0;`.

---

## 6. Expressions, Precedence, Operators, and Lambdas

### 6.1 Precedence (Lowest to Highest)
1. **Assignment** (right-associative): `=`, `+=`, `-=`, `*=`, `/=`, `%=`, `<<=`, `>>=`, `&=`, `|=`, `^=`
2. **Pipeline**: `|>` (`lhs |> f(a)` lowers syntactically at parse time to `f(lhs, a)`; `lhs |> f` resolves through `[infix_operator]` `` `|>` ``)
3. **Custom infix operators** (left-associative): Any declared `[infix_operator]` identifier or symbol (e.g. `to`, `combine`, `??`, `%%`, `<=>`)
4. **Logical OR**: `||`
5. **Logical AND**: `&&`
6. **Bitwise OR / XOR / AND**: `|`, `^`, `&`
7. **Equality**: `==`, `!=`
8. **Relational**: `<`, `<=`, `>`, `>=`
9. **Shift**: `<<`, `>>`
10. **Additive**: `+`, `-`
11. **Multiplicative**: `*`, `/`, `%`
12. **Cast (`as`) and Unary**: `expr as Type`, `+`, `-`, `!`, `~`, `&`, `*`, `++`, `--`, `sizeof`, `[prefix_operator]` symbols
13. **Postfix**: calls `(...)`, trailing lambdas, `.member`, `->member`, `[idx]`, slices `[a..b]`/`[a:b]`, `++`, `--`, `[postfix_operator]` symbols

Because custom infix operators sit **below `||`** and **above assignment**, parenthesize mixed expressions such as `(a ?? b) != 0` or `(1 to 2) == p`.

### 6.2 Custom Operators and `[no_custom_operators]`
- Declared with `[infix_operator]` (arity 2), `[prefix_operator]` (arity 1), `[postfix_operator]` (arity 1), `[assign_operator]` (arity 2), or `[index_operator]`.
- `[assign_operator]` accepts symbol names `` `=` ``, `` `+=` ``, `` `-=` ``, `` `*=` ``, `` `/=` ``, `` `%=` ``, `` `<<=` ``, `` `>>=` ``, `` `&=` ``, `` `|=` ``, and `` `^=` `` taking `(Target* lhs, Rhs rhs)`.
- `[index_operator]` accepts `` `[]` `` (arity 2, value read), `` `[]=` `` (arity 3, index assignment), and `` `&[]` `` (arity 2 returning `Elem*` or `const Elem*` for addressable read/write/compound-assign/`&x[i]`). Compound assignments on indexed expressions (`x[i] += v`) also work through `` `[]` `` + `` `[]=` `` when `` `&[]` `` is absent. General built-in pointer/array/string indexing was removed from the compiler in favor of `std.index`, `std.container.array`, `std.container.list`, `std.container.slice`, and `std.string.string`.
- Symbol-named operators must be backtick-quoted in their declaration: ``bool `<`(A a, A b)``. Identifier-named operators remain unquoted: `Pair<A, B> to<A, B>(A a, B b)`.
- Overloading built-in symbols (`+`, `<`, `==`, `%`, assignments, indexing) is tried before built-in operators, **except** null-literal pointer comparisons (`ptr == nullptr` / `ptr != nullptr`), which always use built-in pointer comparison.
- Annotating a function `[no_custom_operators]` disables custom operator lookup inside its body (propagated to generic instantiations).

### 6.3 Member Access, UFCS, and Static Dispatch
- `.member` and `->member` both auto-dereference raw pointers (`T*`) and `Ref<T>` values. Accessing a field or method on `char*` / `uchar*` slices/pointers also participates in UFCS resolution.
- **UFCS**: `x.foo(y)` tries struct field/method `Owner::foo(&x, y)` (taking `&x` automatically for pointer `self` parameters when `x` is addressable) and free functions `foo(x, y)`.
- **Static methods**: `Type::method(args)` dispatches to `Type`-scoped functions, including concrete generic types (`List<int>::new()`, `Array<int, 4>::filled(1)`).

### 6.4 Lambdas and Closures
Supported lambda forms:
- **Braced typed/untyped**: `{ int x -> x + 1; }`, `{ x -> x * 2; }`, `{ -> 42; }`
- **Arrow form**: `(int x) -> x + 1`, `(a, b) -> a + b`, `() -> 42`, `(a, b) -> { return a + b; }`
- **Trailing closure**: `xs.map() { x -> x * 2 }` or `run { -> println("hi"); }`

### 6.5 User-Defined Literals (`[user_literal]`)
A single-argument conversion function marked `[user_literal]` intercepts literals bearing a matching identifier suffix:
```glang
[[user_literal]]
Duration ms(long value) => Duration{millis: value};
// Usage: auto d = 250ms;
```
Works on integer, float, string, and character literals. **Note:** Although `userLiteral` is accepted as an attribute token by the lexer/built-in list, only the snake_case spelling `user_literal` passes the current compiler check (see Section 9.1).

---

## 7. Custom Attributes and Compile-Time Reflection

### 7.1 Defining and Applying Custom Attributes
A user-defined attribute schema is declared by marking a non-generic `struct` with `[[attribute]]`:
```glang
[[attribute]]
struct Route {
    HttpMethod method;
    const char* path;
    bool auth = true;
}
```
Compiler rules enforced by `TypeChecker`:
- Target must be a `struct` (not `union`, `enum`, or `type` alias) with **no generic type parameters**.
- Cannot shadow built-in attribute names (`attribute`, `extern`, `c_abi`, `core`, `private`, `user_literal`, `userLiteral`, `no_custom_operators`, `infix_operator`, `prefix_operator`, `postfix_operator`, `assign_operator`, `index_operator`, `destructor`, `copy_constructor`, `move_constructor`, `eq`, `hash`, `cpp_include`, `link_name`).
- Recursive/cyclic attribute struct fields are rejected.
- Allowed field types: primitive scalar types (excluding `void` and `auto`), `const char*`, `enum` types, and other non-generic `[[attribute]]` structs.

Attributes may annotate top-level declarations (functions, structs, enums, globals) and local variable / structural binding declarations. Attribute arguments support positional and named (`field: value` or `field = value`) compile-time constant expressions (literals, unary `-/+/!`, enum members, and nested `[[attribute]]` struct literals). Schema lookup falls back case-insensitively and underscore-insensitively.

### 7.2 Reflection API (`std.reflect.attributes`)
Importing `std.reflect.attributes` exposes `__reflect_all_attributes()` wrapped in:
- `Reflect::get_attributes()` -> `List<Reflect::AttributeInfo>`
- `Reflect::get_attributes(Reflect::Attribute query)` -> filtered `List<Reflect::AttributeInfo>`
- `Reflect::AttributeInfo` fields: `name`, `target_name`, `is_function`, `function_ptr` (`void*`), `data` (`Reflect::Value`).
- `Reflect::Value` dynamically tags `Null`, `Bool`, `Int`, `Float`, `String`, and `Object` (`has`, `get`, `get_opt`, `keys`, `size`, `as_int_or`, `as_string_or`, etc.).

---

## 8. Memory Model, C/C++ Interop, and Standard Library Overview

### 8.1 Memory Management Options
1. **Stack / Value Types**: Structs, fixed arrays, `Array<T, const ulong N>`, `Path`, `StringBuilder`, `Rng`, `Vec2`/`Vec3`, `Rect`.
2. **Reference-Counted (`Ref<T>` & `Weak<T>`, `std.memory.rc`)**: Nullable `std::shared_ptr<T>` (`Ref<T>`) with optional custom deleters (`Ref<T>::new(deleter)`, `Ref<T>::adopt(ptr, deleter)`, `Ref<T>::array(n)`) paired with non-owning `Weak<T>` (`std::weak_ptr<T>`) offering `downgrade(r)`, `lock(w)`, `expired(w)`, `use_count(w)`, and `reset(&w)`.
3. **Explicit Manual Ownership (`std.memory.owned`)**: `Owned<T>` (`ptr`, `count`) released via `.release()`, `.take()`, or `std::memory::release(&owned)`.
4. **Raw Pointers & Slices (`T*`, `T[]` / `Slice<T>`)**: Zero runtime bounds checks; lifetime and bounds safety are programmer responsibilities.

### 8.2 C and C++ Interoperability
- `[[extern]]` declares external symbols; add `c_abi` (`[[extern, c_abi]]`) for `extern "C"` linkage.
- `[[cpp_include("header.hpp")]]` injects `#include "header.hpp"` into generated C++.
- `[[link_name("native_sym")]]` maps a Glang declaration (including namespaced names) to a specific native symbol name.
- Native C callbacks can be passed via `R (*)(Args)` function pointer types and `c_abi` wrappers.

### 8.3 Standard Library Modules (`std/`)
- **`std.prelude` & `std.index`**: Automatically imported indexing overloads (`[[index_operator]]` `` `&[]` `` for `T*` and `T[N]`), `Slice<T>`, and `Iterator<T>`.
- **`std.io.print`, `std.io.error`**: `print` / `println` (type-safe `<T...>` format strings + `String`/`const char*`/`T` overloads), `eprint`/`eprintln`, `printf`, `puts`.
- **`std.string` / `std.string.string` / `std.string.format`**: Union-backed SSO + Copy-On-Write `String` (`StringStorage` union overlaying `char[40]` and `Ref<char>` so `sizeof(String) == 48`; `SSO_CAPACITY = 39`, `+`, `==`, `!=`, `[i]` via `[]`/`[]=`, struct `[[destructor]]`/`[[copy_constructor]]`/`[[move_constructor]]`/`[[eq]]`/`[[hash]]` hooks, `format<T...>`, `StringIterator`), `StringBuilder` (fixed `char[2048]` buffer), `trim`, `split`/`SplitView`/`join`, `pad`, `replace`, `parse`, `search`, `count`.
- **`std.container`**: `Array<T, const ulong N>`, `Slice<T>` (`T[]`), `List<T>` (`Ref<T>`-backed dynamic array; copies share storage unless `.clone()` is called; indexed via `` `&[]` ``), `Set<T>`, `Stack<T>`, `Queue<T>`, `Pair<T, U>`, `BitSet`, `Heap<T>`.
- **`std.algo` & `std.iter`**: `Iterator<T>`, `range`, `zip`, `sort`, `search`, `aggregate`, and `std.algo.lazy.seq` (`Lazy<T>` pull-based pipelines: `map`, `filter`, `take`, `drop`, `flat_map`, `enumerate`, `fold`, `reduce`, `to_list`).
- **`std.option` & `std.result`**: `std::Option<T>` (`std::some`, `std::none`) and `Result<T>` (`std::ok`, `std::error`, `is_ok`, `is_error`, `?`, `??`, `unwrap`, `unwrap_or`, `unwrap_safe`).
- **`std.fs`**: `Path` (`/` and `+` operators, `char[1024]`), `std.fs.read`, `std.fs.write`.
- **`std.time`**: Proleptic Gregorian `Date`, millisecond-precision `TimeOfDay`, `DateTime`, signed `Duration`, and `Clock` (`DateTime::now`, `Date::today`, `Clock::epoch_seconds`); ISO 8601/RFC 3339 parsing and formatting, `strftime`-style `%` formatting, epoch conversions, calendar arithmetic, and fixed-offset helpers.
- **`std.encoding`, `std.hash`, `std.math`, `std.geom`, `std.reflect.attributes`, `std.cui`**: Hex/Base64, FNV-1a/djb2, C math + xorshift64 `Rng`, `Vec2`/`Vec3`/`Rect`, attribute reflection, and CUI 1.4.0 bindings.

---

## 9. Known Compiler Caveats, Quirks, and Drifted Tests

This section records verified discrepancies between the compiler, standard library, and test suite on `master`:

1. **Permissive `isAssignable` Type Checking (`TypeChecker.cpp`)**:
   - Any source type can assign to `void*` (not restricted to pointer types).
   - Any two pointer types (`T*` and `U*`) are mutually assignable without a cast.
   - Any array `T[N]` or slice `T[]` assigns to any pointer `U*` without verifying element-type compatibility.
   - `bool` is treated as an integer type, and numeric types convert mutually without explicit cast errors (deferring some incompatibilities to `g++`, which runs with `-fpermissive`).
2. **`[user_literal]` vs `[userLiteral]` Bug**: `isBuiltInAttributeName` accepts both `user_literal` and `userLiteral`, and error messages print `[userLiteral]`, yet `hasAttribute(..., "user_literal")` is the only spelling recognized during checking and overload selection.
3. **`std.result` Naming Drift in Older Tests**: `std/result.g` defines `is_ok` and `is_error` (not `is_err` or `isErr`). Tests `45`, `50`, `51`, `53`, `62`, and `76` (plus older `std.fs.read_to_string` return assumptions of `Result<Owned<char>>` vs current `Result<String>`) contain stale pre-refactor calls.
4. **Stale Import & Return Type in `std/`**:
   - `std/container/lazy.g` imports `std.container.sequence`, whereas the active lazy module on `master` is `std.algo.lazy.seq`.
   - `std/algo/range.g` (`to_reduced`) declares return type `List<T>` instead of `T`.
5. **Build Script & Repository Notes (`nob.cpp`)**: `tools/test-runner.cpp` is referenced by `nob.cpp` but absent from the repository; on POSIX, `nob.cpp` constructs `HOME + "./local/include"` instead of `"/.local/include"`.

---

## 10. Non-Guarantees Summary
Glang currently does **not** guarantee memory/lifetime safety for raw pointers or slices, automatic bounds checking, checked casts, tagged unions, exhaustive `switch` / `if`-expression checks, complete constraint-based generic inference, or a stable cross-module C++ ABI. Pair manual `Owned<T>` / raw allocations with explicit cleanup, validate `Result`/`Option` before unwrapping, and run generated binaries under the target toolchain.
