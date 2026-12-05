# ArcIR backend: missing features and implementation proposal

## Purpose and current boundary

Glang's `--arcir` backend lowers the type-checked, specialized Glang AST to
ArcIR text. ArcIR then verifies and optimizes the IR, inserts ARC operations,
and emits C11. The existing C++ backend remains the default. This document
records the current compatibility boundary and proposes the work needed for a
usable, broad Glang backend; it does not promise source-language semantic
changes.

The backend is intentionally strict: unsupported constructs should fail with
actionable diagnostics, never silently change ownership, numeric, or ABI
semantics. The positive integration fixture at
[tests/arcir_backend.g](../tests/arcir_backend.g) covers the current supported
subset; run it with [tests/run-arcir-backend.ps1](../tests/run-arcir-backend.ps1).

The selected [main.g](../main.g) example previously failed at `++i`:

```text
unary operator '++' has no ArcIR instruction
```

This was a lowering gap, not a Glang type-checking error. Prefix and postfix
numeric updates now share load-update-store lowering, and the selected example
emits ArcIR and runs through the C11 backend. Pointer updates remain rejected
until ArcIR defines typed pointer-offset semantics.

## 1. Builtin scalar types

Glang's type checker classifies the following as built-in scalar types. Its
integer ranks are currently 8/16/32/64 bits, with `size_t` ranked as 64 bits.
ArcIR's declared primitive type set is narrower: `bool`, `char`, `i32`, `i64`,
`usize`, and `f64` (plus `void`). The Glang emitter currently maps only a
subset of those Glang types.

| Glang type | Current ArcIR lowering | Gap / proposal |
| --- | --- | --- |
| `void` | Function return only. | Preserve this restriction; reject void values and operands consistently. |
| `bool` | `bool`; literals, logical operations, and comparisons work. | Add matrix tests for conversion and logical short-circuiting; do not make bool an integer implicitly. |
| `char` | `char`; a one-byte literal is emitted as a numeric constant. | Define signedness and C ABI representation. C's plain `char` signedness is implementation-defined; use an explicit signed/unsigned byte type if required. Test high-bit values and non-ASCII literals. |
| `uchar` | Rejected by the ArcIR type mapper. | Add an 8-bit unsigned IR type and zero-extension/conversion rules. |
| `short` | Rejected. | Add a 16-bit signed IR type and conversion rules. |
| `ushort` | Rejected. | Add a 16-bit unsigned IR type and conversion rules. |
| `int` | Maps to `i32`. | Supported baseline; test complete arithmetic, casts, constants, and ABI boundaries. |
| `uint` | Rejected. | Add a 32-bit unsigned IR type and unsigned comparison/division/remainder semantics. |
| `long` | Rejected. | Define its source and target width first. The type checker ranks it as 64-bit, but host C++ `long` is not 64-bit on every supported platform. |
| `ulong` | Rejected. | Define width and unsigned behavior, then add a matching IR type. |
| `size_t` | Maps to `usize`. | The type checker currently ranks it as 64-bit while ArcIR spells it as target C `size_t`. Specify 32-bit-target behavior, conversions, and C ABI compatibility. |
| `float` | Rejected. | Add `f32`, including literal parsing, rounding, arithmetic, comparisons, casts, and C ABI lowering. |
| `double` | Maps to `f64`. | Supported baseline; add operation, literal-edge, and ABI tests. |

`auto` is inferred by Glang and is not a runtime primitive. Pointer, array,
aggregate, and generic types are covered separately below.

### Required scalar type contract

Before expanding the mapper, define one target-aware type table shared by
type-checking, ArcIR lowering, ArcIR verification, C11 generation, and C ABI
declarations. It must state:

* Width, signedness, alignment, and C representation for every scalar.
* Whether legacy names (`short`, `int`, `long`, `size_t`) are fixed-width
  language types or target-C aliases. Do not equate `long` with `i64` without
  resolving Windows and other target ABI differences.
