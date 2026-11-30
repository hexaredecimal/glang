import std.time.prelude;
import std.time.calendar;
import std.time.format_util;
import std.time.date;
import std.time.time_of_day;
import std.time.datetime;
import std.time.duration;
import std.string.string;
import std.string.builder;

/// Format a date/time pair using `strftime`-style tokens:
///
///   %Y year (4 digits)          %m month (01-12)      %d day (01-31)
///   %H hour (00-23)             %M minute (00-59)     %S second (00-59)
///   %L millisecond (000-999)    %F YYYY-MM-DD         %T HH:MM:SS
///   %R HH:MM                    %D MM/DD/YY           %a short weekday
///   %A full weekday             %b short month        %B full month
///   %j day of year (001-366)    %w weekday (0-6)      %u ISO weekday (1-7)
///   %I 12-hour clock            %p AM/PM              %s Unix seconds
///   %z +0000                    %Z UTC                %% literal %
String std::time::format_parts(Date date, TimeOfDay time,
                               const char* pattern) {
    if (pattern == nullptr) {
        return String::new();
    }

    StringBuilder builder = StringBuilder::new();
    int index = 0;
    while (pattern[index] != '\0') {
        char current = pattern[index];
        if (current != '%') {
            builder = builder_append_char(builder, current);
            index = index + 1;
            continue;
        }

        index = index + 1;
        char token = pattern[index];
        if (token == '\0') {
            builder = builder_append_char(builder, '%');
            break;
        }
        index = index + 1;

        if (token == '%') {
            builder = builder_append_char(builder, '%');
        } else if (token == 'Y') {
            if (date.year < 0) {
                builder = builder_append_char(builder, '-');
                builder = std::time::append_padded_int(builder, -date.year, 4);
            } else {
                builder = std::time::append_padded_int(builder, date.year, 4);
            }
        } else if (token == 'y') {
            builder = std::time::append_padded_int(
                builder, std::time::floor_mod(date.year, 100), 2);
        } else if (token == 'm') {
            builder = std::time::append_padded_int(builder, date.month, 2);
        } else if (token == 'd') {
            builder = std::time::append_padded_int(builder, date.day, 2);
        } else if (token == 'H') {
            builder = std::time::append_padded_int(builder, time.hour, 2);
        } else if (token == 'M') {
            builder = std::time::append_padded_int(builder, time.minute, 2);
        } else if (token == 'S') {
            builder = std::time::append_padded_int(builder, time.second, 2);
        } else if (token == 'L') {
            builder =
                std::time::append_padded_int(builder, time.millisecond, 3);
        } else if (token == 'I') {
            builder = std::time::append_padded_int(builder, time.hour12(), 2);
        } else if (token == 'p') {
            if (time.is_pm()) {
                builder = builder_append_text(builder, "PM");
            } else {
                builder = builder_append_text(builder, "AM");
            }
        } else if (token == 'F') {
            String dateText = date.to_iso();
            builder = builder_append_text(builder, dateText.c_str());
        } else if (token == 'T') {
            String timeText = time.to_iso();
            builder = builder_append_text(builder, timeText.c_str());
        } else if (token == 'R') {
            builder = std::time::append_padded_int(builder, time.hour, 2);
            builder = builder_append_char(builder, ':');
            builder = std::time::append_padded_int(builder, time.minute, 2);
        } else if (token == 'D') {
            builder = std::time::append_padded_int(builder, date.month, 2);
            builder = builder_append_char(builder, '/');
            builder = std::time::append_padded_int(builder, date.day, 2);
            builder = builder_append_char(builder, '/');
            builder = std::time::append_padded_int(
                builder, std::time::floor_mod(date.year, 100), 2);
        } else if (token == 'a') {
            builder =
                builder_append_text(builder, date.weekday_name_short());
        } else if (token == 'A') {
            builder = builder_append_text(builder, date.weekday_name());
        } else if (token == 'b') {
            builder = builder_append_text(builder, date.month_name_short());
        } else if (token == 'B') {
            builder = builder_append_text(builder, date.month_name());
        } else if (token == 'j') {
            builder =
                std::time::append_padded_int(builder, date.day_of_year(), 3);
        } else if (token == 'w') {
            builder = std::time::append_int(builder, date.weekday());
        } else if (token == 'u') {
            builder = std::time::append_int(builder, date.iso_weekday());
        } else if (token == 's') {
            DateTime value = DateTime{date, time};
            builder =
                std::time::append_size_t(builder, value.to_epoch_seconds());
        } else if (token == 'z') {
            builder = builder_append_text(builder, "+0000");
        } else if (token == 'Z') {
            builder = builder_append_text(builder, "UTC");
        } else if (token == 'n') {
            builder = builder_append_char(builder, '\n');
        } else if (token == 't') {
            builder = builder_append_char(builder, '\t');
        } else {
            builder = builder_append_char(builder, '%');
            builder = builder_append_char(builder, token);
        }
    }

    return std::time::from_builder(builder);
}

String Date::format(Date self, const char* pattern) =>
    std::time::format_parts(self, TimeOfDay::midnight(), pattern);

String TimeOfDay::format(TimeOfDay self, const char* pattern) =>
    std::time::format_parts(Date{1970, 1, 1}, self, pattern);

String DateTime::format(DateTime self, const char* pattern) =>
    std::time::format_parts(self.date, self.time, pattern);

String format_date(Date value, const char* pattern) =>
    Date::format(value, pattern);

String format_time(TimeOfDay value, const char* pattern) =>
    TimeOfDay::format(value, pattern);

String format_datetime(DateTime value, const char* pattern) =>
    DateTime::format(value, pattern);
