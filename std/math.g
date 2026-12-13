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

/// Approximate the square root of `value` using Newton's method.
///
/// Returns 0 for negative inputs and for zero. The result converges over a
/// fixed number of iterations, so it is suitable for generic numeric types.
T sqrt<T>(T value) {
    if (value < 0) {
        return 0;
    }
    if (value == 0) {
        return 0;
    }
    T guess = value;
    for (int i = 0; i < 32; i += 1) {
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
    for (int i = 0; i < exponent; i += 1) {
        result *= base;
    }
    return result;
}
