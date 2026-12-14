import std.prelude;
import std.result;
import std.binary;
import std.string;
import std.convert;
import std.render;

/// Pure Glang calendar, duration, and RFC 3339 timestamp utilities modeled on Go's `time`.
///
/// Uses Howard Hinnant's proleptic Gregorian calendar algorithms with zero runtime `time.*` Go hooks.
struct std::time {}

/// Calendar months (`January` .. `December`).
enum std::time::Month {
    January,
    February,
    March,
    April,
    May,
    June,
    July,
    August,
    September,
    October,
    November,
    December
}

/// Days of the week (`Sunday = 0` .. `Saturday = 6`).
enum std::time::Weekday {
    Sunday,
    Monday,
    Tuesday,
    Wednesday,
    Thursday,
    Friday,
    Saturday
}

/// Return the 1-based calendar month number (`1..12`) for `m`.
int std::time::month_number(std::time::Month m) => (m as int) + 1;

/// Convert a 1-based calendar month number (`1..12`) into `std::time::Month`.
std::Result<std::time::Month> std::time::month_from_int(int m) {
    if (m < 1 || m > 12) {
        return err<std::time::Month>("time::month_from_int: month out of range 1..12");
    }
    int zero_based = m - 1;
    return ok(zero_based as std::time::Month);
}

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

/// Report whether `year` is a leap year in the proleptic Gregorian calendar.
bool std::time::is_leap_year(int year) =>
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

/// Return the number of days in `(year, month)` (`month` in `1..12`).
int std::time::days_in_month(int year, int month) {
    if (month == 2) {
        if (std::time::is_leap_year(year)) {
            return 29;
        }
        return 28;
    }
    if (month == 4 || month == 6 || month == 9 || month == 11) {
        return 30;
    }
    if (month >= 1 && month <= 12) {
        return 31;
    }
    return 0;
}

/// A calendar date and wall-clock time with nanosecond precision and fixed UTC offset.
struct std::time::DateTime {
    int year;
    int month;
    int day;
    int hour;
    int minute;
    int second;
    int nanosecond;
    int offset_seconds;
}

// Howard Hinnant's days_from_civil: days since 1970-01-01.
long days_from_civil(int y_in, int m, int d) {
    long y = y_in as long;
    if (m <= 2) {
        y -= 1 as long;
    }
    long era = if (y >= (0 as long)) { yield y / (400 as long); } else { yield (y - (399 as long)) / (400 as long); };
    long yoe = y - era * (400 as long);
    int m_shift = if (m > 2) { yield -3; } else { yield 9; };
    long m_adj = (m + m_shift) as long;
    long doy = ((153 as long) * m_adj + (2 as long)) / (5 as long) + (d as long) - (1 as long);
    long doe = yoe * (365 as long) + yoe / (4 as long) - yoe / (100 as long) + doy;
    return era * (146097 as long) + doe - (719468 as long);
}

// Howard Hinnant's civil_from_days: converts Unix day count back to (year, month, day).
(int, int, int) civil_from_days(long z_in) {
    long z = z_in + (719468 as long);
    long era = if (z >= (0 as long)) { yield z / (146097 as long); } else { yield (z - (146096 as long)) / (146097 as long); };
    long doe = z - era * (146097 as long);
    long yoe = (doe - doe / (1460 as long) + doe / (36524 as long) - doe / (146096 as long)) / (365 as long);
    long y = yoe + era * (400 as long);
    long doy = doe - ((365 as long) * yoe + yoe / (4 as long) - yoe / (100 as long));
    long mp = ((5 as long) * doy + (2 as long)) / (153 as long);
    int d = (doy - ((153 as long) * mp + (2 as long)) / (5 as long) + (1 as long)) as int;
    long mp_shift = if (mp < (10 as long)) { yield 3 as long; } else { yield -(9 as long); };
    int m = (mp + mp_shift) as int;
    if (m <= 2) {
        y += 1 as long;
    }
    return (y as int, m, d);
}

/// Construct a validated `DateTime`, returning `Err` for out-of-range fields.
std::Result<std::time::DateTime> std::time::DateTime::new(
    int year, int month, int day, int hour, int minute, int second, int nanosecond, int offset_seconds
) {
    if (month < 1 || month > 12) {
        return err<std::time::DateTime>("time::DateTime: month out of range 1..12");
    }
    int max_day = std::time::days_in_month(year, month);
    if (day < 1 || day > max_day) {
        return err<std::time::DateTime>("time::DateTime: day out of range");
    }
    if (hour < 0 || hour > 23) {
        return err<std::time::DateTime>("time::DateTime: hour out of range 0..23");
    }
    if (minute < 0 || minute > 59) {
        return err<std::time::DateTime>("time::DateTime: minute out of range 0..59");
    }
    if (second < 0 || second > 59) {
        return err<std::time::DateTime>("time::DateTime: second out of range 0..59");
    }
    if (nanosecond < 0 || nanosecond > 999999999) {
        return err<std::time::DateTime>("time::DateTime: nanosecond out of range");
    }
    if (offset_seconds < -86399 || offset_seconds > 86399) {
        return err<std::time::DateTime>("time::DateTime: UTC offset out of range");
    }
    return ok(std::time::DateTime{
        year: year,
        month: month,
        day: day,
        hour: hour,
        minute: minute,
        second: second,
        nanosecond: nanosecond,
        offset_seconds: offset_seconds
    });
}

