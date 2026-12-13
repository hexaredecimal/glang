import std.prelude;

/// A type-erased value.
///
/// `std::any` is the element type behind variadic parameters and is used by
/// APIs such as `std::format` and `std::println` to accept values of any type.
struct std::any {}
