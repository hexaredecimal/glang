import std.time.prelude;
import std.time.calendar;
import std.time.format_util;
import std.time.date;
import std.time.time_of_day;
import std.time.duration;
import std.string.string;
import std.string.builder;
import std.string.len;

/// A calendar date and wall-clock time without an implicit time zone. Use
/// `from_epoch_seconds` / `to_epoch_seconds` for UTC instants, or
/// `add_minutes` to convert to a fixed offset.
struct DateTime {
    Date date;
    TimeOfDay time;
}

/// Construct a normalized date-time. Out-of-range fields carry across units.
DateTime DateTime::new(int year, int month, int day, int hour, int minute,
                       int second, int millisecond) {
    Date base = Date::new(year, month, day);
    // Compute the raw millisecond count before normalization so that hours
    // outside 0..23 still carry into the date.
    int timeMillis = ((hour * 60 + minute) * 60 + second) * 1000 + millisecond;
    int dayCarry = std::time::floor_div(timeMillis, 86400000);
    TimeOfDay normalized = TimeOfDay::from_millis(timeMillis);
    return DateTime{Date::add_days(base, dayCarry), normalized};
}

DateTime DateTime::from_date_time(Date date, TimeOfDay time) =>
    DateTime{date, time};

DateTime DateTime::from_date(Date date) =>
    DateTime{date, TimeOfDay::midnight()};

/// Construct a UTC date-time from seconds since 1970-01-01T00:00:00Z.
DateTime DateTime::from_epoch_seconds(size_t seconds) {
    size_t days = seconds / 86400;
    int secondsOfDay = (seconds % 86400) as int;
    return DateTime{Date::from_epoch_days(days as int),
                    TimeOfDay::from_seconds(secondsOfDay)};
}

/// Construct a UTC date-time from milliseconds since the Unix epoch.
DateTime DateTime::from_epoch_millis(size_t millis) {
    size_t days = millis / 86400000;
    int millisOfDay = (millis % 86400000) as int;
    return DateTime{Date::from_epoch_days(days as int),
                    TimeOfDay::from_millis(millisOfDay)};
}

/// Construct a date-time from a signed Unix timestamp. Values before the epoch
/// are supported.
DateTime DateTime::from_unix_seconds(double seconds) {
    double dayValue = std::time::floor_double(seconds / 86400.0);
    int days = dayValue as int;
    double remainder = seconds - dayValue * 86400.0;
    if (remainder < 0.0) {
        remainder = remainder + 86400.0;
    }
    int millis = std::time::round_int(remainder * 1000.0);
    if (millis >= 86400000) {
        millis = millis - 86400000;
        days = days + 1;
    }
    return DateTime{Date::from_epoch_days(days),
                    TimeOfDay::from_millis(millis)};
}

/// Seconds since the Unix epoch. Only meaningful for dates after 1970.
size_t DateTime::to_epoch_seconds(DateTime self) =>
    (self.date.to_epoch_days() as size_t) * 86400 +
    self.time.to_seconds() as size_t;

/// Milliseconds since the Unix epoch. Only meaningful for dates after 1970.
size_t DateTime::to_epoch_millis(DateTime self) =>
    (self.date.to_epoch_days() as size_t) * 86400000 +
    self.time.to_millis() as size_t;

/// Signed seconds since the Unix epoch, including fractional seconds.
double DateTime::to_unix_seconds(DateTime self) =>
    (self.date.to_epoch_days() as double) * 86400.0 +
    (self.time.to_millis() as double) / 1000.0;

bool DateTime::is_valid(DateTime self) =>
    self.date.is_valid() && self.time.is_valid();

/// Add a fractional number of milliseconds, carrying across days.
DateTime DateTime::add_millis(DateTime self, double millis) {
    double total = (self.time.to_millis() as double) + millis;
    double dayValue = std::time::floor_double(total / 86400000.0);
    int days = dayValue as int;
    double remainder = total - dayValue * 86400000.0;
    int millisOfDay = std::time::round_int(remainder);
    if (millisOfDay >= 86400000) {
        millisOfDay = millisOfDay - 86400000;
        days = days + 1;
    }
    if (millisOfDay < 0) {
        millisOfDay = millisOfDay + 86400000;
        days = days - 1;
    }
    return DateTime{Date::add_days(self.date, days),
                    TimeOfDay::from_millis(millisOfDay)};
}

