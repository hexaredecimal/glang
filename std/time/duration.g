import std.prelude;
import std.result;
import std.string;
import std.convert;
import std.render;
import std.time.types;

/// Signed elapsed time stored in nanoseconds (`long`).
struct std::time::Duration {
    long nanos;
}

/// Construct a `Duration` from nanoseconds.
std::time::Duration std::time::Duration::from_nanos(long ns) =>
    std::time::Duration{nanos: ns};

/// Construct a `Duration` from microseconds.
std::time::Duration std::time::Duration::from_micros(long us) =>
    std::time::Duration{nanos: us * (1000 as long)};

/// Construct a `Duration` from milliseconds.
std::time::Duration std::time::Duration::from_millis(long ms) =>
    std::time::Duration{nanos: ms * (1000000 as long)};

/// Construct a `Duration` from whole seconds.
std::time::Duration std::time::Duration::from_secs(long secs) =>
    std::time::Duration{nanos: secs * (1000000000 as long)};

/// Construct a `Duration` from minutes.
std::time::Duration std::time::Duration::from_mins(long mins) =>
    std::time::Duration{nanos: mins * (60000000000 as long)};

/// Construct a `Duration` from hours.
std::time::Duration std::time::Duration::from_hours(long hours) =>
    std::time::Duration{nanos: hours * (3600000000000 as long)};

/// Return total nanoseconds.
long as_nanos(std::time::Duration d) => d.nanos;

/// Return whole microseconds.
long as_micros(std::time::Duration d) => d.nanos / (1000 as long);

/// Return whole milliseconds.
long as_millis(std::time::Duration d) => d.nanos / (1000000 as long);

/// Return whole seconds.
long as_secs(std::time::Duration d) => d.nanos / (1000000000 as long);

/// Return total seconds as a floating-point `double`.
double as_secs_double(std::time::Duration d) =>
    (d.nanos as double) / 1000000000.0;

/// Add two durations.
std::time::Duration add(std::time::Duration a, std::time::Duration b) =>
    std::time::Duration{nanos: a.nanos + b.nanos};

/// Subtract duration `b` from `a`.
std::time::Duration sub(std::time::Duration a, std::time::Duration b) =>
    std::time::Duration{nanos: a.nanos - b.nanos};

/// Format duration `d` in Go style (e.g. `"1h2m3s"`, `"500ms"`, `"250us"`, `"10ns"`).
std::string to_string(std::time::Duration d) {
    if (d.nanos == (0 as long)) {
        return "0s";
    }
    bool neg = d.nanos < (0 as long);
    long v = if (neg) { yield -d.nanos; } else { yield d.nanos; };
    std::string prefix = if (neg) { yield "-"; } else { yield ""; };

    long sec_ns = 1000000000 as long;
    long ms_ns = 1000000 as long;
    long us_ns = 1000 as long;

    if (v < us_ns) {
        return prefix + std::convert::format_long(v) + "ns";
    }
    if (v < ms_ns) {
        long whole = v / us_ns;
        return prefix + std::convert::format_long(whole) + "us";
    }
    if (v < sec_ns) {
        long whole = v / ms_ns;
        return prefix + std::convert::format_long(whole) + "ms";
    }

    long total_secs = v / sec_ns;
    long rem_ns = v % sec_ns;
    long h = total_secs / (3600 as long);
    long m = (total_secs % (3600 as long)) / (60 as long);
    long s = total_secs % (60 as long);

    std::string out = prefix;
    if (h > (0 as long)) {
        out = out + std::convert::format_long(h) + "h";
    }
    if (m > (0 as long) || (h > (0 as long) && (s > (0 as long) || rem_ns > (0 as long)))) {
        out = out + std::convert::format_long(m) + "m";
    }
    if (s > (0 as long) || rem_ns > (0 as long) || (h == (0 as long) && m == (0 as long))) {
        out = out + std::convert::format_long(s);
        if (rem_ns > (0 as long)) {
            std::string frac = std::render::zero_pad(rem_ns, 9);
            int end = frac.length;
            while (end > 0 && (frac[end - 1] as int) == 48) {
                end -= 1;
            }
            if (end > 0) {
                out = out + "." + frac[0..end];
            }
        }
        out = out + "s";
    }
    return out;
}

/// Parse a Go-style duration string (e.g. `"300ms"`, `"-1.5h"`, `"2h45m"`).
std::Result<std::time::Duration> std::time::parse_duration(std::string s) {
    if (s.length == 0) {
        return err<std::time::Duration>("time::parse_duration: empty duration");
    }
    int i = 0;
    bool neg = false;
    if ((s[0] as int) == 45) {
        neg = true;
        i = 1;
    } else if ((s[0] as int) == 43) {
        i = 1;
    }
    if (s[i..s.length] == "0") {
        return ok(std::time::Duration{nanos: 0 as long});
    }
    if (i >= s.length) {
        return err<std::time::Duration>("time::parse_duration: invalid duration");
    }

    long total = 0 as long;
    bool parsed_any = false;
    while (i < s.length) {
        int num_start = i;
        bool saw_digit = false;
        bool saw_dot = false;
        while (i < s.length) {
            int ch = s[i] as int;
            if (ch >= 48 && ch <= 57) {
                saw_digit = true;
                i += 1;
            } else if (ch == 46 && !saw_dot) {
                saw_dot = true;
                i += 1;
            } else {
                break;
            }
        }
        if (!saw_digit) {
            return err<std::time::Duration>("time::parse_duration: missing number");
        }
        std::Result<double> val_res = std::convert::parse_double(s[num_start..i]);
        if (is_error(val_res)) {
            return err<std::time::Duration>("time::parse_duration: invalid number");
        }
        double val = unwrap(val_res);

        int unit_start = i;
        while (i < s.length) {
            int ch = s[i] as int;
            if ((ch >= 48 && ch <= 57) || ch == 46) {
                break;
            }
            i += 1;
        }
        std::string unit = s[unit_start..i];
        if (unit.length == 0) {
            return err<std::time::Duration>("time::parse_duration: missing unit");
        }
        double mult = 0.0;
        if (unit == "ns") { mult = 1.0; }
        else if (unit == "us" || unit == "µs" || unit == "μs") { mult = 1000.0; }
        else if (unit == "ms") { mult = 1000000.0; }
        else if (unit == "s") { mult = 1000000000.0; }
        else if (unit == "m") { mult = 60000000000.0; }
        else if (unit == "h") { mult = 3600000000000.0; }
        else {
            return err<std::time::Duration>("time::parse_duration: unknown unit '" + unit + "'");
        }
        total += (val * mult) as long;
        parsed_any = true;
    }

    if (!parsed_any) {
        return err<std::time::Duration>("time::parse_duration: empty duration");
    }
    if (neg) {
        total = -total;
    }
    return ok(std::time::Duration{nanos: total});
}
