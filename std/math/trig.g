import std.prelude;
import std.math.generic;
import std.math.constants;
import std.math.exp;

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
        y = y + 0.5235987755982989;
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