* Integer promotion and usual arithmetic conversion rules, including mixed
  signed/unsigned expressions and narrow integer operands.
* Truth conversion for the Glang logical operators. The type checker permits
  numeric and pointer operands to `&&`/`||`, while ArcIR conditional branches
  require `bool`; lowering must normalize operands without losing
  short-circuiting.
* Truncation, sign extension, zero extension, float conversion, and overflow
  behavior for every explicit and implicit conversion.
* Whether signed overflow wraps, traps, or is undefined; division by zero and
  signed-minimum divided by `-1`; shift counts and signed right shift; NaN,
  infinities, and signed zero.
* Target data layout and calling convention, including `usize`, enum
  representation, `char`, and aggregate alignment.

The C11 backend must not accidentally rely on C undefined behavior to provide
Glang arithmetic semantics. If Glang wants wrapping arithmetic, the ArcIR C
emitter must implement it explicitly or use operations with defined behavior.

## 2. Operators and updates

### Existing lowering

The current Glang emitter maps these binary operators to existing ArcIR
instructions:

| Glang operator | ArcIR instruction | Status |
| --- | --- | --- |
| `+`, `-`, `*`, `/`, `%` | `add`, `sub`, `mul`, `div`, `mod` | Emitted; currently useful only where both operand and result types are accepted by ArcIR. `%` is integer-only in Glang. |
| `&`, `|`, `^`, `<<`, `>>` | `band`, `bor`, `bxor`, `shl`, `shr` | Emitted; narrow and unsigned operand types need primitive support and semantic tests. |
| `==`, `!=`, `<`, `<=`, `>`, `>=` | `eq`, `ne`, `lt`, `le`, `gt`, `ge` | Emitted; pointer, enum, unsigned, float, and aggregate cases need an explicit legality matrix. |
| `&&`, `||` | `and`, `or` plus generated branches | Short-circuit CFG lowering exists; verify side effects and nested control flow. |
| unary `-`, `+`, `!`, `~` | `neg`, `copy`, `not`, `bnot` | Emitted for mapped types; type-specific legality and boundary behavior need tests. |
| dereference `*p` | `load` (or `box_get`) | Supported for accepted pointer/box types. |
| address-of `&local` | Existing local slot | Restricted to mutable local variables/parameters; address-of globals, fields, array elements, and computed lvalues is incomplete or rejected. |
| postfix `x++`, `x--` | Load, add/subtract one, store | Partial lowering exists. It is not a dedicated ArcIR opcode; valid type/lvalue coverage and exactly-once evaluation need tests. |

ArcIR has no dedicated increment/decrement opcodes today. Adding those opcodes
is optional; the urgent requirement is correct source-language lowering.

### Missing or incomplete updates

| Feature | Current situation | Required behavior |
| --- | --- | --- |
| Prefix `++x`, `--x` | Numeric updates use the shared lvalue-update path and return the new value. | Extend tests across supported numeric types and lvalues; pointer updates await pointer-offset semantics. |
| Postfix `x++`, `x--` | Numeric updates use the shared lvalue-update path and return the old value. | Extend tests across supported numeric types and lvalues; pointer updates await pointer-offset semantics. |
| Pointer `p++`, `p--` | Glang type checking permits pointer increment/decrement, but ArcIR arithmetic is not a defined pointer-offset operation. | Add typed pointer-offset operations or lower to one. Scale by pointee size, define valid bounds/one-past behavior, and handle incomplete/void pointees explicitly. |
| Pointer difference | Glang can type pointer subtraction as `long`; ArcIR has no documented pointer-difference contract. | Define same-array constraints, result width/signedness, and an IR operation with target-aware element stride. |
| Compound assignments (`+=`, `-=`, `*=`, `/=`, `%=`, `&=`, `|=`, `^=`, `<<=`, `>>=`) | Supported lvalues are prepared once before load/operator/store, including cached array bases and indexes. | Expand type/operator coverage while preserving exactly-once lvalue evaluation, expression results, and source sequencing. |
| Prefix/postfix custom operators | Resolved overloads are lowered as direct calls when a concrete target exists. | Test overload selection, return-value semantics, and unsupported targets; retain ordinary Glang overload diagnostics. |
| Logical assignment and other future compound forms | No complete lowering contract. | Add only if Glang defines their evaluation and short-circuit semantics. |

