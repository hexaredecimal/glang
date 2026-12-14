import std.prelude;

/// Panic with `message`.
///
/// This compiler intrinsic terminates the program through the Go runtime.
[[extern]]
void __go_panic(std::string message);

/// Terminate the program with an error message.
void panic(std::string message) {
    __go_panic(message);
}

/// Panic with `message` in a context that requires a value of type `T`.
///
/// The return type lets this function be used in expressions such as switch
/// arms or fallback branches that must produce a `T`.
T panic_value<T>(std::string message) {
    __go_panic(message);
    T zero;
    return zero;
}

/// Mark a code path as unreachable, panicking with `message` if reached.
T unreachable<T>(std::string message) {
    __go_panic(message);
    T zero;
    return zero;
}
