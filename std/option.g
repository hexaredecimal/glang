import std.prelude;
import std.panic;

struct std::None {}

struct std::Some<T> {
    T value;
}

union std::Option<T> { std::None, std::Some<T> };

std::Option<T> some<T>(T value) {
    std::Option<T> result = std::Some<T>{value: value};
    return result;
}

std::Option<T> none<T>() {
    std::Option<T> result = std::None{};
    return result;
}

bool is_some<T>(std::Option<T> value) =>
    switch (value) {
        case std::Some<T>{} -> true
        case std::None{} -> false
    };

bool is_none<T>(std::Option<T> value) => !is_some(value);

T unwrap<T>(std::Option<T> value) {
    return switch (value) {
        case std::Some<T> some_value -> some_value.value
        case std::None{} -> panic_value<T>("unwrap_option called on none")
    };
}

T unwrap_or<T>(std::Option<T> value, T fallback) {
    return switch (value) {
        case std::Some<T> success -> success.value
        case std::None{} -> fallback
    };
}

T unwrap_or<T>(std::Option<T> value, T (*fallback)()) {
    return switch (value) {
        case std::Some<T> success -> success.value
        case std::None{} -> fallback()
    };
}

std::string unwrap_error<T>(std::Option<T> value) {
    return switch (value) {
        case std::Some<T> success -> panic_value<T>("Attempt to unwrap std::Some")
        case std::None failure -> failure.message
    };
}

std::string unwrap_error<T>(std::Option<T> value, std::string fallback) {
    return switch (value) {
        case std::Some<T> -> fallback
        case std::None failure -> failure.message
    };
}

std::string unwrap_error<T>(std::Option<T> value, std::string (*fallback)()) {
    return switch (value) {
        case std::Some<T> -> fallback
        case std::None failure -> failure.message
    };
}



