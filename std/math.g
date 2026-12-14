import std.prelude;
import std.result;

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

/// Return the square root of `x` in IEEE-754 double precision.
double std::math::fsqrt(double x) {
    if (std::math::is_nan(x) || x < 0.0) {
        return std::math::nan();
    }
    if (x == 0.0 || std::math::is_inf(x, 1)) {
        return x;
    }
    double y = x;
    int exp2 = 0;
    while (y >= 2.0) {
        y = y * 0.25;
        exp2 += 1;
    }
    while (y < 0.5) {
        y = y * 4.0;
        exp2 -= 1;
    }
    double g = 0.5 * (1.0 + y);
    for (int i = 0; i < 8; i += 1) {
        g = 0.5 * (g + y / g);
    }
    while (exp2 > 0) {
        g = g * 2.0;
        exp2 -= 1;
    }
    while (exp2 < 0) {
        g = g * 0.5;
        exp2 += 1;
    }
    return g;
}

/// Checked square root returning `Err` for negative or NaN inputs.
std::Result<double> std::math::checked_sqrt(double x) {
    if (std::math::is_nan(x)) {
        return err<double>("math::checked_sqrt: input is NaN");
    }
    if (x < 0.0) {
        return err<double>("math::checked_sqrt: negative input");
    }
    return ok(std::math::fsqrt(x));
}

/// Return the cube root of `x`.
double std::math::cbrt(double x) {
    if (!std::math::is_finite(x) || x == 0.0) {
        return x;
    }
    bool neg = x < 0.0;
    double ax = if (neg) { yield -x; } else { yield x; };
    double y = ax;
    int exp3 = 0;
    while (y >= 8.0) {
        y = y * 0.125;
        exp3 += 1;
    }
    while (y < 1.0) {
        y = y * 8.0;
        exp3 -= 1;
    }
    double g = 1.0 + (y - 1.0) / 3.0;
    for (int i = 0; i < 10; i += 1) {
        g = (2.0 * g + y / (g * g)) / 3.0;
    }
    while (exp3 > 0) {
        g = g * 2.0;
        exp3 -= 1;
    }
    while (exp3 < 0) {
        g = g * 0.5;
        exp3 += 1;
    }
    if (neg) {
        return -g;
    }
    return g;
}

/// Return `sqrt(p*p + q*q)` without undue overflow or underflow.
double std::math::hypot(double p, double q) {
    if (std::math::is_inf(p, 0) || std::math::is_inf(q, 0)) {
        return std::math::inf(1);
    }
    if (std::math::is_nan(p) || std::math::is_nan(q)) {
        return std::math::nan();
    }
    double ap = abs(p);
    double aq = abs(q);
    if (ap < aq) {
        double tmp = ap;
        ap = aq;
        aq = tmp;
    }
    if (ap == 0.0) {
        return 0.0;
    }
    double r = aq / ap;
    return ap * std::math::fsqrt(1.0 + r * r);
}

/// Return `e^x`, the base-e exponential of `x`.
double std::math::exp(double x) {
    if (std::math::is_nan(x)) {
        return x;
    }
    if (x > 709.782712893384) {
        return std::math::inf(1);
    }
    if (x < -745.1332191019412) {
        return 0.0;
    }
    double ln2_hi = 0.6931471803691238;
    double ln2_lo = 0.00000000019082149292705877;
    double k_real = std::math::round(x / std::math::ln2());
    int k = k_real as int;
    double r = (x - k_real * ln2_hi) - k_real * ln2_lo;

    // Degree-12 Taylor polynomial on |r| <= ln(2)/2 (~0.3466) gives full IEEE-754 precision.
    double term = 1.0;
    double sum = 1.0;
    for (int i = 1; i <= 14; i += 1) {
        term = term * r / (i as double);
        sum = sum + term;
    }
    while (k > 0) {
        sum = sum * 2.0;
        k -= 1;
    }
    while (k < 0) {
        sum = sum * 0.5;
        k += 1;
    }
    return sum;
}

/// Return `2^x`.
double std::math::exp2(double x) =>
    std::math::exp(x * std::math::ln2());

/// Return `e^x - 1`, accurate near zero.
double std::math::expm1(double x) {
    if (abs(x) < 0.00001) {
        return x + 0.5 * x * x + (x * x * x) / 6.0;
    }
    return std::math::exp(x) - 1.0;
}