The shared lvalue-update helper is implemented for locals, globals,
dereferences, array elements, struct/union fields, and boxed values where the
corresponding ArcIR write operation is valid. Compound assignments and
prefix/postfix updates use this path so an index expression or computed
receiver is not re-evaluated. Continue extending its tests as scalar and
addressable-place support grows.

### Operator coverage still to establish

Emitting an opcode is not sufficient evidence of semantic support. Add a
type/operator matrix that tests valid and invalid combinations after type
checking, after ArcIR parsing/verification, and at runtime. It must cover:

* Every arithmetic and comparison operation for every supported integer and
  floating type, including signed/unsigned combinations and narrow promotions.
* Integer-only remainder, bitwise operations, and shifts; invalid float/bool
  combinations must be rejected.
* Pointer equality/ordering, pointer-plus-integer, pointer-minus-integer, and
  pointer difference as distinct cases.
* Bool logical operations with side-effecting right operands to verify
  short-circuit behavior, plus numeric/pointer truth conversion where Glang
  accepts it.
* Compound operators and prefix/postfix updates on all supported lvalues,
  including nested indexing and field access.
* Constant folding and optimization preserving the same overflow, shift,
  comparison, and floating-point semantics as unoptimized output.

## 3. Literals, casts, and layout queries

Current literal lowering supports booleans, one-byte chars, strings as
`ptr const char`, integer constants parsed through signed `stoll`, and
double-precision constants parsed through `strtod`. Consequences and work:

* Unsigned constants above the signed 64-bit range cannot be represented by
  the current parser path. Add width-aware parsing that accepts the complete
  range of each target type and diagnoses overflow at the literal.
* Honor integer suffixes, bases, separators, and target type context without
  converting through a narrower host type.
* `float` literals and `f`-suffix behavior need an `f32` representation and
  correctly rounded conversion. Preserve `double` precision for `f64`.
* Character literals are limited to one byte. Decide whether Glang `char`
  means a byte or a Unicode scalar; document encoding and validate escapes.
* Numeric casts need explicit sign/zero extension, truncation, float rounding,
  and float-to-integer range behavior. The current ArcIR language lists only a
  subset of numeric casts.
* `sizeof` is rejected because ArcIR has no target-layout query. Add target
  layout metadata/querying or define it as a compile-time operation over a
  frozen target layout. Do not substitute the host compiler's size.
* `nullptr` is supported only when an expected representable pointer/box type
  is available. Expand tests for qualified pointers and external ABI use.

## 4. Types, aggregates, memory, and ownership

