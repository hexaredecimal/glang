import std.index;

/// Root namespace for the standard library.
struct std {}

/// The standard string type.
///
/// Strings are immutable UTF-8 byte sequences backed by the Go string type.
/// Unicode-aware helpers live in `std.string`.
struct std::string {}

/// Append a value to a slice and return the resulting slice.
///
/// This compiler intrinsic backs dynamic array growth.
[[extern]]
T[] __go_append<T>(T[] values, T value);

/// Return the number of elements in a slice.
///
/// This compiler intrinsic backs slice `.length` access.
[[extern]]
int __go_slice_len<T>(T[] values);

/// Compare two values for equality.
///
/// This compiler intrinsic backs deep equality checks in the Go backend.
[[extern]]
bool __go_equal<T>(T left, T right);

/// Exit the process with `code`.
///
/// This compiler intrinsic is used to terminate `main`.
[[extern]]
void __go_exit(int code);
