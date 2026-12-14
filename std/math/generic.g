import std.prelude;

/// Return the absolute value of `value`.
///
/// For signed numeric types, negative values become positive.
T abs<T>(T value) => if (value < 0) { yield -value; } else { yield value; };

/// Return the smaller of `left` and `right`.
T min<T>(T left, T right) =>
    if (left < right) { yield left; } else { yield right; };

/// Return the larger of `left` and `right`.
T max<T>(T left, T right) =>
    if (left > right) { yield left; } else { yield right; };

/// Clamp `value` to the inclusive range [`lower`, `upper`].
///
/// Returns `lower` when `value` is too small and `upper` when it is too large.
T clamp<T>(T value, T lower, T upper) =>
    if (value < lower) { yield lower; }
    else if (value > upper) { yield upper; }
    else { yield value; };

/// Return the sign of `value` (`-1`, `0`, or `1`).
int sign<T>(T value) {
    if (value < 0) {
        return -1;
    }
    if (value > 0) {
        return 1;
    }
    return 0;
}

/// Approximate the square root of `value` using Newton's method.
///
/// Returns 0 for negative inputs and for zero.
T sqrt<T>(T value) {
    if (value <= 0) {
        return 0;
    }
    if (value == 1) {
        return 1;
    }
    T guess = value;
    if (value < 1) {
        guess = 1;
    }
    for (int i = 0; i < 48; i += 1) {
        guess = (guess + value / guess) / 2;
    }
    return guess;
}

/// Raise `base` to the non-negative integer `exponent`.
///
/// Returns 0 when `exponent` is negative.
T pow<T>(T base, int exponent) {
    if (exponent < 0) {
        return 0;
    }
    T result = 1;
    T cur = base;
    int e = exponent;
    while (e > 0) {
        if ((e & 1) == 1) {
            result = result * cur;
        }
        cur = cur * cur;
        e = e >> 1;
    }
    return result;
}

/// Compute the factorial `n!` for non-negative integer `n`.
///
/// Returns `1` for `n <= 1` and `0` for negative `n`.
T factorial<T>(T n) {
    if (n < 0) {
        return 0;
    }
    T result = 1;
    T i = 2;
    while (i <= n) {
        result = result * i;
        i += 1;
    }
    return result;
}

/// Compute the greatest common divisor of two integers using Euclid's algorithm.
T gcd<T>(T a, T b) {
    T x = abs(a);
    T y = abs(b);
    while (y != 0) {
        T t = x % y;
        x = y;
        y = t;
    }
    return x;
}

/// Compute the least common multiple of two integers.
T lcm<T>(T a, T b) {
    if (a == 0 || b == 0) {
        return 0;
    }
    return abs((a / gcd(a, b)) * b);
}
