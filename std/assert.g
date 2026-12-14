import std.prelude;
import std.panic;
import std.option;
import std.result;

/// Abort the program unless `condition` is true.
///
/// Panics with `"assertion failed"` when the condition is false.
void assert(bool condition) {
    if (!condition) {
        panic("assertion failed");
    }
}

/// Abort the program with `message` unless `condition` is true.
void assert(bool condition, std::string message) {
    if (!condition) {
        panic(message);
    }
}

/// Abort the program unless `left == right` using structural equality.
void assert_eq<T>(T left, T right) {
    if (!__go_equal(left, right)) {
        panic("assert_eq failed");
    }
}

/// Abort the program with `message` unless `left == right`.
void assert_eq<T>(T left, T right, std::string message) {
    if (!__go_equal(left, right)) {
        panic(message);
    }
}

/// Abort the program unless `left != right`.
void assert_ne<T>(T left, T right) {
    if (__go_equal(left, right)) {
        panic("assert_ne failed");
    }
}

/// Abort the program with `message` unless `left != right`.
void assert_ne<T>(T left, T right, std::string message) {
    if (__go_equal(left, right)) {
        panic(message);
    }
}

/// Abort the program unless `opt` is `Some`.
void assert_some<T>(std::Option<T> opt, std::string message) {
    if (is_none(opt)) {
        panic(message);
    }
}

/// Abort the program unless `res` is `Ok`.
void assert_ok<T>(std::Result<T> res, std::string message) {
    if (is_error(res)) {
        panic(message);
    }
}
