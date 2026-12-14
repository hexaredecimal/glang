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
/// one. The helpers below inspect, transform, and unwrap the contained value.
union std::Option<T> { std::None, std::Some<T> };

/// Convenience alias for `std::Option<T>`.
type Option<T> = std::Option<T>;

/// Construct an `Option` containing `value`.
std::Option<T> some<T>(T value) {
    std::Option<T> result = std::Some<T>{value: value};
    return result;
}

/// Construct an `Option` containing `value` under the `std` namespace.
std::Option<T> std::some<T>(T value) {
    std::Option<T> result = std::Some<T>{value: value};
    return result;
}

/// Construct an empty `Option` with element type `T`.
std::Option<T> none<T>() {
    std::Option<T> result = std::None{};
    return result;
}

/// Construct an empty `Option` with element type `T` under the `std` namespace.
std::Option<T> std::none<T>() {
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

/// Report whether `value` is `Some` and its inner value satisfies `predicate`.
bool is_some_and<T>(std::Option<T> value, bool (*predicate)(T)) =>
    switch (value) {
        case std::Some<T> inner -> predicate(inner.value)
        case std::None{} -> false
    };

/// Return the contained value, or panic when the option is `None`.
T unwrap<T>(std::Option<T> value) =>
    switch (value) {
        case std::Some<T> some_value -> some_value.value
        case std::None{} -> panic_value<T>("unwrap called on std::None")
    };

/// Alias for `unwrap(value)`.
T unwrap_option<T>(std::Option<T> value) => unwrap(value);

/// Return the contained value, or panic with `message` when the option is `None`.
T expect<T>(std::Option<T> value, std::string message) =>
    switch (value) {
        case std::Some<T> some_value -> some_value.value
        case std::None{} -> panic_value<T>(message)
    };

/// Return the contained value, or `fallback` when the option is `None`.
T unwrap_or<T>(std::Option<T> value, T fallback) =>
    switch (value) {
        case std::Some<T> inner -> inner.value
        case std::None{} -> fallback
    };

/// Return the contained value, or call `fallback` when the option is `None`.
///
/// The fallback function is invoked only for `None`.
T unwrap_or<T>(std::Option<T> value, T (*fallback)()) =>
    switch (value) {
        case std::Some<T> inner -> inner.value
        case std::None{} -> fallback()
    };

/// Return the contained value, or call `fallback` when the option is `None`.
T unwrap_or_else<T>(std::Option<T> value, T (*fallback)()) =>
    unwrap_or(value, fallback);

/// Return the contained value, or the zero value of `T` when `None`.
T unwrap_or_default<T>(std::Option<T> value) {
    T fallback;
    return unwrap_or(value, fallback);
}

/// Return `"none"` for `None`, or panic when the option is `Some`.
std::string unwrap_error<T>(std::Option<T> value) =>
    switch (value) {
        case std::Some<T>{} -> panic_value<std::string>("Attempt to unwrap_error on std::Some")
        case std::None{} -> "none"
    };

/// Return `"none"` for `None`, or `fallback` for `Some`.
std::string unwrap_error<T>(std::Option<T> value, std::string fallback) =>
    switch (value) {
        case std::Some<T>{} -> fallback
        case std::None{} -> "none"
    };

/// Return `"none"` for `None`, or invoke `fallback` for `Some`.
std::string unwrap_error<T>(std::Option<T> value, std::string (*fallback)()) =>
    switch (value) {
        case std::Some<T>{} -> fallback()
        case std::None{} -> "none"
    };

/// Transform `Some(v)` into `Some(fn(v))`, leaving `None` unchanged.
std::Option<U> map<T, U>(std::Option<T> value, U (*fn)(T)) {
    if (is_some(value)) {
        return some(fn(unwrap(value)));
    }
    return none<U>();
}

/// Apply `fn` to the contained value if present, or return `fallback`.
U map_or<T, U>(std::Option<T> value, U fallback, U (*fn)(T)) =>
    switch (value) {
        case std::Some<T> inner -> fn(inner.value)
        case std::None{} -> fallback
    };

/// Apply `fn` to the contained value if present, or call `fallback_fn`.
U map_or_else<T, U>(std::Option<T> value, U (*fallback_fn)(), U (*fn)(T)) =>
    switch (value) {
        case std::Some<T> inner -> fn(inner.value)
        case std::None{} -> fallback_fn()
    };

/// Chain an option-returning operation onto a present value.
std::Option<U> and_then<T, U>(std::Option<T> value, std::Option<U> (*fn)(T)) {
    if (is_some(value)) {
        return fn(unwrap(value));
    }
    return none<U>();
}

/// Return `value` if it is `Some`, otherwise return `fallback`.
std::Option<T> or_else<T>(std::Option<T> value, std::Option<T> fallback) {
    if (is_some(value)) {
        return value;
    }
    return fallback;
}

/// Return `value` if it is `Some`, otherwise invoke `fallback`.
std::Option<T> or_else<T>(std::Option<T> value, std::Option<T> (*fallback)()) {
    if (is_some(value)) {
        return value;
    }
    return fallback();
}

/// Keep the value only when `predicate` returns true; otherwise return `None`.
std::Option<T> filter<T>(std::Option<T> value, bool (*predicate)(T)) {
    if (is_some(value)) {
        T inner = unwrap(value);
        if (predicate(inner)) {
            return some(inner);
        }
    }
    return none<T>();
}

/// Flatten `Option<Option<T>>` into `Option<T>`.
std::Option<T> flatten<T>(std::Option<std::Option<T>> value) {
    if (is_some(value)) {
        return unwrap(value);
    }
    return none<T>();
}

/// Report whether `value` is `Some` and equals `target`.
bool contains<T>(std::Option<T> value, T target) {
    if (is_some(value)) {
        return __go_equal(unwrap(value), target);
    }
    return false;
}

/// Combine two options into an option of a 2-tuple.
std::Option<(A, B)> zip_option<A, B>(std::Option<A> left, std::Option<B> right) {
    if (is_some(left) && is_some(right)) {
        return some((unwrap(left), unwrap(right)));
    }
    return none<(A, B)>();
}
