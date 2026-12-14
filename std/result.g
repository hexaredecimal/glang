import std.prelude;
import std.panic;
import std.option;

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
/// Use `ok` / `std::ok` and `err` / `std::err` to construct results. The
/// helpers below inspect, transform, unwrap, and propagate errors.
union std::Result<T> { std::Ok<T>, std::Err };

/// Convenience alias for `std::Result<T>`.
type Result<T> = std::Result<T>;

/// Construct a successful `Result` containing `value`.
std::Result<T> ok<T>(T value) {
    std::Result<T> result = std::Ok<T>{value: value};
    return result;
}

/// Construct a successful `Result` containing `value` under `std`.
std::Result<T> std::ok<T>(T value) {
    std::Result<T> result = std::Ok<T>{value: value};
    return result;
}

/// Construct a failed `Result` carrying `message`.
std::Result<T> err<T>(std::string message) {
    std::Result<T> result = std::Err{message: message};
    return result;
}

/// Construct a failed `Result` carrying `message` under `std`.
std::Result<T> std::error<T>(std::string message) {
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

/// Alias for `is_error(value)`.
bool is_err<T>(std::Result<T> value) => !is_ok(value);

/// Report whether `value` is `Ok` and its inner value satisfies `predicate`.
bool is_ok_and<T>(std::Result<T> value, bool (*predicate)(T)) =>
    switch (value) {
        case std::Ok<T> inner -> predicate(inner.value)
        case std::Err{} -> false
    };

/// Report whether `value` is `Err` and its error message satisfies `predicate`.
bool is_error_and<T>(std::Result<T> value, bool (*predicate)(std::string)) =>
    switch (value) {
        case std::Ok<T>{} -> false
        case std::Err failure -> predicate(failure.message)
    };

/// Alias for `is_error_and`.
bool is_err_and<T>(std::Result<T> value, bool (*predicate)(std::string)) =>
    is_error_and(value, predicate);

/// Return the successful value, or panic with the error message.
T unwrap<T>(std::Result<T> value) =>
    switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err failure -> panic_value<T>(failure.message)
    };

/// Return the successful value, or panic with `message` and the underlying error.
T expect<T>(std::Result<T> value, std::string message) =>
    switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err failure -> panic_value<T>(message)
    };

/// Return the successful value, or `fallback` when the result is `Err`.
T unwrap_or<T>(std::Result<T> value, T fallback) =>
    switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err{} -> fallback
    };

/// Return the successful value, or call `fallback` when the result is `Err`.
///
/// The fallback function is invoked only for errors.
T unwrap_or<T>(std::Result<T> value, T (*fallback)()) =>
    switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err{} -> fallback()
    };

/// Return the successful value, or compute a fallback from the error message.
T unwrap_or_else<T>(std::Result<T> value, T (*fallback)(std::string)) =>
    switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err failure -> fallback(failure.message)
    };

/// Return the successful value, or the zero value of `T` on `Err`.
T unwrap_or_default<T>(std::Result<T> value) {
    T fallback;
    return unwrap_or(value, fallback);
}

/// Return the error message, or panic when the result is `Ok`.
std::string unwrap_error<T>(std::Result<T> value) =>
    switch (value) {
        case std::Ok<T>{} -> panic_value<std::string>("Attempt to unwrap_error on std::Ok")
        case std::Err failure -> failure.message
    };

/// Alias for `unwrap_error(value)`.
std::string unwrap_err<T>(std::Result<T> value) => unwrap_error(value);

/// Return the error message for `Err`, or `fallback` for `Ok`.
std::string unwrap_error<T>(std::Result<T> value, std::string fallback) =>
    switch (value) {
        case std::Ok<T>{} -> fallback
        case std::Err failure -> failure.message
    };

/// Return the error message for `Err`, or invoke `fallback` for `Ok`.
std::string unwrap_error<T>(std::Result<T> value, std::string (*fallback)()) =>
    switch (value) {
        case std::Ok<T>{} -> fallback()
        case std::Err failure -> failure.message
    };

/// Convert a `Result<T>` into `Option<T>`, discarding any error message.
std::Option<T> ok_opt<T>(std::Result<T> value) {
    if (is_ok(value)) {
        return some(unwrap(value));
    }
    return none<T>();
}

/// Convert a `Result<T>` into `Option<std::string>` containing any error message.
std::Option<std::string> err_opt<T>(std::Result<T> value) {
    if (is_error(value)) {
        return some(unwrap_error(value));
    }
    return none<std::string>();
}

/// Convert an `Option<T>` into a `Result<T>`, using `message` when `None`.
std::Result<T> ok_or<T>(std::Option<T> value, std::string message) {
    if (is_some(value)) {
        return ok(unwrap(value));
    }
    return err<T>(message);
}

/// Convert an `Option<T>` into a `Result<T>`, lazily computing the error message.
std::Result<T> ok_or_else<T>(std::Option<T> value, std::string (*fn)()) {
    if (is_some(value)) {
        return ok(unwrap(value));
    }
    return err<T>(fn());
}

/// Transform `Ok(v)` into `Ok(fn(v))`, preserving any `Err`.
std::Result<U> map<T, U>(std::Result<T> value, U (*fn)(T)) {
    if (is_ok(value)) {
        return ok(fn(unwrap(value)));
    }
    return err<U>(unwrap_error(value));
}

/// Apply `fn` to the value on `Ok`, or return `fallback` on `Err`.
U map_or<T, U>(std::Result<T> value, U fallback, U (*fn)(T)) =>
    switch (value) {
        case std::Ok<T> success -> fn(success.value)
        case std::Err{} -> fallback
    };

/// Apply `fn` on `Ok`, or compute a fallback from the error message on `Err`.
U map_or_else<T, U>(std::Result<T> value, U (*fallback)(std::string), U (*fn)(T)) =>
    switch (value) {
        case std::Ok<T> success -> fn(success.value)
        case std::Err failure -> fallback(failure.message)
    };

/// Transform the error message of `Err`, leaving `Ok` unchanged.
std::Result<T> map_err<T>(std::Result<T> value, std::string (*fn)(std::string)) {
    if (is_ok(value)) {
        return value;
    }
    return err<T>(fn(unwrap_error(value)));
}

/// Chain a fallible operation onto an `Ok` result.
std::Result<U> and_then<T, U>(std::Result<T> value, std::Result<U> (*fn)(T)) {
    if (is_ok(value)) {
        return fn(unwrap(value));
    }
    return err<U>(unwrap_error(value));
}

/// Return `value` if it is `Ok`, otherwise return `fallback`.
std::Result<T> or_else<T>(std::Result<T> value, std::Result<T> fallback) {
    if (is_ok(value)) {
        return value;
    }
    return fallback;
}

/// Return `value` if it is `Ok`, otherwise invoke `fallback` with the error message.
std::Result<T> or_else<T>(std::Result<T> value, std::Result<T> (*fallback)(std::string)) {
    if (is_ok(value)) {
        return value;
    }
    return fallback(unwrap_error(value));
}

/// Flatten `Result<Result<T>>` into `Result<T>`.
std::Result<T> flatten<T>(std::Result<std::Result<T>> value) {
    if (is_ok(value)) {
        return unwrap(value);
    }
    return err<T>(unwrap_error(value));
}

/// Report whether `value` is `Ok` and equals `target`.
bool contains<T>(std::Result<T> value, T target) {
    if (is_ok(value)) {
        return __go_equal(unwrap(value), target);
    }
    return false;
}
