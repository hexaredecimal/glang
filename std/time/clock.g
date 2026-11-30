import std.time.prelude;
import std.time.date;
import std.time.time_of_day;
import std.time.datetime;
import std.time.duration;

[[cpp_include("ctime"), extern, c_abi]]
time_t time(time_t* timer);

/// Wall-clock access to the current UTC time. The C `time()` source has
/// one-second resolution; date-time values themselves keep milliseconds.
struct Clock {}

/// Seconds since 1970-01-01T00:00:00Z.
size_t Clock::epoch_seconds() {
    time_t current = time(nullptr);
    return current as size_t;
}

/// Milliseconds since the Unix epoch, at one-second resolution.
size_t Clock::epoch_millis() => Clock::epoch_seconds() * 1000;

/// Microseconds since the Unix epoch, at one-second resolution.
size_t Clock::epoch_micros() => Clock::epoch_seconds() * 1000000;

/// Nanoseconds since the Unix epoch, at one-second resolution.
size_t Clock::epoch_nanos() => Clock::epoch_seconds() * 1000000000;

/// Seconds since the Unix epoch as a double.
double Clock::epoch_seconds_f() => Clock::epoch_seconds() as double;

/// The current UTC date and time.
DateTime DateTime::now() =>
    DateTime::from_epoch_seconds(Clock::epoch_seconds());

DateTime DateTime::utc_now() => DateTime::now();

/// The current UTC date and time shifted by a fixed offset in minutes.
DateTime DateTime::now_at_offset(int offset_minutes) =>
    DateTime::add_minutes(DateTime::now(), offset_minutes as double);

/// The current UTC date.
Date Date::today() => DateTime::now().date;

Date Date::utc_today() => Date::today();

/// Time elapsed since a previous `Clock::epoch_seconds()` value.
Duration Clock::elapsed_since(size_t start_seconds) {
    double elapsed =
        (Clock::epoch_seconds() as double) - (start_seconds as double);
    return Duration::from_seconds(elapsed);
}
