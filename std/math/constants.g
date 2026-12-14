import std.prelude;
import std.math.generic;

/// Mathematical constants and IEEE-754 double-precision functions modeled on Go's `math`.
struct std::math {}

/// Ratio of a circle's circumference to its diameter (`pi`).
double std::math::pi() => 3.14159265358979323846;

/// Full circle constant (`2 * pi`).
double std::math::tau() => 6.28318530717958647692;

/// Euler's number (`e`).
double std::math::e() => 2.71828182845904523536;

/// Golden ratio (`phi`).
double std::math::phi() => 1.61803398874989484820;

/// Square root of 2.
double std::math::sqrt2() => 1.41421356237309504880;

/// Natural logarithm of 2.
double std::math::ln2() => 0.69314718055994530942;

/// Natural logarithm of 10.
double std::math::ln10() => 2.30258509299404568402;

/// IEEE-754 "not-a-number" value.
double std::math::nan() {
    double z = 0.0;
    return z / z;
}

/// Return positive infinity if `sign >= 0`, or negative infinity if `sign < 0`.
double std::math::inf(int sign) {
    double z = 0.0;
    if (sign >= 0) {
        return 1.0 / z;
    }
    return -1.0 / z;
}

/// Report whether `x` is IEEE-754 NaN.
bool std::math::is_nan(double x) => x != x;

/// Report whether `x` is an infinity according to `sign` (`>0`: `+Inf`, `<0`: `-Inf`, `0`: either).
bool std::math::is_inf(double x, int sign) {
    double pinf = std::math::inf(1);
    double ninf = std::math::inf(-1);
    if (sign > 0) {
        return x == pinf;
    }
    if (sign < 0) {
        return x == ninf;
    }
    return x == pinf || x == ninf;
}

/// Report whether `x` is neither NaN nor infinite.
bool std::math::is_finite(double x) =>
    !std::math::is_nan(x) && !std::math::is_inf(x, 0);

/// Report whether `x` is negative (including `-0.0`).
bool std::math::signbit(double x) {
    if (x < 0.0) {
        return true;
    }
    if (x == 0.0) {
        return (1.0 / x) < 0.0;
    }
    return false;
}

/// Return a value with the magnitude of `f` and the sign of `sign`.
double std::math::copysign(double f, double sign) {
    double mag = f;
    if (mag < 0.0) {
        mag = -mag;
    }
    if (std::math::signbit(sign)) {
        return -mag;
    }
    return mag;
}

/// Return the integer value of `x`, truncated toward zero.
double std::math::trunc(double x) {
    if (!std::math::is_finite(x)) {
        return x;
    }
    double limit = 4503599627370496.0; // 2^52
    if (x >= limit || x <= -limit) {
        return x;
    }
    long n = x as long;
    double r = n as double;
    if (r == 0.0 && std::math::signbit(x)) {
        return -0.0;
    }
    return r;
}

/// Return the greatest integer value less than or equal to `x`.
double std::math::floor(double x) {
    if (!std::math::is_finite(x)) {
        return x;
    }
    double limit = 4503599627370496.0;
    if (x >= limit || x <= -limit) {
        return x;
    }
    double t = std::math::trunc(x);
    if (t > x) {
        return t - 1.0;
    }
    return t;
}

/// Return the least integer value greater than or equal to `x`.
double std::math::ceil(double x) {
    if (!std::math::is_finite(x)) {
        return x;
    }
    double limit = 4503599627370496.0;
    if (x >= limit || x <= -limit) {
        return x;
    }
    double t = std::math::trunc(x);
    if (t < x) {
        return t + 1.0;
    }
    return t;
}

/// Return the nearest integer, rounding half away from zero.
double std::math::round(double x) {
    if (!std::math::is_finite(x)) {
        return x;
    }
    double limit = 4503599627370496.0;
    if (x >= limit || x <= -limit) {
        return x;
    }
    if (x < 0.0) {
        return std::math::ceil(x - 0.5);
    }
    return std::math::floor(x + 0.5);
}

/// Return the nearest integer, rounding ties to even.
double std::math::round_to_even(double x) {
    if (!std::math::is_finite(x)) {
        return x;
    }
    double limit = 4503599627370496.0;
    if (x >= limit || x <= -limit) {
        return x;
    }
    double t = std::math::floor(x);
    double diff = x - t;
    if (diff > 0.5) {
        return t + 1.0;
    }
    if (diff < 0.5) {
        return t;
    }
    long ti = t as long;
    if ((ti % (2 as long)) == (0 as long)) {
        return t;
    }
    return t + 1.0;
}

/// Return integer and fractional floating-point numbers that sum to `f`.
(double, double) std::math::modf(double f) {
    if (!std::math::is_finite(f)) {
        if (std::math::is_nan(f)) {
            return (f, f);
        }
        return (f, std::math::nan());
    }
    double i = std::math::trunc(f);
    return (i, f - i);
}

/// Return the floating-point remainder of `x / y`.
double std::math::fmod(double x, double y) {
    if (y == 0.0 || std::math::is_nan(x) || std::math::is_nan(y) || std::math::is_inf(x, 0)) {
        return std::math::nan();
    }
    if (std::math::is_inf(y, 0)) {
        return x;
    }
    double q = std::math::trunc(x / y);
    return x - q * y;
}

/// Linearly interpolate between `a` and `b` by `t`.
double std::math::lerp(double a, double b, double t) =>
    a + (b - a) * t;

/// Convert `degrees` to radians.
double std::math::to_radians(double degrees) =>
    degrees * 0.017453292519943295;

/// Convert `radians` to degrees.
double std::math::to_degrees(double radians) =>
    radians * 57.29577951308232;

/// Report whether `a` and `b` are within `epsilon` of each other.
bool std::math::approx_eq(double a, double b, double epsilon) {
    if (std::math::is_nan(a) || std::math::is_nan(b)) {
        return false;
    }
    return abs(a - b) <= epsilon;
}
