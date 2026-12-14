import std.prelude;
import std.result;
import std.container.list;
import std.binary;
import std.convert.prelude;

int digit_value(int ch) {
    if (ch >= 48 && ch <= 57) {
        return ch - 48;
    }
    if (ch >= 97 && ch <= 122) {
        return ch - 97 + 10;
    }
    if (ch >= 65 && ch <= 90) {
        return ch - 65 + 10;
    }
    return -1;
}

uchar lower_digit_char(int d) {
    if (d < 10) {
        return (48 + d) as uchar;
    }
    return (97 + d - 10) as uchar;
}

std::Result<ulong> parse_ulong_internal(std::string s, int base, ulong max_val) {
    if (s.length == 0) {
        return err<ulong>("strconv: empty input");
    }
    if (base < 0 || base == 1 || base > 36) {
        return err<ulong>("strconv: invalid base");
    }

    int idx = 0;
    int actual_base = base;
    bool underscore_ok = false;

    if (actual_base == 0) {
        underscore_ok = true;
        actual_base = 10;
        if (s[0] == '0') {
            if (s.length >= 3 && (s[1] == 'x' || s[1] == 'X')) {
                actual_base = 16;
                idx = 2;
            } else if (s.length >= 3 && (s[1] == 'b' || s[1] == 'B')) {
                actual_base = 2;
                idx = 2;
            } else if (s.length >= 3 && (s[1] == 'o' || s[1] == 'O')) {
                actual_base = 8;
                idx = 2;
            } else if (s.length == 1) {
                return ok(0 as ulong);
            } else {
                actual_base = 8;
                idx = 1;
            }
        }
    }

    if (idx >= s.length) {
        return err<ulong>("strconv: invalid integer syntax");
    }

    ulong cutoff = max_val / (actual_base as ulong);
    ulong acc = 0 as ulong;
    bool saw_digit = false;
    bool prev_underscore = false;

    for (int i = idx; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (ch == 95 && underscore_ok) {
            if (!saw_digit || prev_underscore || i + 1 >= s.length) {
                return err<ulong>("strconv: invalid underscore placement");
            }
            prev_underscore = true;
            continue;
        }
        prev_underscore = false;
        int d = digit_value(ch);
        if (d < 0 || d >= actual_base) {
            return err<ulong>("strconv: invalid digit in integer");
        }
        saw_digit = true;
        if (acc > cutoff) {
            return err<ulong>("strconv: value out of range");
        }
        acc = acc * (actual_base as ulong);
        ulong du = d as ulong;
        if (acc > max_val - du) {
            return err<ulong>("strconv: value out of range");
        }
        acc = acc + du;
    }

    if (!saw_digit) {
        return err<ulong>("strconv: missing digits");
    }
    return ok(acc);
}

/// Parse an unsigned 64-bit integer from `s` in the given `base` (`0` or `2..36`).
std::Result<ulong> std::convert::parse_ulong_base(std::string s, int base) {
    if (s.length == 0) {
        return err<ulong>("convert::parse_ulong: empty string");
    }
    if (s[0] == '+' || s[0] == '-') {
        return err<ulong>("convert::parse_ulong: invalid syntax");
    }
    ulong max_u64 = (9223372036854775807 as ulong) * (2 as ulong) + (1 as ulong);
    return parse_ulong_internal(s, base, max_u64);
}

/// Parse a base-10 unsigned 64-bit integer from `s`.
std::Result<ulong> std::convert::parse_ulong(std::string s) =>
    std::convert::parse_ulong_base(s, 10);

/// Parse an unsigned 32-bit integer from `s` in the given `base` (`0` or `2..36`).
std::Result<uint> std::convert::parse_uint_base(std::string s, int base) {
    if (s.length == 0) {
        return err<uint>("convert::parse_uint: empty string");
    }
    if (s[0] == '+' || s[0] == '-') {
        return err<uint>("convert::parse_uint: invalid syntax");
    }
    ulong max_u32 = 4294967295 as ulong;
    std::Result<ulong> parsed = parse_ulong_internal(s, base, max_u32);
    if (is_error(parsed)) {
        return err<uint>(unwrap_error(parsed));
    }
    return ok(unwrap(parsed) as uint);
}

/// Parse a base-10 unsigned 32-bit integer from `s`.
std::Result<uint> std::convert::parse_uint(std::string s) =>
    std::convert::parse_uint_base(s, 10);

/// Parse a signed 64-bit integer (`long`) from `s` in the given `base` (`0` or `2..36`).
std::Result<long> std::convert::parse_long_base(std::string s, int base) {
    if (s.length == 0) {
        return err<long>("convert::parse_long: empty string");
    }
    bool neg = false;
    std::string body = s;
    if (s[0] == '-') {
        neg = true;
        body = s[1..s.length];
    } else if (s[0] == '+') {
        body = s[1..s.length];
    }
    if (body.length == 0) {
        return err<long>("convert::parse_long: invalid syntax");
    }
    ulong max_pos = 9223372036854775807 as ulong;
    ulong limit = max_pos;
    if (neg) {
        limit = max_pos + (1 as ulong);
    }
    std::Result<ulong> parsed = parse_ulong_internal(body, base, limit);
    if (is_error(parsed)) {
        return err<long>(unwrap_error(parsed));
    }
    ulong mag = unwrap(parsed);
    if (neg) {
        if (mag == limit) {
            long min_val = -(9223372036854775807 as long) - (1 as long);
            return ok(min_val);
        }
        return ok(-(mag as long));
    }
    return ok(mag as long);
}