/// Return the natural logarithm `ln(x)`.
double std::math::log(double x) {
    if (std::math::is_nan(x) || x < 0.0) {
        return std::math::nan();
    }
    if (x == 0.0) {
        return std::math::inf(-1);
    }
    if (std::math::is_inf(x, 1)) {
        return x;
    }
    double m = x;
    int k = 0;
    double sqrt2 = std::math::sqrt2();
    double inv_sqrt2 = 0.7071067811865475;
    while (m >= sqrt2) {
        m = m * 0.5;
        k += 1;
    }
    while (m < inv_sqrt2) {
        m = m * 2.0;
        k -= 1;
    }
    // Artanh series: ln(m) = 2 * (u + u^3/3 + u^5/5 + ...), u = (m-1)/(m+1), |u| <= 0.1716
    double u = (m - 1.0) / (m + 1.0);
    double u2 = u * u;
    double term = u;
    double sum = u;
    for (int i = 3; i <= 21; i += 2) {
        term = term * u2;
        sum = sum + term / (i as double);
    }
    return 2.0 * sum + (k as double) * std::math::ln2();
}

/// Checked natural logarithm returning `Err` for `x <= 0` or `NaN`.
std::Result<double> std::math::checked_log(double x) {
    if (std::math::is_nan(x)) {
        return err<double>("math::checked_log: input is NaN");
    }
    if (x <= 0.0) {
        return err<double>("math::checked_log: input must be positive");
    }
    return ok(std::math::log(x));
}

/// Return `ln(1 + x)`, accurate near zero.
double std::math::log1p(double x) {
    if (abs(x) < 0.0001) {
        double x2 = x * x;
        return x - 0.5 * x2 + (x2 * x) / 3.0 - (x2 * x2) / 4.0 + (x2 * x2 * x) / 5.0;
    }
    return std::math::log(1.0 + x);
}

/// Return the base-2 logarithm of `x`.
double std::math::log2(double x) =>
    std::math::log(x) / std::math::ln2();

/// Return the base-10 logarithm of `x`.
double std::math::log10(double x) =>
    std::math::log(x) / std::math::ln10();

/// Return `base^exponent` for floating-point values.
double std::math::fpow(double base, double exponent) {
    if (exponent == 0.0) {
        return 1.0;
    }
    if (base == 1.0) {
        return 1.0;
    }
    if (std::math::is_nan(base) || std::math::is_nan(exponent)) {
        return std::math::nan();
    }
    if (base == 0.0) {
        if (exponent < 0.0) {
            return std::math::inf(1);
        }
        return 0.0;
    }
    if (base < 0.0) {
        double tr = std::math::trunc(exponent);
        if (tr != exponent) {
            return std::math::nan();
        }
        double mag = std::math::exp(exponent * std::math::log(-base));
        if (std::math::fmod(abs(tr), 2.0) == 1.0) {
            return -mag;
        }
        return mag;
    }
    return std::math::exp(exponent * std::math::log(base));
}

double sin_poly(double x) {
    double x2 = x * x;
    return x * (1.0 - x2 * (0.16666666666666666 - x2 * (0.008333333333333333 - x2 * (0.0001984126984126984 - x2 * (0.0000027557319223985893 - x2 * 0.00000002505210838544172)))));
}

double cos_poly(double x) {
    double x2 = x * x;
    return 1.0 - x2 * (0.5 - x2 * (0.041666666666666664 - x2 * (0.001388888888888889 - x2 * (0.0000248015873015873 - x2 * (0.0000002755731922398589 - x2 * 0.00000000208767569878681)))));
}

(int, double) trig_reduce(double x) {
    double pi_over_2 = 1.5707963267948966;
    double qf = std::math::round(x / pi_over_2);
    int q = (qf as long % (4 as long)) as int;
    if (q < 0) {
        q += 4;
    }
    double p1 = 1.5707963109016418;
    double p2 = 0.000000015893254773528196;
    double p3 = 0.00000000000000006123233995736766;
    double r = ((x - qf * p1) - qf * p2) - qf * p3;
    return (q, r);
}

