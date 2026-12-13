import std.prelude;
import std.string;
import std.panic;

/// Tag type representing a successful result carrying a value.
struct std::Ok<T> {
    /// The successful value.
    T value;
}

/// Tag type representing a failed result carrying an error message.
struct std::Err {
    /// Human-readable error message.
    std::string message;
}

/// A fallible value: either `Ok<T>` or `Err`.
///
/// Use `std::ok` and `std::err` to construct results. The helpers below
/// inspect, unwrap, and extract errors from the result.
union std::Result<T> { std::Ok<T>, std::Err };

/// Convenience alias for `std::Result<T>`.
type Result<T> = std::Result<T>;

/// Construct a successful `Result` containing `value`.
std::Result<T> std::ok<T>(T value) {
    std::Result<T> result = std::Ok<T>{value: value};
    return result;
}

/// Construct a failed `Result` carrying `message`.
std::Result<T> std::err<T>(std::string message) {
    std::Result<T> result = std::Err{message: message};
    return result;
}

/// Report whether `value` is `Ok`.
bool is_ok<T>(std::Result<T> value) =>
    switch (value) {
        case std::Ok<T>{} -> true
        case std::Err{} -> false
    };

/// Report whether `value` is `Err`.
bool is_error<T>(std::Result<T> value) => !is_ok(value);

/// Return the successful value, or panic with the error message.
T unwrap<T>(std::Result<T> value) {
    return switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err failure -> panic_value<T>(failure.message)
    };
}

/// Return the successful value, or `fallback` when the result is `Err`.
T unwrap_or<T>(std::Result<T> value, T fallback) {
    return switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err{} -> fallback
    };
}

/// Return the successful value, or call `fallback` when the result is `Err`.
///
/// The fallback function is invoked only for errors.
T unwrap_or<T>(std::Result<T> value, T (*fallback)()) {
    return switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err{} -> fallback()
    };
}

/// Return the error message, or panic when the result is `Ok`.
std::string unwrap_error<T>(std::Result<T> value) {
    return switch (value) {
        case std::Ok<T> success -> panic_value<T>("Attempt to unwrap std::Ok")
        case std::Err failure -> failure.message
    };
}

/// Return the error message for `Err`, or `fallback` for `Ok`.
std::string unwrap_error<T>(std::Result<T> value, std::string fallback) {
    return switch (value) {
        case std::Ok<T> -> fallback
        case std::Err failure -> failure.message
    };
}

/// Return the error message for `Err`, or invoke `fallback` for `Ok`.
std::string unwrap_error<T>(std::Result<T> value, std::string (*fallback)()) {
    return switch (value) {
        case std::Ok<T> -> fallback
        case std::Err failure -> failure.message
    };
}