| Feature | Current boundary | Proposal |
| --- | --- | --- |
| Fixed local arrays | Array literals, fixed allocation, indexing, and indexed assignment have a supported path. They are stack-backed pointers with no bounds checks. | Preserve the no-escape rule. Add tests for lifetime, bounds policy, element types, and nested use. |
| Array escape/storage | ArcIR rejects stack-array escapes through return, global, pointer slots, aggregate fields, boxes, closures, casts, and extern/closure calls. | Keep these diagnostics until a separately allocated/owned array type exists. |
| Slices and runtime-sized arrays | Rejected; ArcIR has no pointer-plus-length Glang slice ABI. | Define a common `{ptr, length}` representation, ownership/lifetime rules, and bounds policy before lowering. |
| Maps and dynamic containers | Hash maps are rejected; Glang containers rely on generic/stdlib behavior. | Lower through ordinary Glang implementations or add a specified container ABI. Do not map all maps to an untyped C pointer. |
| Tuples and structural bindings | Tuple values and structural bindings are rejected. | Add tuple layout/extraction and ownership rules, then lower destructuring consistently. |
| Structs | Value structs and field access/update have a basic supported path. Generic types require concrete specialization. | Specify target layout, field ordering/alignment, nested ownership, and C ABI compatibility. Test recursive and generic aggregates. |
| Unions | Basic untagged value initialization/access is supported; empty-union default initialization is rejected. ArcIR tagged unions currently have no matching Glang declaration lowering. | Specify active-member rules and C layout for untagged unions. If Glang gains tagged sums, map tags and variant-specific ARC destruction explicitly; do not conflate them with C untagged unions. |
| Enums | Named enumerators and switch patterns have a basic path; Glang's current enum AST carries names but no explicit discriminant values. | Specify width, signedness, invalid-value behavior, and C ABI representation. If explicit discriminants are added to Glang, preserve them through AST, ArcIR, and C generation. Exhaustive switches also need a defined invalid-discriminant path rather than silently selecting an arbitrary arm. |
| Generic declarations | The type checker supplies concrete specializations; unspecialized generic declarations/functions are rejected. | Ensure every reachable specialization is emitted once, including recursive/mutually recursive cases, and produce a precise missing-specialization diagnostic. |
| `Box<T>` | A subset maps to ArcIR `box T`: value construction/from, null, copy, dereference, and mutation. ArcIR `box T` is a shared mutable cell, not a general `shared_ptr<T>` owner. | Keep custom deleters/adoption, array boxes, and use counts unsupported until ownership contracts match. Avoid name-based equivalence between the C++ and ArcIR representations. |
| Classes / `ref` / `weak` | Glang class lowering, inheritance, virtual dispatch, weak references, and upgrade are not implemented, despite ArcIR having related instructions. | Map only after Glang object layout, construction/destruction, inheritance, and weak-upgrade semantics are aligned with ArcIR. |
| Closures | Closure expressions and captured environments are rejected. | Specify environment layout, capture ownership, escaping rules, and closure call ABI. Test capture copy/move and ARC cleanup. |
| Function pointers | Function-pointer and callable types are rejected by the ArcIR type mapper. | Define direct function-pointer ABI separately from closure/fat-pointer ABI, especially for C callbacks. |

## 5. Functions, globals, statements, and interoperability

### Functions and C boundary

Direct calls and specialized ordinary functions have a basic path. Extern
functions require `[[extern, c_abi]]`; C++-only linkage, templates, overloaded
symbols, and header inclusion do not become C ABI declarations automatically.
Further work:

* Define C promotions and variadic-call rules, including allowed aggregate,
  pointer, float, and integer arguments. Variadic C declarations are not the
  same as variadic Glang function definitions.
* Test link names, symbol collisions, overload resolution, calling convention,
  and target type layout.
* Add an explicit C shim workflow for C++ libraries. Keep C++ integration on
  the existing backend unless a deliberate ABI bridge is supplied.
* Test recursion, forward declarations, overloads, static methods, and all
  return types, including `void`.

### Globals and declarations

Uninitialized globals can be represented. Initialized globals are rejected
because ArcIR has no initializer syntax; static globals and static locals are
also rejected. Non-declaration top-level statements have no module lowering.

Proposal: add a generated module initialization function with a documented
once-only execution order, failure behavior, and cross-module dependency
ordering. Retain zero-initialized globals as the simple baseline. Do not
silently reorder side-effecting initializers.

### Statements and control flow

`if`, switch expressions, `while`, `do-while`, `for`, `break`, and `continue`
have lowering paths. Direct `yield` in block/switch expressions has been
covered by a regression fixture. Remaining work includes:

* Cleanup on every exit edge for `defer`, including return, break, continue,
  switch fallthrough, and nested scope exits.
