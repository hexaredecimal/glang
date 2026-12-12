import std.prelude;
import std.string;
import std.panic;

struct std::Ok<T> {
    T value;
}

struct std::Err {
    std::string message;
}

union std::Result<T> { std::Ok<T>, std::Err };

type Result<T> = std::Result<T>;

std::Result<T> std::ok<T>(T value) {
    std::Result<T> result = std::Ok<T>{value: value};
    return result;
}

std::Result<T> std::err<T>(std::string message) {
    std::Result<T> result = std::Err{message: message};
    return result;
}

bool is_ok<T>(std::Result<T> value) =>
    switch (value) {
        case std::Ok<T>{} -> true
        case std::Err{} -> false
    };

bool is_error<T>(std::Result<T> value) => !is_ok(value);

T unwrap<T>(std::Result<T> value) {
    return switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err failure -> panic_value<T>(failure.message)
    };
}

T unwrap_or<T>(std::Result<T> value, T fallback) {
    return switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err{} -> fallback
    };
}

T unwrap_or<T>(std::Result<T> value, T (*fallback)()) {
    return switch (value) {
        case std::Ok<T> success -> success.value
        case std::Err{} -> fallback()
    };
}

std::string unwrap_error<T>(std::Result<T> value) {
    return switch (value) {
        case std::Ok<T> success -> panic_value<T>("Attempt to unwrap std::Ok")
        case std::Err failure -> failure.message
    };
}

std::string unwrap_error<T>(std::Result<T> value, std::string fallback) {
    return switch (value) {
        case std::Ok<T> -> fallback
        case std::Err failure -> failure.message
    };
}

std::string unwrap_error<T>(std::Result<T> value, std::string (*fallback)()) {
    return switch (value) {
        case std::Ok<T> -> fallback
        case std::Err failure -> failure.message
    };
}