/// Construct a UTC `DateTime` from a Unix timestamp `(secs, nanos)`.
std::time::DateTime std::time::DateTime::from_unix(long secs, int nanos) {
    long total_secs = secs;
    int ns = nanos;
    long ns_per_sec = 1000000000 as long;
    if (ns < 0 || ns >= 1000000000) {
        long extra = (ns as long) / ns_per_sec;
        ns = ((ns as long) % ns_per_sec) as int;
        if (ns < 0) {
            ns += 1000000000;
            extra -= 1 as long;
        }
        total_secs += extra;
    }
    long sec_per_day = 86400 as long;
    long days = total_secs / sec_per_day;
    long rem = total_secs % sec_per_day;
    if (rem < (0 as long)) {
        rem += sec_per_day;
        days -= 1 as long;
    }
    auto ymd = civil_from_days(days);
    int hour = (rem / (3600 as long)) as int;
    int minute = ((rem % (3600 as long)) / (60 as long)) as int;
    int second = (rem % (60 as long)) as int;
    return std::time::DateTime{
        year: ymd.0,
        month: ymd.1,
        day: ymd.2,
        hour: hour,
        minute: minute,
        second: second,
        nanosecond: ns,
        offset_seconds: 0
    };
}

/// Return the Unix epoch `1970-01-01T00:00:00Z`.
std::time::DateTime std::time::DateTime::unix_epoch() =>
    std::time::DateTime{year: 1970, month: 1, day: 1, hour: 0, minute: 0, second: 0, nanosecond: 0, offset_seconds: 0};

/// Return the number of seconds since `1970-01-01T00:00:00Z`.
long to_unix(const std::time::DateTime* dt) {
    long days = days_from_civil(dt.year, dt.month, dt.day);
    long wall_secs = days * (86400 as long) +
                     (dt.hour as long) * (3600 as long) +
                     (dt.minute as long) * (60 as long) +
                     (dt.second as long);
    return wall_secs - (dt.offset_seconds as long);
}

/// Return the number of nanoseconds since `1970-01-01T00:00:00Z`.
long to_unix_nanos(const std::time::DateTime* dt) =>
    to_unix(dt) * (1000000000 as long) + (dt.nanosecond as long);

/// Convert `dt` to the same instant expressed in `offset_seconds` East of UTC.
std::time::DateTime in_offset(const std::time::DateTime* dt, int offset_seconds) {
    long unix_s = to_unix(dt);
    std::time::DateTime shifted = std::time::DateTime::from_unix(unix_s + (offset_seconds as long), dt.nanosecond);
    shifted.offset_seconds = offset_seconds;
    return shifted;
}

/// Convert `dt` to UTC (`offset_seconds == 0`).
std::time::DateTime utc(const std::time::DateTime* dt) =>
    in_offset(dt, 0);

/// Return the day of the week for `dt`.
std::time::Weekday weekday(const std::time::DateTime* dt) {
    long days = days_from_civil(dt.year, dt.month, dt.day);
    // 1970-01-01 was a Thursday (4)
    int wd = (((days + (4 as long)) % (7 as long)) as int);
    if (wd < 0) {
        wd += 7;
    }
    return wd as std::time::Weekday;
}

/// Return the 1-based ordinal day of the year (`1..366`).
int year_day(const std::time::DateTime* dt) =>
    (days_from_civil(dt.year, dt.month, dt.day) - days_from_civil(dt.year, 1, 1)) as int + 1;

/// Add duration `d` to `dt`, preserving `dt`'s UTC offset.
std::time::DateTime add_duration(const std::time::DateTime* dt, std::time::Duration d) {
    long ns_per_sec = 1000000000 as long;
    long total_ns = (dt.nanosecond as long) + d.nanos;
    long extra_secs = total_ns / ns_per_sec;
    int new_ns = (total_ns % ns_per_sec) as int;
    if (new_ns < 0) {
        new_ns += 1000000000;
        extra_secs -= 1 as long;
    }
    long unix_s = to_unix(dt) + extra_secs;
    std::time::DateTime out = std::time::DateTime::from_unix(unix_s + (dt.offset_seconds as long), new_ns);
    out.offset_seconds = dt.offset_seconds;
    return out;
}

/// Return the duration `a - b`.
std::time::Duration diff(const std::time::DateTime* a, const std::time::DateTime* b) =>
    std::time::Duration{nanos: to_unix_nanos(a) - to_unix_nanos(b)};

/// Format the date portion of `dt` as `"YYYY-MM-DD"`.
std::string format_iso_date(const std::time::DateTime* dt) =>
    std::render::zero_pad(dt.year as long, 4) + "-" +
    std::render::zero_pad(dt.month as long, 2) + "-" +
    std::render::zero_pad(dt.day as long, 2);

