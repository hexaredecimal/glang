import std.time.prelude;
import std.time.calendar;
import std.time.format_util;
import std.string.string;
import std.string.builder;

/// A signed span of time stored as seconds. Fractional seconds are preserved.
struct Duration {
    double seconds;
}

Duration Duration::new(double seconds) => Duration{seconds};
Duration Duration::zero() => Duration{0.0};

Duration Duration::from_seconds(double seconds) => Duration{seconds};
Duration Duration::from_milliseconds(double milliseconds) =>
    Duration{milliseconds / 1000.0};
Duration Duration::from_millis(double milliseconds) =>
    Duration{milliseconds / 1000.0};
Duration Duration::from_microseconds(double microseconds) =>
    Duration{microseconds / 1000000.0};
Duration Duration::from_nanoseconds(double nanoseconds) =>
    Duration{nanoseconds / 1000000000.0};
Duration Duration::from_minutes(double minutes) =>
    Duration{minutes * 60.0};
Duration Duration::from_hours(double hours) => Duration{hours * 3600.0};
Duration Duration::from_days(double days) => Duration{days * 86400.0};
Duration Duration::from_weeks(double weeks) => Duration{weeks * 604800.0};

double Duration::in_seconds(Duration self) => self.seconds;
double Duration::in_milliseconds(Duration self) => self.seconds * 1000.0;
double Duration::in_microseconds(Duration self) => self.seconds * 1000000.0;
double Duration::in_nanoseconds(Duration self) => self.seconds * 1000000000.0;
double Duration::in_minutes(Duration self) => self.seconds / 60.0;
double Duration::in_hours(Duration self) => self.seconds / 3600.0;
double Duration::in_days(Duration self) => self.seconds / 86400.0;
double Duration::in_weeks(Duration self) => self.seconds / 604800.0;

bool Duration::is_zero(Duration self) => self.seconds == 0.0;
bool Duration::is_negative(Duration self) => self.seconds < 0.0;
bool Duration::is_positive(Duration self) => self.seconds > 0.0;

Duration Duration::abs(Duration self) {
    if (self.seconds < 0.0) {
        return Duration{-self.seconds};
    }
    return self;
}

Duration Duration::negated(Duration self) => Duration{-self.seconds};

Duration Duration::min(Duration left, Duration right) {
    if (left.seconds < right.seconds) {
        return left;
    }
    return right;
}

Duration Duration::max(Duration left, Duration right) {
    if (left.seconds > right.seconds) {
        return left;
    }
    return right;
}

Duration Duration::clamp(Duration value, Duration low, Duration high) {
    return Duration::min(Duration::max(value, low), high);
}

Duration Duration::multiplied(Duration self, double factor) =>
    Duration{self.seconds * factor};

Duration Duration::divided(Duration self, double divisor) =>
    Duration{self.seconds / divisor};

/// ISO 8601 duration such as `PT1H30M`, `P2DT4H`, or `PT0.250S`.
/// Fractional seconds are rounded to milliseconds.
String Duration::to_iso(Duration self) {
    double total = self.seconds;
    bool negative = total < 0.0;
    if (negative) {
        total = -total;
    }

    int days = (total / 86400.0) as int;
    total = total - (days as double) * 86400.0;
    int hours = (total / 3600.0) as int;
    total = total - (hours as double) * 3600.0;
    int minutes = (total / 60.0) as int;
    total = total - (minutes as double) * 60.0;
    int seconds = total as int;
    int millis =
        std::time::round_int((total - (seconds as double)) * 1000.0);

    if (millis >= 1000) {
        millis = millis - 1000;
        seconds = seconds + 1;
    }
    if (seconds >= 60) {
        seconds = seconds - 60;
        minutes = minutes + 1;
    }
    if (minutes >= 60) {
        minutes = minutes - 60;
        hours = hours + 1;
    }
    if (hours >= 24) {
        hours = hours - 24;
        days = days + 1;
    }

    StringBuilder builder = StringBuilder::new();
    if (negative) {
        builder = builder_append_char(builder, '-');
    }
    builder = builder_append_char(builder, 'P');
    if (days > 0) {
        builder = std::time::append_int(builder, days);
        builder = builder_append_char(builder, 'D');
    }

    bool hasTime = hours > 0 || minutes > 0 || seconds > 0 || millis > 0;
    if (hasTime || days == 0) {
        builder = builder_append_char(builder, 'T');
        if (hours > 0) {
            builder = std::time::append_int(builder, hours);
            builder = builder_append_char(builder, 'H');
        }
        if (minutes > 0) {
            builder = std::time::append_int(builder, minutes);
            builder = builder_append_char(builder, 'M');
        }
        if (seconds > 0 || millis > 0 || (hours == 0 && minutes == 0)) {
            builder = std::time::append_int(builder, seconds);
            if (millis > 0) {
                builder = builder_append_char(builder, '.');
                builder = std::time::append_padded_int(builder, millis, 3);
            }
            builder = builder_append_char(builder, 'S');
        }
    }

    return std::time::from_builder(builder);
}

String Duration::to_string(Duration self) => Duration::to_iso(self);

// ---------------------------------------------------------------------------
// Operators
// ---------------------------------------------------------------------------

[[infix_operator]]
Duration `+`(Duration left, Duration right) =>
    Duration{left.seconds + right.seconds};

[[infix_operator]]
Duration `-`(Duration left, Duration right) =>
    Duration{left.seconds - right.seconds};

[[prefix_operator]]
Duration `-`(Duration value) => Duration{-value.seconds};

[[infix_operator]]
Duration `*`(Duration value, double factor) =>
    Duration{value.seconds * factor};

[[infix_operator]]
Duration `*`(double factor, Duration value) =>
    Duration{value.seconds * factor};

[[infix_operator]]
Duration `/`(Duration value, double divisor) =>
    Duration{value.seconds / divisor};

[[infix_operator]]
double `/`(Duration left, Duration right) =>
    left.seconds / right.seconds;

[[infix_operator]]
bool `==`(Duration left, Duration right) => left.seconds == right.seconds;

[[infix_operator]]
bool `!=`(Duration left, Duration right) => left.seconds != right.seconds;

[[infix_operator]]
bool `<`(Duration left, Duration right) => left.seconds < right.seconds;

[[infix_operator]]
bool `<=`(Duration left, Duration right) => left.seconds <= right.seconds;

[[infix_operator]]
bool `>`(Duration left, Duration right) => left.seconds > right.seconds;

[[infix_operator]]
bool `>=`(Duration left, Duration right) => left.seconds >= right.seconds;

[[user_literal]]
Duration s(double seconds) => Duration::new(seconds);

Duration to_duration(double seconds) => Duration::new(seconds);

