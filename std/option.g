import std.prelude;
import std.panic;

/// Tag type representing the absence of a value in an `Option`.
struct std::None {}

/// Tag type carrying a present value in an `Option`.
struct std::Some<T> {
    /// The present value.
    T value;
}

/// An optional value: either `Some<T>` or `None`.
///
/// Use `some` to construct a present value and `none` to construct an empty
/// one. The helpers below inspect and unwrap the contained value.
union std::Option<T> { std::None, std::Some<T> };

/// Construct an `Option` containing `value`.
std::Option<T> some<T>(T value) {
    std::Option<T> result = std::Some<T>{value: value};
    return result;
}

/// Construct an empty `Option` with element type `T`.
std::Option<T> none<T>() {
    std::Option<T> result = std::None{};
    return result;
}

/// Report whether `value` is `Some`.
bool is_some<T>(std::Option<T> value) =>
    switch (value) {
        case std::Some<T>{} -> true
        case std::None{} -> false
    };

/// Report whether `value` is `None`.
bool is_none<T>(std::Option<T> value) => !is_some(value);

/// Return the contained value, or panic when the option is `None`.
T unwrap<T>(std::Option<T> value) {
    return switch (value) {
        case std::Some<T> some_value -> some_value.value
        case std::None{} -> panic_value<T>("unwrap_option called on none")
    };
}

/// Return the contained value, or `fallback` when the option is `None`.
T unwrap_or<T>(std::Option<T> value, T fallback) {
    return switch (value) {
        case std::Some<T> success -> success.value
        case std::None{} -> fallback
    };
}

/// Return the contained value, or call `fallback` when the option is `None`.
///
/// The fallback function is invoked only for `None`.
T unwrap_or<T>(std::Option<T> value, T (*fallback)()) {
    return switch (value) {
        case std::Some<T> success -> success.value
        case std::None{} -> fallback()
    };
}

/// Return the error message for a `None`, or panic for `Some`.
std::string unwrap_error<T>(std::Option<T> value) {
    return switch (value) {
        case std::Some<T> success -> panic_value<T>("Attempt to unwrap std::Some")
        case std::None failure -> failure.message
    };
}

/// Return the error message for a `None`, or `fallback` for `Some`.
std::string unwrap_error<T>(std::Option<T> value, std::string fallback) {
    return switch (value) {
        case std::Some<T> -> fallback
        case std::None failure -> failure.message
    };
}

/// Return the error message for a `None`, or invoke `fallback` for `Some`.
std::string unwrap_error<T>(std::Option<T> value, std::string (*fallback)()) {
    return switch (value) {
        case std::Some<T> -> fallback
        case std::None failure -> failure.message
    };
}