/// Parse a base-10 signed 64-bit integer (`long`) from `s`.
std::Result<long> std::convert::parse_long(std::string s) =>
    std::convert::parse_long_base(s, 10);

/// Parse a signed 32-bit integer (`int`) from `s` in the given `base` (`0` or `2..36`).
std::Result<int> std::convert::parse_int_base(std::string s, int base) {
    if (s.length == 0) {
        return err<int>("convert::parse_int: empty string");
    }
    bool neg = false;
    std::string body = s;
    if (s[0] == '-') {
        neg = true;
        body = s[1..s.length];
    } else if (s[0] == '+') {
        body = s[1..s.length];
    }
    if (body.length == 0) {
        return err<int>("convert::parse_int: invalid syntax");
    }
    ulong max_pos = 2147483647 as ulong;
    ulong limit = max_pos;
    if (neg) {
        limit = max_pos + (1 as ulong);
    }
    std::Result<ulong> parsed = parse_ulong_internal(body, base, limit);
    if (is_error(parsed)) {
        return err<int>(unwrap_error(parsed));
    }
    ulong mag = unwrap(parsed);
    if (neg) {
        if (mag == limit) {
            return ok(-2147483647 - 1);
        }
        return ok(-(mag as int));
    }
    return ok(mag as int);
}

/// Parse a base-10 signed 32-bit integer (`int`) from `s`.
std::Result<int> std::convert::parse_int(std::string s) =>
    std::convert::parse_int_base(s, 10);

/// Append the string representation of `u` in `base` (`2..36`) to `dst`.
void std::convert::append_ulong(std::List<uchar>* dst, ulong u, int base) {
    if (base < 2 || base > 36) {
        base = 10;
    }
    if (u == (0 as ulong)) {
        push(dst, 48 as uchar);
        return;
    }
    std::List<uchar> rev = std::List<uchar>::new();
    ulong b = base as ulong;
    ulong cur = u;
    while (cur > (0 as ulong)) {
        int rem = (cur % b) as int;
        push(&rev, lower_digit_char(rem));
        cur = cur / b;
    }
    int i = length(&rev) - 1;
    while (i >= 0) {
        push(dst, rev.items[i]);
        i -= 1;
    }
}

/// Append the string representation of signed `i` in `base` (`2..36`) to `dst`.
void std::convert::append_long(std::List<uchar>* dst, long i, int base) {
    if (base < 2 || base > 36) {
        base = 10;
    }
    ulong mag = 0 as ulong;
    if (i < (0 as long)) {
        push(dst, 45 as uchar);
        long min_val = -(9223372036854775807 as long) - (1 as long);
        if (i == min_val) {
            mag = (9223372036854775807 as ulong) + (1 as ulong);
        } else {
            mag = (-i) as ulong;
        }
    } else {
        mag = i as ulong;
    }
    std::convert::append_ulong(dst, mag, base);
}

/// Append the string representation of signed `i` in `base` (`2..36`) to `dst`.
void std::convert::append_int(std::List<uchar>* dst, int i, int base) {
    std::convert::append_long(dst, i as long, base);
}

/// Format `u` in the given `base` (`2..36`).
std::string std::convert::format_ulong_base(ulong u, int base) {
    std::List<uchar> buf = std::List<uchar>::new();
    std::convert::append_ulong(&buf, u, base);
    return std::binary::from_bytes(as_slice(&buf));
}

/// Format `u` in base 10.
std::string std::convert::format_ulong(ulong u) =>
    std::convert::format_ulong_base(u, 10);

/// Format `u` in the given `base` (`2..36`).
std::string std::convert::format_uint_base(uint u, int base) =>
    std::convert::format_ulong_base(u as ulong, base);

/// Format `u` in base 10.
std::string std::convert::format_uint(uint u) =>
    std::convert::format_ulong_base(u as ulong, 10);

/// Format `i` in the given `base` (`2..36`).
std::string std::convert::format_long_base(long i, int base) {
    std::List<uchar> buf = std::List<uchar>::new();
    std::convert::append_long(&buf, i, base);
    return std::binary::from_bytes(as_slice(&buf));
}

/// Format `i` in base 10.
std::string std::convert::format_long(long i) =>
    std::convert::format_long_base(i, 10);

/// Format `i` in the given `base` (`2..36`).
std::string std::convert::format_int_base(int i, int base) =>
    std::convert::format_long_base(i as long, base);

/// Format `i` in base 10.
std::string std::convert::format_int(int i) =>
    std::convert::format_long_base(i as long, 10);
