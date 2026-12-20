import std.index;

/// Root namespace for the standard library.
struct std {}

/// The standard string type.
///
/// Strings are immutable UTF-8 byte sequences backed by the Go string type.
/// Unicode-aware helpers live in `std.string`.
struct std::string {}

/// A half-open integer range `[start, end)` produced by the `..` operator.
struct std::range {
    int start;
    int end;
}

bool is_inbounds(const std::range r, int v) {
    return !(v < r.start || v > r.end);
}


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
