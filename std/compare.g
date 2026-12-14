import std.prelude;
import std.option;

/// Three-way ordering result modeled after Rust's `Ordering` and Go's `cmp.Compare`.
enum std::Ordering {
    Less,
    Equal,
    Greater
}

/// Compare two ordered values and return `-1`, `0`, or `1`.
int compare<T>(T left, T right) {
    if (left < right) {
        return -1;
    }
    if (left > right) {
        return 1;
    }
    return 0;
}

/// Compare two ordered values and return `std::Ordering`.
std::Ordering ordering<T>(T left, T right) {
    if (left < right) {
        return std::Ordering::Less;
    }
    if (left > right) {
        return std::Ordering::Greater;
    }
    return std::Ordering::Equal;
}

/// Return true if `left < right`.
bool less<T>(T left, T right) => left < right;

/// Return the first non-zero comparison result from two comparisons.
int compare_or(int primary, int secondary) {
    if (primary != 0) {
        return primary;
    }
    return secondary;
}

/// Return the smaller of two values according to `cmp`.
T min_by<T>(T left, T right, int (*cmp)(T, T)) {
    if (cmp(left, right) <= 0) {
        return left;
    }
    return right;
}

/// Return the larger of two values according to `cmp`.
T max_by<T>(T left, T right, int (*cmp)(T, T)) {
    if (cmp(left, right) >= 0) {
        return left;
    }
    return right;
}

/// Return the first non-empty option, or `right` when `left` is `None`.
std::Option<T> first_some<T>(std::Option<T> left, std::Option<T> right) {
    if (is_some(left)) {
        return left;
    }
    return right;
}