/// Format `dt` in RFC 3339 format (e.g. `"2026-12-13T08:53:00Z"`).
std::string format_rfc3339(const std::time::DateTime* dt) {
    std::string base = format_iso_date(dt) + "T" +
        std::render::zero_pad(dt.hour as long, 2) + ":" +
        std::render::zero_pad(dt.minute as long, 2) + ":" +
        std::render::zero_pad(dt.second as long, 2);
    if (dt.nanosecond > 0) {
        std::string frac = std::render::zero_pad(dt.nanosecond as long, 9);
        int end = frac.length;
        while (end > 0 && (frac[end - 1] as int) == 48) {
            end -= 1;
        }
        if (end > 0) {
            base = base + "." + frac[0..end];
        }
    }
    if (dt.offset_seconds == 0) {
        return base + "Z";
    }
    std::string sign = "+";
    int off = dt.offset_seconds;
    if (off < 0) {
        sign = "-";
        off = -off;
    }
    int oh = off / 3600;
    int om = (off % 3600) / 60;
    return base + sign + std::render::zero_pad(oh as long, 2) + ":" + std::render::zero_pad(om as long, 2);
}

std::Result<int> parse_fixed_digits(std::string s, int start, int count) {
    if (start + count > s.length) {
        return err<int>("time::parse_rfc3339: truncated timestamp");
    }
    return std::convert::parse_int(s[start..start + count]);
}

/// Parse an RFC 3339 timestamp string (e.g. `"2026-12-13T08:53:00Z"` or `"+02:00"`).
std::Result<std::time::DateTime> std::time::parse_rfc3339(std::string s) {
    if (s.length < 20) {
        return err<std::time::DateTime>("time::parse_rfc3339: timestamp too short");
    }
    if ((s[4] as int) != 45 || (s[7] as int) != 45 ||
        ((s[10] as int) != 84 && (s[10] as int) != 116) ||
        (s[13] as int) != 58 || (s[16] as int) != 58) {
        return err<std::time::DateTime>("time::parse_rfc3339: invalid separator syntax");
    }
    std::Result<int> y = parse_fixed_digits(s, 0, 4);
    std::Result<int> mo = parse_fixed_digits(s, 5, 2);
    std::Result<int> d = parse_fixed_digits(s, 8, 2);
    std::Result<int> h = parse_fixed_digits(s, 11, 2);
    std::Result<int> mi = parse_fixed_digits(s, 14, 2);
    std::Result<int> sc = parse_fixed_digits(s, 17, 2);
    if (is_error(y) || is_error(mo) || is_error(d) || is_error(h) || is_error(mi) || is_error(sc)) {
        return err<std::time::DateTime>("time::parse_rfc3339: invalid numeric component");
    }

    int pos = 19;
    int ns = 0;
    if (pos < s.length && (s[pos] as int) == 46) {
        pos += 1;
        int frac_start = pos;
        int mult = 100000000;
        while (pos < s.length && (s[pos] as int) >= 48 && (s[pos] as int) <= 57) {
            if (mult > 0) {
                ns += ((s[pos] as int) - 48) * mult;
                mult = mult / 10;
            }
            pos += 1;
        }
        if (pos == frac_start) {
            return err<std::time::DateTime>("time::parse_rfc3339: empty fractional seconds");
        }
    }

    if (pos >= s.length) {
        return err<std::time::DateTime>("time::parse_rfc3339: missing timezone");
    }

    int offset = 0;
    int tz = s[pos] as int;
    if (tz == 90 || tz == 122) {
        pos += 1;
        if (pos != s.length) {
            return err<std::time::DateTime>("time::parse_rfc3339: trailing characters after 'Z'");
        }
    } else if (tz == 43 || tz == 45) {
        bool neg_tz = tz == 45;
        pos += 1;
        if (pos + 5 != s.length || (s[pos + 2] as int) != 58) {
            return err<std::time::DateTime>("time::parse_rfc3339: invalid timezone offset");
        }
        std::Result<int> oh = parse_fixed_digits(s, pos, 2);
        std::Result<int> om = parse_fixed_digits(s, pos + 3, 2);
        if (is_error(oh) || is_error(om)) {
            return err<std::time::DateTime>("time::parse_rfc3339: invalid timezone digits");
        }
        int o_h = unwrap(oh);
        int o_m = unwrap(om);
        if (o_h < 0 || o_h > 23 || o_m < 0 || o_m > 59) {
            return err<std::time::DateTime>("time::parse_rfc3339: timezone offset out of range");
        }
        offset = o_h * 3600 + o_m * 60;
        if (neg_tz) {
            offset = -offset;
        }
    } else {
        return err<std::time::DateTime>("time::parse_rfc3339: invalid timezone specifier");
    }

    return std::time::DateTime::new(
        unwrap(y), unwrap(mo), unwrap(d),
        unwrap(h), unwrap(mi), unwrap(sc),
        ns, offset
    );
}
