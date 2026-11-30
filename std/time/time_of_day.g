import std.time.prelude;
import std.time.calendar;
import std.time.format_util;
import std.string.string;
import std.string.builder;
import std.string.len;

/// A wall-clock time of day with millisecond precision. Values are normalized
/// into 00:00:00.000 .. 23:59:59.999.
struct TimeOfDay {
    int hour;
    int minute;
    int second;
    int millisecond;
}

/// Construct a time, carrying overflow into the next/previous day.
TimeOfDay TimeOfDay::new(int hour, int minute, int second, int millisecond) {
    int total = ((hour * 60 + minute) * 60 + second) * 1000 + millisecond;
    return TimeOfDay::from_millis(total);
}

TimeOfDay TimeOfDay::midnight() => TimeOfDay{0, 0, 0, 0};
TimeOfDay TimeOfDay::noon() => TimeOfDay{12, 0, 0, 0};

/// Construct a time from milliseconds since midnight, wrapping across days.
TimeOfDay TimeOfDay::from_millis(int millisOfDay) {
    int normalized = std::time::floor_mod(millisOfDay, 86400000);
    int millisecond = normalized % 1000;
    int totalSeconds = normalized / 1000;
    int second = totalSeconds % 60;
    int totalMinutes = totalSeconds / 60;
    int minute = totalMinutes % 60;
    int hour = totalMinutes / 60;
    return TimeOfDay{hour, minute, second, millisecond};
}

TimeOfDay TimeOfDay::from_seconds(int secondsOfDay) =>
    TimeOfDay::from_millis(secondsOfDay * 1000);

int TimeOfDay::to_millis(TimeOfDay self) =>
    ((self.hour * 60 + self.minute) * 60 + self.second) * 1000 +
    self.millisecond;

int TimeOfDay::to_seconds(TimeOfDay self) =>
    (self.hour * 60 + self.minute) * 60 + self.second;

bool TimeOfDay::is_valid(TimeOfDay self) =>
    self.hour >= 0 && self.hour <= 23 && self.minute >= 0 &&
    self.minute <= 59 && self.second >= 0 && self.second <= 59 &&
    self.millisecond >= 0 && self.millisecond <= 999;

bool TimeOfDay::is_am(TimeOfDay self) => self.hour < 12;
bool TimeOfDay::is_pm(TimeOfDay self) => self.hour >= 12;

/// Hour in the 12-hour clock, with 12 instead of 0 at midnight/noon.
int TimeOfDay::hour12(TimeOfDay self) {
    int value = self.hour % 12;
    if (value == 0) {
        return 12;
    }
    return value;
}

TimeOfDay TimeOfDay::add_millis(TimeOfDay self, int millis) =>
    TimeOfDay::from_millis(self.to_millis() + millis);

TimeOfDay TimeOfDay::add_seconds(TimeOfDay self, int seconds) =>
    TimeOfDay::from_millis(self.to_millis() + seconds * 1000);

TimeOfDay TimeOfDay::add_minutes(TimeOfDay self, int minutes) =>
    TimeOfDay::from_millis(self.to_millis() + minutes * 60000);

TimeOfDay TimeOfDay::add_hours(TimeOfDay self, int hours) =>
    TimeOfDay::from_millis(self.to_millis() + hours * 3600000);

int TimeOfDay::compare(TimeOfDay left, TimeOfDay right) {
    int leftValue = left.to_millis();
    int rightValue = right.to_millis();
    if (leftValue < rightValue) {
        return -1;
    }
    if (leftValue > rightValue) {
        return 1;
    }
    return 0;
}

TimeOfDay TimeOfDay::min(TimeOfDay left, TimeOfDay right) {
    if (left.to_millis() <= right.to_millis()) {
        return left;
    }
    return right;
}

TimeOfDay TimeOfDay::max(TimeOfDay left, TimeOfDay right) {
    if (left.to_millis() >= right.to_millis()) {
        return left;
    }
    return right;
}

