import std.time.prelude;
import std.string.len;

// ---------------------------------------------------------------------------
// Integer and floating-point helpers
// ---------------------------------------------------------------------------

/// Floor division for signed integers. Unlike C++ `/`, this rounds towards
/// negative infinity, so `floor_div(-1, 12) == -1`.
int std::time::floor_div(int value, int divisor) {
    int quotient = value / divisor;
    int remainder = value % divisor;
    if (remainder != 0 && ((remainder < 0) != (divisor < 0))) {
        quotient = quotient - 1;
    }
    return quotient;
}

/// Floor modulo for signed integers. The result always has the sign of the
/// divisor, so `floor_mod(-1, 12) == 11`.
int std::time::floor_mod(int value, int divisor) {
    int remainder = value % divisor;
    if (remainder != 0 && ((remainder < 0) != (divisor < 0))) {
        remainder = remainder + divisor;
    }
    return remainder;
}

/// Floor a double into an integer-valued double. C++ truncation rounds
/// towards zero, which is wrong for negative day counts.
double std::time::floor_double(double value) {
    int truncated = value as int;
    if (value < 0.0 && (truncated as double) != value) {
        return (truncated - 1) as double;
    }
    return truncated as double;
}

/// Round a double to the nearest integer. Ties round away from zero.
int std::time::round_int(double value) {
    if (value >= 0.0) {
        return (value + 0.5) as int;
    }
    return (value - 0.5) as int;
}

int std::time::clamp_int(int value, int low, int high) {
    if (value < low) {
        return low;
    }
    if (value > high) {
        return high;
    }
    return value;
}

// ---------------------------------------------------------------------------
// Proleptic Gregorian calendar (Howard Hinnant's civil algorithms)
// ---------------------------------------------------------------------------

bool std::time::is_leap_year(int year) =>
    (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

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

int std::time::days_in_year(int year) {
    if (std::time::is_leap_year(year)) {
        return 366;
    }
    return 365;
}

/// Days since 1970-01-01 for a civil date. `month` must be in 1..12.
int std::time::days_from_civil(int year, int month, int day) {
    int adjustedYear = year;
    if (month <= 2) {
        adjustedYear = adjustedYear - 1;
    }
    int era = std::time::floor_div(adjustedYear, 400);
    int yearOfEra = adjustedYear - era * 400;
    int shiftedMonth = month + 9;
    if (month > 2) {
        shiftedMonth = month - 3;
    }
    int dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1;
    int dayOfEra =
        yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear;
    return era * 146097 + dayOfEra - 719468;
}

/// Civil date for a day count relative to 1970-01-01.
(int, int, int) std::time::civil_from_days(int days) {
    int shifted = days + 719468;
    int era = std::time::floor_div(shifted, 146097);
    int dayOfEra = shifted - era * 146097;
    int yearOfEra =
        (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 -
         dayOfEra / 146096) /
        365;
    int year = yearOfEra + era * 400;
    int dayOfYear =
        dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100);
    int shiftedMonth = (5 * dayOfYear + 2) / 153;
    int day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1;
    int month = shiftedMonth + 3;
    if (shiftedMonth >= 10) {
        month = shiftedMonth - 9;
    }
    if (month <= 2) {
        year = year + 1;
    }
    return (year, month, day);
}

/// Day of week for a day count, with Sunday == 0 and Saturday == 6.
int std::time::weekday_from_days(int days) =>
    std::time::floor_mod(days + 4, 7);

/// ISO day of week for a day count, with Monday == 1 and Sunday == 7.
int std::time::iso_weekday_from_days(int days) =>
    (std::time::weekday_from_days(days) + 6) % 7 + 1;

// ---------------------------------------------------------------------------
// Text parsing helpers shared by the date/time types
// ---------------------------------------------------------------------------

/// Parse `count` ASCII digits starting at `start`.
(int, bool) std::time::parse_digits(const char* text, int start, int count) {
    if (text == nullptr || count <= 0) {
        return (0, false);
    }
    int value = 0;
    int index = 0;
    while (index < count) {
        char current = text[start + index];
        if (current < '0' || current > '9') {
            return (0, false);
        }
        value = value * 10 + (current - '0') as int;
        index = index + 1;
    }
    return (value, true);
}

/// True when the text is exactly `count` digits followed by a NUL.
bool std::time::is_exact_digits(const char* text, int count) {
    if (text == nullptr) {
        return false;
    }
    if (std::string::length(text) != (count as ulong)) {
        return false;
    }
    int index = 0;
    while (index < count) {
        if (text[index] < '0' || text[index] > '9') {
            return false;
        }
        index = index + 1;
    }
    return true;
}