DateTime DateTime::add_seconds(DateTime self, double seconds) =>
    DateTime::add_millis(self, seconds * 1000.0);

DateTime DateTime::add_minutes(DateTime self, double minutes) =>
    DateTime::add_millis(self, minutes * 60000.0);

DateTime DateTime::add_hours(DateTime self, double hours) =>
    DateTime::add_millis(self, hours * 3600000.0);

DateTime DateTime::add_days(DateTime self, int days) =>
    DateTime{Date::add_days(self.date, days), self.time};

DateTime DateTime::add_duration(DateTime self, Duration span) =>
    DateTime::add_millis(self, span.seconds * 1000.0);

/// Signed difference `left - right`.
Duration DateTime::difference(DateTime left, DateTime right) {
    double days =
        (left.date.to_epoch_days() - right.date.to_epoch_days()) as double;
    double millis =
        (left.time.to_millis() - right.time.to_millis()) as double;
    return Duration::from_millis(days * 86400000.0 + millis);
}

DateTime DateTime::start_of_day(DateTime self) =>
    DateTime{self.date, TimeOfDay::midnight()};

DateTime DateTime::end_of_day(DateTime self) =>
    DateTime{self.date, TimeOfDay{23, 59, 59, 999}};

DateTime DateTime::with_date(DateTime self, Date date) =>
    DateTime{date, self.time};

DateTime DateTime::with_time(DateTime self, TimeOfDay time) =>
    DateTime{self.date, time};

int DateTime::compare(DateTime left, DateTime right) {
    int dateOrder = Date::compare(left.date, right.date);
    if (dateOrder != 0) {
        return dateOrder;
    }
    return TimeOfDay::compare(left.time, right.time);
}

DateTime DateTime::min(DateTime left, DateTime right) {
    if (DateTime::compare(left, right) <= 0) {
        return left;
    }
    return right;
}

DateTime DateTime::max(DateTime left, DateTime right) {
    if (DateTime::compare(left, right) >= 0) {
        return left;
    }
    return right;
}

/// `YYYY-MM-DDTHH:MM:SS`.
String DateTime::to_iso(DateTime self) {
    String dateText = self.date.to_iso();
    String timeText = self.time.to_iso();
    StringBuilder builder = StringBuilder::new();
    builder = builder_append_text(builder, dateText.c_str());
    builder = builder_append_char(builder, 'T');
    builder = builder_append_text(builder, timeText.c_str());
    return std::time::from_builder(builder);
}

/// `YYYY-MM-DDTHH:MM:SS.mmm`.
String DateTime::to_iso_millis(DateTime self) {
    String dateText = self.date.to_iso();
    String timeText = self.time.to_iso_millis();
    StringBuilder builder = StringBuilder::new();
    builder = builder_append_text(builder, dateText.c_str());
    builder = builder_append_char(builder, 'T');
    builder = builder_append_text(builder, timeText.c_str());
    return std::time::from_builder(builder);
}

/// RFC 3339 / ISO 8601 UTC form with a trailing `Z`.
String DateTime::to_rfc3339(DateTime self) {
    String isoText = self.to_iso();
    StringBuilder builder = StringBuilder::new();
    builder = builder_append_text(builder, isoText.c_str());
    builder = builder_append_char(builder, 'Z');
    return std::time::from_builder(builder);
}

String DateTime::to_string(DateTime self) => DateTime::to_iso(self);