/// Return both `sin(x)` and `cos(x)` (`x` in radians).
(double, double) std::math::sincos(double x) {
    if (!std::math::is_finite(x)) {
        double n = std::math::nan();
        return (n, n);
    }
    if (x == 0.0) {
        return (x, 1.0);
    }
    auto red = trig_reduce(x);
    int q = red.0;
    double r = red.1;
    double s = sin_poly(r);
    double c = cos_poly(r);
    if (q == 0) {
        return (s, c);
    }
    if (q == 1) {
        return (c, -s);
    }
    if (q == 2) {
        return (-s, -c);
    }
    return (-c, s);
}

/// Return the sine of the radian argument `x`.
double std::math::sin(double x) =>
    std::math::sincos(x).0;

/// Return the cosine of the radian argument `x`.
double std::math::cos(double x) =>
    std::math::sincos(x).1;

/// Return the tangent of the radian argument `x`.
double std::math::tan(double x) {
    auto sc = std::math::sincos(x);
    return sc.0 / sc.1;
}

/// Return the arctangent of `x`, in radians (`[-pi/2, pi/2]`).
double std::math::atan(double x) {
    if (std::math::is_nan(x)) {
        return x;
    }
    double pi_over_2 = 1.5707963267948966;
    if (std::math::is_inf(x, 1)) {
        return pi_over_2;
    }
    if (std::math::is_inf(x, -1)) {
        return -pi_over_2;
    }
    bool neg = x < 0.0;
    double ax = if (neg) { yield -x; } else { yield x; };
    double y = 0.0;
    // Range-reduce to [0, 0.2679...] using atan(x) = pi/6 + atan((x*sqrt(3)-1)/(x+sqrt(3)))
    bool big = false;
    double z = ax;
    if (z > 1.0) {
        z = 1.0 / z;
        big = true;
    }
    bool mid = false;
    double tan_pi_12 = 0.2679491924311227;
    if (z > tan_pi_12) {
        double sqrt3 = 1.7320508075688772;
        z = (z * sqrt3 - 1.0) / (z + sqrt3);
        mid = true;
    }
    double z2 = z * z;
    double term = z;
    double sum = z;
    for (int i = 3; i <= 19; i += 2) {
        term = -term * z2;
        sum = sum + term / (i as double);
    }
    y = sum;
    if (mid) {
        y = y + 0.5235987755982989; // pi / 6
    }
    if (big) {
        y = pi_over_2 - y;
    }
    if (neg) {
        return -y;
    }
    return y;
}

/// Return the arc tangent of `y / x`, using the signs to determine the quadrant.
double std::math::atan2(double y, double x) {
    if (std::math::is_nan(y) || std::math::is_nan(x)) {
        return std::math::nan();
    }
    double pi = std::math::pi();
    double pi_over_2 = 1.5707963267948966;
    if (x > 0.0) {
        return std::math::atan(y / x);
    }
    if (x < 0.0) {
        if (y >= 0.0) {
            return std::math::atan(y / x) + pi;
        }
        return std::math::atan(y / x) - pi;
    }
    if (y > 0.0) {
        return pi_over_2;
    }
    if (y < 0.0) {
        return -pi_over_2;
    }
    return 0.0;
}

/// Return the arcsine of `x` in radians (`[-pi/2, pi/2]`).
double std::math::asin(double x) {
    if (std::math::is_nan(x) || x < -1.0 || x > 1.0) {
        return std::math::nan();
    }
    if (x == 1.0) {
        return 1.5707963267948966;
    }
    if (x == -1.0) {
        return -1.5707963267948966;
    }
    return std::math::atan(x / std::math::fsqrt(1.0 - x * x));
}

/// Return the arccosine of `x` in radians (`[0, pi]`).
double std::math::acos(double x) {
    if (std::math::is_nan(x) || x < -1.0 || x > 1.0) {
        return std::math::nan();
    }
    return 1.5707963267948966 - std::math::asin(x);
}

/// Return the hyperbolic sine of `x`.
double std::math::sinh(double x) {
    if (abs(x) < 0.0001) {
        return x + (x * x * x) / 6.0;
    }
    return 0.5 * (std::math::exp(x) - std::math::exp(-x));
}

/// Return the hyperbolic cosine of `x`.
double std::math::cosh(double x) =>
    0.5 * (std::math::exp(x) + std::math::exp(-x));

/// Return the hyperbolic tangent of `x`.
double std::math::tanh(double x) {
    if (x > 20.0) {
        return 1.0;
    }
    if (x < -20.0) {
        return -1.0;
    }
    double e2 = std::math::exp(2.0 * x);
    return (e2 - 1.0) / (e2 + 1.0);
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