* Range-for only works when Glang has lowered it to an ArcIR-compatible loop;
  iterator/range protocols are not independently represented.
* Structural bindings are rejected. Complex nested yield/control-flow
  combinations need test coverage.
* Ensure CFG generation handles early returns, unreachable blocks, nested
  loops, and ARC ownership consistently.

### Other explicit limitations

* Raw-pointer `->` field access is rejected; pointer loads/stores are limited
  to supported typed operations.
* Address-of is limited to mutable local storage; aggregate/index lvalues need
  a general addressable-place representation.
* Tuple-pack argument expansion is rejected.
* Unknown indirect call targets and closure calls are rejected.
* Empty unions/enums cannot be default-initialized in all cases.
* Unsupported declaration, expression, and statement kinds must have
  dedicated diagnostics rather than a generic fallback.

## 6. Recommended implementation sequence

### Phase 0: unblock ordinary Glang code

1. Add prefix `++`/`--` using the shared lvalue-update helper; verify that
   `main.g` lowers. Add postfix old-value and prefix new-value tests.
2. Audit compound assignments and make lvalue evaluation exactly once.
3. Add a checked operator/type dispatch table so the emitter and ArcIR verifier
   agree on valid operand/result types.
4. Add diagnostics that identify unsupported operand type and operator, not
   merely the missing ArcIR instruction.

### Phase 1: complete scalar primitives and operations

1. Agree on a target-aware scalar ABI and canonical widths.
2. Extend ArcIR types, parser, verifier, optimizer, textual printer, C11
   emitter, and docs for missing integer widths/signs and `f32`.
3. Complete constants, casts, promotions, comparisons, arithmetic, shifts,
   bitwise and unary operations for each supported primitive.
4. Implement pointer offset/difference semantics separately from integer
   arithmetic; add prefix/postfix pointer updates only after that contract.
5. Add cross-target ABI tests and optimized/unoptimized differential tests.

### Phase 2: complete common source constructs

Add target-aware `sizeof`; globals/module initialization; addressable-place
lowering; array/slice representation; tuple/destructuring; range-for and defer
cleanup; then validate aggregate layout and C ABI.

### Phase 3: ownership-rich and interoperability features

Align `Box<T>` APIs, classes, virtual methods, weak references, closures, and
function pointers with ArcIR ownership and ABI rules. Add C++ shim generation
only as an explicit layer. These features should not be enabled by superficial
syntax-to-opcode mappings.

## 7. Acceptance criteria

The backend should not be described as supporting a feature until all of these
hold:

1. Glang type checking accepts the source and ArcIR lowering emits typed IR.
2. ArcIR parsing and verification accept the IR with optimization both enabled
   and disabled.
3. The generated C compiles as C11, not as C++, for each supported target.
4. Runtime tests verify exact values, side-effect order, return values, memory
   behavior, and ARC leak freedom.
5. A negative case reports the expected source-located diagnostic.
6. Existing C++ backend behavior remains unchanged.

For scalar support specifically, each builtin type must compile in declarations,
parameters, returns, local/global storage, literals, casts, and C ABI
signatures. Each legal operator/type pair must have positive and boundary
tests; each illegal pair must be rejected. Increment/decrement tests must
cover prefix and postfix on locals, globals, dereferences, fields, and indexes,
prove exactly-once evaluation, and verify pointer stride rules separately.

## Current supported-path integration test

The existing positive integration fixture exercises primitive values, basic
arithmetic, direct calls, `if`/switch expressions, loops, prefix/postfix
updates, exactly-once indexed compound assignment, structs, untagged unions,
enums, fixed local arrays, raw pointers, C ABI calls, uninitialized globals,
and the shared mutable `Box<T>` subset. Run
[tests/run-arcir-backend.ps1](../tests/run-arcir-backend.ps1); pass `-Glang`,
`-Arcir`, or `-Gcc` to select different tool locations. It is a smoke test for
the supported subset, not evidence that every Glang feature is implemented.
