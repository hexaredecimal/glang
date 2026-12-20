import std.prelude;
import std.low;
import std.result;

/// Pure Glang calendar, duration, and RFC 3339 timestamp utilities modeled on Go's `time`.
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

/// Return the current Unix wall-clock time in nanoseconds.
long std::time::now_nanos() =>
    std::low::asm<long>("time.Now().UnixNano()");

/// Return the 1-based calendar month number (`1..12`) for `m`.
int std::time::month_number(std::time::Month m) => (m as int) + 1;

/// Convert a 1-based calendar month number (`1..12`) into `std::time::Month`.
std::Result<std::time::Month> std::time::month_from_int(int m) {
    if ((1..12).is_inbounds(m) == false) {
        return err<std::time::Month>("time::month_from_int: month out of range 1..12");
    }
    int zero_based = m - 1;
    return ok(zero_based as std::time::Month);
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
