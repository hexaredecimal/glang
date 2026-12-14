import std.prelude;
import std.result;
import std.math.generic;
import std.math.constants;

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