/// Parse ISO 8601 date-time text. Accepted forms include `YYYY-MM-DD`,
/// `YYYY-MM-DDTHH:MM`, `YYYY-MM-DD HH:MM:SS`, optional fractional seconds,
/// and an optional `Z` or `+HH:MM` / `-HH:MM` offset. Offset-aware input is
/// normalized to UTC.
(DateTime, bool) DateTime::parse_iso(const char* text) {
    if (text == nullptr) {
        return (DateTime{}, false);
    }
    int length = std::string::length(text) as int;
    if (length < 10) {
        return (DateTime{}, false);
    }

    char[11] dateBuffer;
    int dateIndex = 0;
    while (dateIndex < 10) {
        dateBuffer[dateIndex] = text[dateIndex];
        dateIndex = dateIndex + 1;
    }
    dateBuffer[10] = '\0';
    auto (date, dateOk) = Date::parse_iso(&dateBuffer[0]);
    if (!dateOk) {
        return (DateTime{}, false);
    }

    if (length == 10) {
        return (DateTime{date, TimeOfDay::midnight()}, true);
    }
    if (text[10] != 'T' && text[10] != 't' && text[10] != ' ') {
        return (DateTime{}, false);
    }

    int timeStart = 11;
    int timeEnd = timeStart;
    while (timeEnd < length && text[timeEnd] != 'Z' &&
           text[timeEnd] != 'z' && text[timeEnd] != '+' &&
           text[timeEnd] != '-') {
        timeEnd = timeEnd + 1;
    }
    if (timeEnd == timeStart) {
        return (DateTime{}, false);
    }
    // A valid time is at most `HH:MM:SS.fffffffff` (18 characters). Reject
    // anything longer before copying into the fixed buffer.
    if (timeEnd - timeStart >= 32) {
        return (DateTime{}, false);
    }

    char[32] timeBuffer;
    int timeIndex = 0;
    while (timeStart + timeIndex < timeEnd) {
        timeBuffer[timeIndex] = text[timeStart + timeIndex];
        timeIndex = timeIndex + 1;
    }
    timeBuffer[timeIndex] = '\0';
    auto (time, timeOk) = TimeOfDay::parse_iso(&timeBuffer[0]);
    if (!timeOk) {
        return (DateTime{}, false);
    }

    int offsetMinutes = 0;
    if (timeEnd < length) {
        char marker = text[timeEnd];
        if (marker == 'Z' || marker == 'z') {
            if (timeEnd + 1 != length) {
                return (DateTime{}, false);
            }
        } else if (marker == '+' || marker == '-') {
            int sign = 1;
            if (marker == '-') {
                sign = -1;
            }
            int offsetStart = timeEnd + 1;
            int offsetLength = length - offsetStart;
            int offsetHours = 0;
            int offsetMins = 0;
            if (offsetLength == 5 && text[offsetStart + 2] == ':') {
                auto (hours, hoursOk) =
                    std::time::parse_digits(text, offsetStart, 2);
                auto (mins, minsOk) =
                    std::time::parse_digits(text, offsetStart + 3, 2);
                if (!hoursOk || !minsOk) {
                    return (DateTime{}, false);
                }
                offsetHours = hours;
                offsetMins = mins;
            } else if (offsetLength == 4) {
                auto (hours, hoursOk) =
                    std::time::parse_digits(text, offsetStart, 2);
                auto (mins, minsOk) =
                    std::time::parse_digits(text, offsetStart + 2, 2);
                if (!hoursOk || !minsOk) {
                    return (DateTime{}, false);
                }
                offsetHours = hours;
                offsetMins = mins;
            } else {
                return (DateTime{}, false);
            }
            if (offsetHours > 23 || offsetMins > 59) {
                return (DateTime{}, false);
            }
            offsetMinutes = sign * (offsetHours * 60 + offsetMins);
        } else {
            return (DateTime{}, false);
        }
    }

    DateTime result = DateTime{date, time};
    if (offsetMinutes != 0) {
        result = DateTime::add_minutes(result, -(offsetMinutes as double));
    }
    return (result, true);
}

(DateTime, bool) DateTime::parse(const char* text) =>
    DateTime::parse_iso(text);

(DateTime, bool) DateTime::from_iso(const char* text) =>
    DateTime::parse_iso(text);

// ---------------------------------------------------------------------------
// Operators
// ---------------------------------------------------------------------------

[[infix_operator]]
DateTime `+`(DateTime value, Duration span) =>
    DateTime::add_duration(value, span);

[[infix_operator]]
DateTime `-`(DateTime value, Duration span) =>
    DateTime::add_duration(value, Duration::negated(span));

[[infix_operator]]
Duration `-`(DateTime left, DateTime right) =>
    DateTime::difference(left, right);

[[infix_operator]]
bool `==`(DateTime left, DateTime right) =>
    DateTime::compare(left, right) == 0;

[[infix_operator]]
bool `!=`(DateTime left, DateTime right) =>
    DateTime::compare(left, right) != 0;

[[infix_operator]]
bool `<`(DateTime left, DateTime right) =>
    DateTime::compare(left, right) < 0;

[[infix_operator]]
bool `<=`(DateTime left, DateTime right) =>
    DateTime::compare(left, right) <= 0;

[[infix_operator]]
bool `>`(DateTime left, DateTime right) =>
    DateTime::compare(left, right) > 0;

[[infix_operator]]
bool `>=`(DateTime left, DateTime right) =>
    DateTime::compare(left, right) >= 0;
