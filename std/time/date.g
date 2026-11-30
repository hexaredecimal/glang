import std.time.prelude;
import std.time.calendar;
import std.time.format_util;
import std.string.string;
import std.string.builder;
import std.string.len;

/// A calendar date in the proleptic Gregorian calendar. Values produced by
/// `Date::new` are normalized, so `Date::new(2024, 13, 1)` is 2025-01-01.
struct Date {
    int year;
    int month;
    int day;
}

/// Construct a normalized date. Out-of-range months and days carry into
/// neighbouring months and years.
Date Date::new(int year, int month, int day) {
    int totalMonths = year * 12 + (month - 1);
    int normalizedYear = std::time::floor_div(totalMonths, 12);
    int normalizedMonth = std::time::floor_mod(totalMonths, 12) + 1;
    int days = std::time::days_from_civil(normalizedYear, normalizedMonth, 1) +
               day - 1;
    return Date::from_epoch_days(days);
}

Date Date::from_ymd(int year, int month, int day) =>
    Date::new(year, month, day);

/// Construct a date from a day count relative to 1970-01-01.
Date Date::from_epoch_days(int days) {
    auto (year, month, day) = std::time::civil_from_days(days);
    return Date{year, month, day};
}

/// Day count relative to 1970-01-01. Dates before the epoch are negative.
int Date::to_epoch_days(Date self) =>
    std::time::days_from_civil(self.year, self.month, self.day);

/// True when the stored fields form a real calendar date.
bool Date::is_valid(Date self) {
    if (self.month < 1 || self.month > 12) {
        return false;
    }
    if (self.day < 1) {
        return false;
    }
    return self.day <= std::time::days_in_month(self.year, self.month);
}

bool Date::is_leap_year(int year) => std::time::is_leap_year(year);
int Date::days_in_month(int year, int month) =>
    std::time::days_in_month(year, month);
int Date::days_in_year(int year) => std::time::days_in_year(year);

/// 1-based day of the year.
int Date::day_of_year(Date self) {
    int firstDay = std::time::days_from_civil(self.year, 1, 1);
    return self.to_epoch_days() - firstDay + 1;
}

/// Day of week with Sunday == 0 and Saturday == 6.
int Date::weekday(Date self) =>
    std::time::weekday_from_days(self.to_epoch_days());

/// ISO day of week with Monday == 1 and Sunday == 7.
int Date::iso_weekday(Date self) =>
    std::time::iso_weekday_from_days(self.to_epoch_days());

const char* Date::weekday_name(Date self) {
    int value = self.weekday();
    if (value == 0) {
        return "Sunday";
    }
    if (value == 1) {
        return "Monday";
    }
    if (value == 2) {
        return "Tuesday";
    }
    if (value == 3) {
        return "Wednesday";
    }
    if (value == 4) {
        return "Thursday";
    }
    if (value == 5) {
        return "Friday";
    }
    if (value == 6) {
        return "Saturday";
    }
    return "";
}

const char* Date::weekday_name_short(Date self) {
    int value = self.weekday();
    if (value == 0) {
        return "Sun";
    }
    if (value == 1) {
        return "Mon";
    }
    if (value == 2) {
        return "Tue";
    }
    if (value == 3) {
        return "Wed";
    }
    if (value == 4) {
        return "Thu";
    }
    if (value == 5) {
        return "Fri";
    }
    if (value == 6) {
        return "Sat";
    }
    return "";
}

const char* Date::month_name(Date self) {
    if (self.month == 1) {
        return "January";
    }
    if (self.month == 2) {
        return "February";
    }
    if (self.month == 3) {
        return "March";
    }
    if (self.month == 4) {
        return "April";
    }
    if (self.month == 5) {
        return "May";
    }
    if (self.month == 6) {
        return "June";
    }
    if (self.month == 7) {
        return "July";
    }
    if (self.month == 8) {
        return "August";
    }
    if (self.month == 9) {
        return "September";
    }
    if (self.month == 10) {
        return "October";
    }
    if (self.month == 11) {
        return "November";
    }
    if (self.month == 12) {
        return "December";
    }
    return "";
}

const char* Date::month_name_short(Date self) {
    if (self.month == 1) {
        return "Jan";
    }
    if (self.month == 2) {
        return "Feb";
    }
    if (self.month == 3) {
        return "Mar";
    }
    if (self.month == 4) {
        return "Apr";
    }
    if (self.month == 5) {
        return "May";
    }
    if (self.month == 6) {
        return "Jun";
    }
    if (self.month == 7) {
        return "Jul";
    }
    if (self.month == 8) {
        return "Aug";
    }
    if (self.month == 9) {
        return "Sep";
    }
    if (self.month == 10) {
        return "Oct";
    }
    if (self.month == 11) {
        return "Nov";
    }
    if (self.month == 12) {
        return "Dec";
    }
    return "";
}

