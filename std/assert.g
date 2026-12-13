import std.panic;
import std.string;

/// Abort the program unless `condition` is true.
///
/// Panics with the message `"assertion failed"` when the condition is false.
void assert(bool condition) {
    if (!condition) {
        panic("assertion failed");
    }
}

/// Abort the program with `message` unless `condition` is true.
///
/// Panics with the supplied message when the condition is false.
void assert(bool condition, std::string message) {
    if (!condition) {
        panic(message);
    }
}
