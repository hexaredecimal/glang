import std.prelude;
import std.result;
import std.container.list;
import std.binary;
import std.string;
import std.convert.prelude;
import std.convert.integers;

double pow10_pos(int exp) {
    double res = 1.0;
    double base = 10.0;
    int e = exp;
    while (e > 0) {
        if ((e & 1) == 1) {
            res = res * base;
        }
        base = base * base;
        e = e >> 1;
    }
    return res;
}

/// Parse a floating-point number (`double`) from `s`.
///
/// Supports signed decimals, scientific notation (`e`/`E`), `NaN`, and `Inf`/`Infinity`.
std::Result<double> std::convert::parse_double(std::string s) {
    if (s.length == 0) {
        return err<double>("convert::parse_double: empty string");
    }
    std::string lower = to_lower(trim(s));
    if (lower.length == 0) {
        return err<double>("convert::parse_double: empty string");
    }
    if (lower == "nan" || lower == "+nan" || lower == "-nan") {
        double z = 0.0;
        return ok(z / z);
    }
    if (lower == "inf" || lower == "+inf" || lower == "infinity" || lower == "+infinity") {
        double z = 0.0;
        return ok(1.0 / z);
    }
    if (lower == "-inf" || lower == "-infinity") {
        double z = 0.0;
        return ok(-1.0 / z);
    }

    int i = 0;
    bool neg = false;
    if (lower[0] == '-') {
        neg = true;
        i = 1;
    } else if (lower[0] == '+') {
        i = 1;
    }
    if (i >= lower.length) {
        return err<double>("convert::parse_double: invalid syntax");
    }

    double mantissa = 0.0;
    int frac_digits = 0;
    bool saw_digit = false;
    bool saw_dot = false;

    while (i < lower.length) {
        int ch = lower[i] as int;
        if (ch >= 48 && ch <= 57) {
            saw_digit = true;
            mantissa = mantissa * 10.0 + ((ch - 48) as double);
            if (saw_dot) {
                frac_digits += 1;
            }
            i += 1;
            continue;
        }
        if (ch == 46 && !saw_dot) {
            saw_dot = true;
            i += 1;
            continue;
        }
        if (ch == 95 && saw_digit && i + 1 < lower.length) {
            int next_c = lower[i + 1] as int;
            if (next_c >= 48 && next_c <= 57) {
                i += 1;
                continue;
            }
        }
        break;
    }

    if (!saw_digit) {
        return err<double>("convert::parse_double: invalid mantissa");
    }

    int exp10 = 0;
    if (i < lower.length && (lower[i] == 'e')) {
        i += 1;
        if (i >= lower.length) {
            return err<double>("convert::parse_double: missing exponent");
        }
        bool exp_neg = false;
        if (lower[i] == '-') {
            exp_neg = true;
            i += 1;
        } else if (lower[i] == '+') {
            i += 1;
        }
        if (i >= lower.length) {
            return err<double>("convert::parse_double: invalid exponent");
        }
        bool saw_exp_digit = false;
        while (i < lower.length) {
            int ch = lower[i] as int;
            if (ch < 48 || ch > 57) {
                return err<double>("convert::parse_double: invalid exponent character");
            }
            saw_exp_digit = true;
            if (exp10 < 10000) {
                exp10 = exp10 * 10 + (ch - 48);
            }
            i += 1;
        }
        if (!saw_exp_digit) {
            return err<double>("convert::parse_double: missing exponent digits");
        }
        if (exp_neg) {
            exp10 = -exp10;
        }
    }

    if (i != lower.length) {
        return err<double>("convert::parse_double: unexpected trailing characters");
    }

    int total_exp = exp10 - frac_digits;
    double val = mantissa;
    if (total_exp > 0) {
        if (total_exp > 308) {
            double z = 0.0;
            if (neg) {
                return ok(-1.0 / z);
            }
            return ok(1.0 / z);
        }
        val = val * pow10_pos(total_exp);
    } else if (total_exp < 0) {
        int neg_exp = -total_exp;
        if (neg_exp > 325) {
            val = 0.0;
        } else if (neg_exp > 308) {
            val = val / pow10_pos(308);
            val = val / pow10_pos(neg_exp - 308);
        } else {
            val = val / pow10_pos(neg_exp);
        }
    }

    if (neg) {
        val = -val;
    }
    return ok(val);
}

/// Format `f` with fixed decimal `prec` digits after the decimal point.
std::string std::convert::format_double(double f, int prec) {
    if (f != f) {
        return "NaN";
    }
    double z = 0.0;
    double pos_inf = 1.0 / z;
    double neg_inf = -1.0 / z;
    if (f == pos_inf) {
        return "+Inf";
    }
    if (f == neg_inf) {
        return "-Inf";
    }
    if (prec < 0) {
        prec = 6;
    }
    if (prec > 15) {
        prec = 15;
    }

    bool neg = false;
    double val = f;
    if (val < 0.0) {
        neg = true;
        val = -val;
    }

    double scale = pow10_pos(prec);
    double rounded = val * scale + 0.5;
    long total = rounded as long;
    long int_scale = scale as long;
    long int_part = total / int_scale;
    long frac_part = total % int_scale;

    std::List<uchar> out = std::List<uchar>::new();
    if (neg && (int_part != (0 as long) || frac_part != (0 as long))) {
        push(&out, 45 as uchar);
    }
    std::convert::append_long(&out, int_part, 10);
    if (prec > 0) {
        push(&out, 46 as uchar);
        std::string frac_str = std::convert::format_long(frac_part);
        for (int pad = frac_str.length; pad < prec; pad += 1) {
            push(&out, 48 as uchar);
        }
        for (int j = 0; j < frac_str.length; j += 1) {
            push(&out, frac_str[j]);
        }
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// Format `f` as a compact decimal string (trimming redundant trailing fractional zeros).
std::string std::convert::format_float(double f) {
    if (f != f) {
        return "NaN";
    }
    std::string raw = std::convert::format_double(f, 9);
    if (raw == "+Inf" || raw == "-Inf") {
        return raw;
    }
    if (!contains(raw, ".")) {
        return raw;
    }
    int end = raw.length;
    while (end > 0 && raw[end - 1] == '0') {
        end -= 1;
    }
    if (end > 0 && raw[end - 1] == '.') {
        end -= 1;
    }
    if (end == 0 || (end == 1 && raw[0] == '-')) {
        return "0";
    }
    return raw[0..end];
}