Date Date::add_days(Date self, int days) =>
    Date::from_epoch_days(self.to_epoch_days() + days);

/// Add months, clamping the day to the last day of the target month.
Date Date::add_months(Date self, int months) {
    int totalMonths = self.year * 12 + (self.month - 1) + months;
    int year = std::time::floor_div(totalMonths, 12);
    int month = std::time::floor_mod(totalMonths, 12) + 1;
    int day = self.day;
    int maximum = std::time::days_in_month(year, month);
    if (day > maximum) {
        day = maximum;
    }
    return Date{year, month, day};
}

/// Add years, mapping 29 February to 28 February in non-leap years.
Date Date::add_years(Date self, int years) =>
    Date::add_months(self, years * 12);

/// Days from `from` to `to`. The result is negative when `to` is earlier.
int Date::days_between(Date from, Date to) =>
    to.to_epoch_days() - from.to_epoch_days();

int Date::compare(Date left, Date right) {
    int leftValue = left.to_epoch_days();
    int rightValue = right.to_epoch_days();
    if (leftValue < rightValue) {
        return -1;
    }
    if (leftValue > rightValue) {
        return 1;
    }
    return 0;
}

Date Date::min(Date left, Date right) {
    if (left.to_epoch_days() <= right.to_epoch_days()) {
        return left;
    }
    return right;
}

Date Date::max(Date left, Date right) {
    if (left.to_epoch_days() >= right.to_epoch_days()) {
        return left;
    }
    return right;
}

/// `YYYY-MM-DD`.
String Date::to_iso(Date self) {
    StringBuilder builder = StringBuilder::new();
    if (self.year < 0) {
        builder = builder_append_char(builder, '-');
        builder = std::time::append_padded_int(builder, -self.year, 4);
    } else {
        builder = std::time::append_padded_int(builder, self.year, 4);
    }
    builder = builder_append_char(builder, '-');
    builder = std::time::append_padded_int(builder, self.month, 2);
    builder = builder_append_char(builder, '-');
    builder = std::time::append_padded_int(builder, self.day, 2);
    return std::time::from_builder(builder);
}

String Date::to_string(Date self) => Date::to_iso(self);

/// Parse a strict `YYYY-MM-DD` date.
(Date, bool) Date::parse_iso(const char* text) {
    if (text == nullptr) {
        return (Date{}, false);
    }
    if (std::string::length(text) != 10) {
        return (Date{}, false);
    }
    if (text[4] != '-' || text[7] != '-') {
        return (Date{}, false);
    }
    auto (year, yearOk) = std::time::parse_digits(text, 0, 4);
    auto (month, monthOk) = std::time::parse_digits(text, 5, 2);
    auto (day, dayOk) = std::time::parse_digits(text, 8, 2);
    if (!yearOk || !monthOk || !dayOk) {
        return (Date{}, false);
    }
    Date result = Date{year, month, day};
    if (!result.is_valid()) {
        return (Date{}, false);
    }
    return (result, true);
}

(Date, bool) Date::parse(const char* text) => Date::parse_iso(text);
(Date, bool) Date::from_iso(const char* text) => Date::parse_iso(text);

// ---------------------------------------------------------------------------
// Operators
// ---------------------------------------------------------------------------

[[infix_operator]]
Date `+`(Date date, int days) => Date::add_days(date, days);

[[infix_operator]]
Date `+`(int days, Date date) => Date::add_days(date, days);

[[infix_operator]]
Date `-`(Date date, int days) => Date::add_days(date, -days);

[[infix_operator]]
int `-`(Date left, Date right) => right.days_between(left);

[[infix_operator]]
bool `==`(Date left, Date right) =>
    left.to_epoch_days() == right.to_epoch_days();

[[infix_operator]]
bool `!=`(Date left, Date right) =>
    left.to_epoch_days() != right.to_epoch_days();

[[infix_operator]]
bool `<`(Date left, Date right) =>
    left.to_epoch_days() < right.to_epoch_days();

[[infix_operator]]
bool `<=`(Date left, Date right) =>
    left.to_epoch_days() <= right.to_epoch_days();

[[infix_operator]]
bool `>`(Date left, Date right) =>
    left.to_epoch_days() > right.to_epoch_days();

[[infix_operator]]
bool `>=`(Date left, Date right) =>
    left.to_epoch_days() >= right.to_epoch_days();
