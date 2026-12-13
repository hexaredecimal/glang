import std.prelude;

/// Low-level compiler and runtime access.
///
/// The functions in this module are implementation hooks for the standard
/// library and for the Go backend. Prefer higher-level APIs where possible.
struct std::low {}

/// Emit a raw Go statement.
///
/// `source` is inserted verbatim in the generated Go program. This is an
/// unsafe, backend-specific escape hatch intended for standard-library
/// implementation code.
void std::asm(std::string source);

/// Evaluate a raw Go expression and convert its result to `T`.
///
/// `source` is emitted verbatim in the generated Go program. This is an
/// unsafe, backend-specific escape hatch intended for standard-library
/// implementation code.
T std::low::asm<T>(std::string source);
