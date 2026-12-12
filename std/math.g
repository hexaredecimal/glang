T abs<T>(T value) => if (value < 0) { yield -value; } else { yield value; };

T min<T>(T left, T right) =>
    if (left < right) { yield left; } else { yield right; };

T max<T>(T left, T right) =>
    if (left > right) { yield left; } else { yield right; };

T clamp<T>(T value, T lower, T upper) =>
    if (value < lower) { yield lower; }
    else if (value > upper) { yield upper; }
    else { yield value; };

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