/// `HH:MM:SS`.
String TimeOfDay::to_iso(TimeOfDay self) {
    StringBuilder builder = StringBuilder::new();
    builder = std::time::append_padded_int(builder, self.hour, 2);
    builder = builder_append_char(builder, ':');
    builder = std::time::append_padded_int(builder, self.minute, 2);
    builder = builder_append_char(builder, ':');
    builder = std::time::append_padded_int(builder, self.second, 2);
    return std::time::from_builder(builder);
}

/// `HH:MM:SS.mmm`.
String TimeOfDay::to_iso_millis(TimeOfDay self) {
    StringBuilder builder = StringBuilder::new();
    builder = std::time::append_padded_int(builder, self.hour, 2);
    builder = builder_append_char(builder, ':');
    builder = std::time::append_padded_int(builder, self.minute, 2);
    builder = builder_append_char(builder, ':');
    builder = std::time::append_padded_int(builder, self.second, 2);
    builder = builder_append_char(builder, '.');
    builder = std::time::append_padded_int(builder, self.millisecond, 3);
    return std::time::from_builder(builder);
}

String TimeOfDay::to_string(TimeOfDay self) => TimeOfDay::to_iso(self);

/// Parse `HH:MM`, `HH:MM:SS`, or `HH:MM:SS.fff` (up to 9 fractional digits).
(TimeOfDay, bool) TimeOfDay::parse_iso(const char* text) {
    if (text == nullptr) {
        return (TimeOfDay{}, false);
    }
    int length = std::string::length(text) as int;
    if (length < 5 || text[2] != ':') {
        return (TimeOfDay{}, false);
    }

    auto (hour, hourOk) = std::time::parse_digits(text, 0, 2);
    auto (minute, minuteOk) = std::time::parse_digits(text, 3, 2);
    if (!hourOk || !minuteOk) {
        return (TimeOfDay{}, false);
    }

    int second = 0;
    int millisecond = 0;
    int index = 5;
    if (length > 5) {
        if (length < 8 || text[5] != ':') {
            return (TimeOfDay{}, false);
        }
        auto (parsedSecond, secondOk) = std::time::parse_digits(text, 6, 2);
        if (!secondOk) {
            return (TimeOfDay{}, false);
        }
        second = parsedSecond;
        index = 8;
        if (length > 8) {
            if (text[8] != '.') {
                return (TimeOfDay{}, false);
            }
            int digits = length - 9;
            if (digits <= 0 || digits > 9) {
                return (TimeOfDay{}, false);
            }
            int fraction = 0;
            int scale = 1;
            int digitIndex = 0;
            while (digitIndex < digits) {
                char current = text[9 + digitIndex];
                if (current < '0' || current > '9') {
                    return (TimeOfDay{}, false);
                }
                fraction = fraction * 10 + (current - '0') as int;
                scale = scale * 10;
                digitIndex = digitIndex + 1;
            }
            // The type stores milliseconds, so digits beyond the third are
            // truncated rather than rounded. Rounding could produce 1000 and
            // leave the value outside the valid range.
            millisecond =
                ((fraction as double) * 1000.0 / (scale as double)) as int;
            index = length;
        }
    }
    if (index != length) {
        return (TimeOfDay{}, false);
    }
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59 ||
        second < 0 || second > 59) {
        return (TimeOfDay{}, false);
    }
    return (TimeOfDay{hour, minute, second, millisecond}, true);
}

(TimeOfDay, bool) TimeOfDay::parse(const char* text) =>
    TimeOfDay::parse_iso(text);

[[infix_operator]]
bool `==`(TimeOfDay left, TimeOfDay right) =>
    left.to_millis() == right.to_millis();

[[infix_operator]]
bool `!=`(TimeOfDay left, TimeOfDay right) =>
    left.to_millis() != right.to_millis();

[[infix_operator]]
bool `<`(TimeOfDay left, TimeOfDay right) =>
    left.to_millis() < right.to_millis();

[[infix_operator]]
bool `<=`(TimeOfDay left, TimeOfDay right) =>
    left.to_millis() <= right.to_millis();

[[infix_operator]]
bool `>`(TimeOfDay left, TimeOfDay right) =>
    left.to_millis() > right.to_millis();

[[infix_operator]]
bool `>=`(TimeOfDay left, TimeOfDay right) =>
    left.to_millis() >= right.to_millis();
