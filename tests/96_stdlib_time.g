// Regression Test 96: The std.time date and time library.
//
// Covers proleptic Gregorian calendar math, date/time normalization, epoch
// conversions, arithmetic, ISO parsing/formatting, strftime-style formatting,
// and the wall clock.
//
// Run:
//   build\gcli.exe build tests\96_stdlib_time.g --cpp -o build\test96.cpp
//   g++ -std=c++26 -Wno-write-strings -Wno-attributes -fpermissive build\test96.cpp -o build\test96.exe
//   build\test96.exe

import std.time;
import std.lib;

void expect(bool condition, int code) {
  if (!condition) std::exit(code);
}

double absolute(double value) {
  if (value < 0.0) {
    return -value;
  }
  return value;
}

void expect_near(double actual, double expected, int code) {
  if (absolute(actual - expected) > 0.000001) std::exit(code);
}

void main() {
  // -------------------------------------------------------------------------
  // Calendar helpers
  // -------------------------------------------------------------------------
  expect(std::time::floor_div(-1, 12) == -1 &&
         std::time::floor_div(13, 12) == 1 &&
         std::time::floor_div(-13, 12) == -2, 1);
  expect(std::time::floor_mod(-1, 12) == 11 &&
         std::time::floor_mod(-13, 12) == 11 &&
         std::time::floor_mod(13, 12) == 1, 2);
  expect(std::time::floor_double(-0.5) == -1.0 &&
         std::time::floor_double(2.9) == 2.0 &&
         std::time::floor_double(-2.0) == -2.0, 3);
  expect(std::time::round_int(2.5) == 3 &&
         std::time::round_int(-2.5) == -3 &&
         std::time::round_int(2.4) == 2, 4);
  expect(std::time::clamp_int(5, 1, 3) == 3 &&
         std::time::clamp_int(-5, 1, 3) == 1 &&
         std::time::clamp_int(2, 1, 3) == 2, 5);
  expect(std::time::is_leap_year(2000) &&
         !std::time::is_leap_year(1900) &&
         std::time::is_leap_year(2024) &&
         !std::time::is_leap_year(2023), 6);
  expect(std::time::days_in_month(2024, 2) == 29 &&
         std::time::days_in_month(2023, 2) == 28 &&
         std::time::days_in_month(2024, 4) == 30 &&
         std::time::days_in_month(2024, 1) == 31 &&
         std::time::days_in_month(2024, 13) == 0, 7);
  expect(std::time::days_in_year(2024) == 366 &&
         std::time::days_in_year(2023) == 365, 8);
  expect(std::time::days_from_civil(1970, 1, 1) == 0 &&
         std::time::days_from_civil(1969, 12, 31) == -1 &&
         std::time::days_from_civil(2000, 1, 1) == 10957, 9);

  auto (civilYear, civilMonth, civilDay) =
      std::time::civil_from_days(19782);
  expect(civilYear == 2024 && civilMonth == 2 && civilDay == 29, 10);
  auto (epochYear, epochMonth, epochDay) = std::time::civil_from_days(0);
  expect(epochYear == 1970 && epochMonth == 1 && epochDay == 1, 11);
  auto (oldYear, oldMonth, oldDay) = std::time::civil_from_days(-1);
  expect(oldYear == 1969 && oldMonth == 12 && oldDay == 31, 12);

  expect(std::time::weekday_from_days(0) == 4 &&
         std::time::iso_weekday_from_days(0) == 4 &&
         std::time::weekday_from_days(-1) == 3, 13);
  expect(std::time::weekday_from_days(3) == 0 &&
         std::time::iso_weekday_from_days(3) == 7, 14);

  auto (digits, digitsOk) = std::time::parse_digits("123", 0, 3);
  expect(digitsOk && digits == 123, 15);
  auto (badDigits, badDigitsOk) = std::time::parse_digits("12x", 0, 3);
  expect(!badDigitsOk && badDigits == 0, 16);
  expect(std::time::is_exact_digits("123", 3) &&
         !std::time::is_exact_digits("123", 4) &&
         !std::time::is_exact_digits("12x", 3) &&
         !std::time::is_exact_digits(nullptr, 3), 17);

  // -------------------------------------------------------------------------
  // Date
  // -------------------------------------------------------------------------
  Date leapDay = Date::new(2024, 2, 29);
  expect(leapDay.is_valid(), 18);
  Date invalidLeap = Date{2023, 2, 29};
  Date invalidMonth = Date{2024, 13, 1};
  Date invalidZeroMonth = Date{2024, 0, 1};
  Date invalidZeroDay = Date{2024, 1, 0};
  Date invalidApril = Date{2024, 4, 31};
  expect(!invalidLeap.is_valid() && !invalidMonth.is_valid() &&
         !invalidZeroMonth.is_valid() && !invalidZeroDay.is_valid() &&
         !invalidApril.is_valid(), 19);

  expect(Date::new(2023, 13, 1).to_iso() == "2024-01-01" &&
         Date::new(2024, 2, 30).to_iso() == "2024-03-01" &&
         Date::new(2024, 0, 1).to_iso() == "2023-12-01", 20);
  expect(Date::from_ymd(2024, 2, 29) == leapDay, 21);
  expect(leapDay.to_epoch_days() == 19782 &&
         Date::new(1970, 1, 1).to_epoch_days() == 0 &&
         Date::new(1969, 12, 31).to_epoch_days() == -1, 22);
  expect(Date::from_epoch_days(19782).to_iso() == "2024-02-29" &&
         Date::from_epoch_days(0).to_iso() == "1970-01-01" &&
         Date::from_epoch_days(-1).to_iso() == "1969-12-31", 23);

  expect(leapDay.day_of_year() == 60 &&
         Date::new(2024, 1, 1).day_of_year() == 1 &&
         Date::new(2023, 12, 31).day_of_year() == 365 &&
         Date::new(2024, 12, 31).day_of_year() == 366, 24);
  expect(leapDay.weekday() == 4 &&
         leapDay.weekday_name() == "Thursday" &&
         leapDay.weekday_name_short() == "Thu", 25);
  expect(Date::new(2024, 3, 3).weekday() == 0 &&
         Date::new(2024, 3, 3).weekday_name() == "Sunday" &&
         Date::new(2024, 3, 3).iso_weekday() == 7 &&
         Date::new(2024, 3, 4).iso_weekday() == 1, 26);
  expect(leapDay.month_name() == "February" &&
         leapDay.month_name_short() == "Feb", 27);

  expect(leapDay.add_days(1).to_iso() == "2024-03-01" &&
         leapDay.add_days(-1).to_iso() == "2024-02-28", 28);
  expect((leapDay + 1).to_iso() == "2024-03-01" &&
         (1 + leapDay).to_iso() == "2024-03-01" &&
         (leapDay - 1).to_iso() == "2024-02-28", 29);

  Date januaryEnd = Date::new(2024, 1, 31);
  expect(januaryEnd.add_months(1).to_iso() == "2024-02-29" &&
         januaryEnd.add_months(13).to_iso() == "2025-02-28" &&
         Date::new(2024, 3, 31).add_months(-1).to_iso() == "2024-02-29",
         30);
  expect(leapDay.add_years(1).to_iso() == "2025-02-28" &&
         leapDay.add_years(4).to_iso() == "2028-02-29", 31);

  expect(Date::days_between(Date::new(2024, 1, 1),
                            Date::new(2024, 12, 31)) == 365 &&
         Date::days_between(Date::new(2024, 12, 31),
                            Date::new(2024, 1, 1)) == -365, 32);
  expect(Date::new(2024, 12, 31) - Date::new(2024, 1, 1) == 365, 33);
  expect(Date::compare(Date::new(2024, 1, 1), Date::new(2024, 1, 2)) < 0 &&
         Date::compare(leapDay, Date::new(2024, 2, 29)) == 0 &&
         Date::compare(Date::new(2024, 1, 2), Date::new(2024, 1, 1)) > 0,
         34);

  Date earlyDate = Date::new(2024, 1, 1);
  Date lateDate = Date::new(2024, 12, 31);
  expect(earlyDate < lateDate && lateDate > earlyDate &&
         earlyDate <= earlyDate && earlyDate >= earlyDate &&
         earlyDate == Date::new(2024, 1, 1) && earlyDate != lateDate, 35);
  expect(Date::min(earlyDate, lateDate) == earlyDate &&
         Date::max(earlyDate, lateDate) == lateDate, 36);
  expect(leapDay.to_string() == leapDay.to_iso(), 37);

  auto (parsedDate, parsedDateOk) = Date::parse_iso("2024-02-29");
  expect(parsedDateOk && parsedDate == leapDay, 38);
  auto (parsedDateAlias, parsedDateAliasOk) = Date::parse("2024-02-29");
  auto (parsedDateFrom, parsedDateFromOk) = Date::from_iso("2024-02-29");
  expect(parsedDateAliasOk && parsedDateAlias == leapDay &&
         parsedDateFromOk && parsedDateFrom == leapDay, 39);

  auto (badDate1, badDate1Ok) = Date::parse_iso("2024-02-30");
  auto (badDate2, badDate2Ok) = Date::parse_iso("2024-2-29");
  auto (badDate3, badDate3Ok) = Date::parse_iso("2024/02/29");
  auto (badDate4, badDate4Ok) = Date::parse_iso("2024-02-29x");
  auto (nullDate, nullDateOk) = Date::parse_iso(nullptr);
  expect(!badDate1Ok && !badDate2Ok && !badDate3Ok && !badDate4Ok &&
         !nullDateOk && nullDate.to_iso() == "0000-00-00", 40);

  expect(leapDay.format("%Y-%m-%d") == "2024-02-29" &&
         leapDay.format("%F") == "2024-02-29" &&
         leapDay.format("%A") == "Thursday" &&
         format_date(leapDay, "%a %b %d") == "Thu Feb 29", 41);

  // -------------------------------------------------------------------------
  // TimeOfDay
  // -------------------------------------------------------------------------
  TimeOfDay sampleTime = TimeOfDay::new(12, 34, 56, 789);
  expect(sampleTime.hour == 12 && sampleTime.minute == 34 &&
         sampleTime.second == 56 && sampleTime.millisecond == 789, 42);
  expect(sampleTime.to_iso() == "12:34:56" &&
         sampleTime.to_iso_millis() == "12:34:56.789" &&
         sampleTime.to_string() == "12:34:56", 43);
  expect(TimeOfDay::midnight().to_iso_millis() == "00:00:00.000" &&
         TimeOfDay::noon().to_iso() == "12:00:00", 44);

  expect(TimeOfDay::new(25, 0, 0, 0).to_iso() == "01:00:00" &&
         TimeOfDay::new(0, 0, 0, -1).to_iso_millis() == "23:59:59.999" &&
         TimeOfDay::new(12, 0, 0, 1500).to_iso_millis() ==
             "12:00:01.500", 45);
  expect(TimeOfDay::from_millis(86400000).to_iso() == "00:00:00" &&
         TimeOfDay::from_millis(-1).to_iso_millis() == "23:59:59.999",
         46);
  expect(TimeOfDay::from_seconds(3661).to_iso() == "01:01:01", 47);
  expect(sampleTime.to_millis() == 45296789 &&
         sampleTime.to_seconds() == 45296, 48);

  expect(sampleTime.is_valid(), 49);
  TimeOfDay invalidHour = TimeOfDay{24, 0, 0, 0};
  TimeOfDay invalidMinute = TimeOfDay{0, 60, 0, 0};
  TimeOfDay invalidSecond = TimeOfDay{0, 0, 60, 0};
  TimeOfDay invalidMillis = TimeOfDay{0, 0, 0, 1000};
  expect(!invalidHour.is_valid() && !invalidMinute.is_valid() &&
         !invalidSecond.is_valid() && !invalidMillis.is_valid(), 50);

  expect(TimeOfDay::new(11, 59, 0, 0).is_am() &&
         TimeOfDay::new(12, 0, 0, 0).is_pm(), 51);
  expect(TimeOfDay::midnight().hour12() == 12 &&
         TimeOfDay::noon().hour12() == 12 &&
         TimeOfDay::new(13, 0, 0, 0).hour12() == 1, 52);

  expect(sampleTime.add_millis(250).to_iso_millis() ==
             "12:34:57.039" &&
         sampleTime.add_seconds(30).to_iso_millis() ==
             "12:35:26.789", 53);
  expect(sampleTime.add_minutes(30).to_iso_millis() ==
             "13:04:56.789" &&
         sampleTime.add_hours(12).to_iso_millis() ==
             "00:34:56.789" &&
         sampleTime.add_hours(24) == sampleTime, 54);

  TimeOfDay laterTime = TimeOfDay::new(13, 0, 0, 0);
  expect(TimeOfDay::compare(sampleTime, laterTime) < 0 &&
         TimeOfDay::compare(sampleTime, sampleTime) == 0 &&
         TimeOfDay::compare(laterTime, sampleTime) > 0, 55);
  expect(TimeOfDay::min(sampleTime, laterTime) == sampleTime &&
         TimeOfDay::max(sampleTime, laterTime) == laterTime, 56);
  expect(sampleTime < laterTime && laterTime > sampleTime &&
         sampleTime <= sampleTime && sampleTime >= sampleTime &&
         sampleTime == TimeOfDay::new(12, 34, 56, 789) &&
         sampleTime != laterTime, 57);

  auto (timeHM, timeHMOk) = TimeOfDay::parse_iso("12:34");
  expect(timeHMOk && timeHM.to_iso_millis() == "12:34:00.000", 58);
  auto (timeHMS, timeHMSOk) = TimeOfDay::parse_iso("12:34:56");
  expect(timeHMSOk && timeHMS.to_iso() == "12:34:56", 59);
  auto (timeFraction, timeFractionOk) =
      TimeOfDay::parse_iso("12:34:56.789");
  auto (timeHalf, timeHalfOk) = TimeOfDay::parse_iso("12:34:56.5");
  auto (timeMicro, timeMicroOk) =
      TimeOfDay::parse_iso("12:34:56.123456");
  expect(timeFractionOk && timeFraction == sampleTime &&
         timeHalfOk && timeHalf.millisecond == 500 &&
         timeMicroOk && timeMicro.millisecond == 123, 60);
  auto (timeTruncated, timeTruncatedOk) =
      TimeOfDay::parse_iso("12:34:56.9999");
  auto (timeMax, timeMaxOk) =
      TimeOfDay::parse_iso("23:59:59.999999999");
  expect(timeTruncatedOk && timeTruncated.millisecond == 999 &&
         timeMaxOk && timeMax.millisecond == 999 && timeMax.is_valid(),
         61);

  auto (badTime1, badTime1Ok) = TimeOfDay::parse_iso("24:00");
  auto (badTime2, badTime2Ok) = TimeOfDay::parse_iso("12:60");
  auto (badTime3, badTime3Ok) = TimeOfDay::parse_iso("12:34:60");
  auto (badTime4, badTime4Ok) = TimeOfDay::parse_iso("12:34:56.");
  auto (badTime5, badTime5Ok) =
      TimeOfDay::parse_iso("12:34:56.1234567890");
  auto (badTime6, badTime6Ok) = TimeOfDay::parse_iso("ab:cd");
  auto (badTime7, badTime7Ok) = TimeOfDay::parse_iso("12");
  auto (badTime8, badTime8Ok) = TimeOfDay::parse_iso("12:34:56x");
  auto (nullTime, nullTimeOk) = TimeOfDay::parse_iso(nullptr);
  expect(!badTime1Ok && !badTime2Ok && !badTime3Ok && !badTime4Ok &&
         !badTime5Ok && !badTime6Ok && !badTime7Ok && !badTime8Ok &&
         !nullTimeOk && nullTime.to_iso() == "00:00:00", 62);

  expect(sampleTime.format("%H:%M:%S") == "12:34:56" &&
         sampleTime.format("%H:%M:%S.%L") == "12:34:56.789" &&
         format_time(sampleTime, "%R") == "12:34", 63);
  expect(TimeOfDay::noon().format("%I %p") == "12 PM" &&
         TimeOfDay::new(0, 30, 0, 0).format("%I %p") == "12 AM" &&
         TimeOfDay::new(13, 5, 0, 0).format("%I %p") == "01 PM", 64);

  // -------------------------------------------------------------------------
  // Duration
  // -------------------------------------------------------------------------
  expect_near(Duration::from_seconds(1.5).in_seconds(), 1.5, 65);
  expect_near(Duration::from_milliseconds(1500).in_seconds(), 1.5, 66);
  expect(Duration::from_millis(1500) ==
             Duration::from_milliseconds(1500), 67);
  expect_near(Duration::from_microseconds(2500000).in_seconds(), 2.5,
              68);
  expect_near(Duration::from_nanoseconds(500000000).in_seconds(), 0.5,
              69);
  expect_near(Duration::from_minutes(90).in_hours(), 1.5, 70);
  expect_near(Duration::from_hours(2).in_minutes(), 120.0, 71);
  expect_near(Duration::from_days(2).in_hours(), 48.0, 72);
  expect_near(Duration::from_weeks(2).in_days(), 14.0, 73);

  Duration sampleDuration = Duration::from_milliseconds(1500);
  expect_near(sampleDuration.in_milliseconds(), 1500.0, 74);
  expect_near(sampleDuration.in_microseconds(), 1500000.0, 75);
  expect_near(sampleDuration.in_nanoseconds(), 1500000000.0, 76);
  expect_near(Duration::from_days(7).in_weeks(), 1.0, 77);

  expect(Duration::zero().is_zero() &&
         !Duration::zero().is_negative() &&
         !Duration::zero().is_positive(), 78);
  expect(Duration::from_seconds(-2.0).is_negative() &&
         Duration::from_seconds(2.0).is_positive(), 79);
  expect(Duration::from_seconds(-2.0).abs() ==
             Duration::from_seconds(2.0) &&
         Duration::from_seconds(2.0).negated() ==
             Duration::from_seconds(-2.0), 80);

  Duration one = Duration::from_seconds(1.0);
  Duration five = Duration::from_seconds(5.0);
  Duration ten = Duration::from_seconds(10.0);
  expect(Duration::min(ten, five) == five &&
         Duration::max(ten, five) == ten &&
         Duration::clamp(ten, one, five) == five &&
         Duration::clamp(Duration::zero(), one, five) == one, 81);
  expect(one.multiplied(3.0) == Duration::from_seconds(3.0) &&
         ten.divided(2.0) == five, 82);

  expect(one + five == Duration::from_seconds(6.0) &&
         five - one == Duration::from_seconds(4.0), 83);
  expect(-five == Duration::from_seconds(-5.0), 84);
  expect(five * 2.0 == ten && 2.0 * five == ten, 85);
  expect(ten / 2.0 == five, 86);
  expect_near(ten / five, 2.0, 87);
  expect(one < five && five > one && one <= one && one >= one &&
         one == Duration::from_seconds(1.0) &&
         one != five, 88);

  expect(Duration::zero().to_iso() == "PT0S", 89);
  expect(Duration::from_minutes(90).to_iso() == "PT1H30M", 90);
  expect((Duration::from_days(2) + Duration::from_hours(4)).to_iso() ==
             "P2DT4H", 91);
  expect(Duration::from_days(1).to_iso() == "P1D" &&
         Duration::from_hours(1).to_iso() == "PT1H" &&
         Duration::from_seconds(5).to_iso() == "PT5S", 92);
  expect(Duration::from_seconds(0.25).to_iso() == "PT0.250S" &&
         Duration::from_seconds(1.5).to_iso() == "PT1.500S", 93);
  expect(Duration::from_seconds(-300).to_iso() == "-PT5M" &&
         Duration::from_seconds(-1.5).to_iso() == "-PT1.500S", 94);
  expect(Duration::from_seconds(1.9999).to_iso() == "PT2S" &&
         Duration::from_seconds(59.9999).to_iso() == "PT1M" &&
         Duration::from_seconds(86399.9999).to_iso() == "P1D", 95);
  expect(Duration::from_minutes(90).to_string() ==
             Duration::from_minutes(90).to_iso(), 96);

  // -------------------------------------------------------------------------
  // DateTime
  // -------------------------------------------------------------------------
  DateTime sampleDateTime = DateTime::new(2024, 2, 29, 12, 34, 56, 789);
  expect(sampleDateTime.date == leapDay &&
         sampleDateTime.time == sampleTime, 97);
  expect(sampleDateTime.to_iso() == "2024-02-29T12:34:56" &&
         sampleDateTime.to_iso_millis() ==
             "2024-02-29T12:34:56.789" &&
         sampleDateTime.to_string() == "2024-02-29T12:34:56", 98);
  expect(sampleDateTime.to_rfc3339() == "2024-02-29T12:34:56Z", 99);
  expect(DateTime::from_date_time(leapDay, sampleTime) ==
             sampleDateTime &&
         DateTime::from_date(leapDay).to_iso() ==
             "2024-02-29T00:00:00", 100);
  expect(sampleDateTime.is_valid(), 101);
  DateTime invalidDateTime =
      DateTime{invalidMonth, TimeOfDay::midnight()};
  expect(!invalidDateTime.is_valid(), 102);

  expect(DateTime::new(2024, 12, 31, 24, 0, 0, 0).to_iso() ==
             "2025-01-01T00:00:00" &&
         DateTime::new(2024, 1, 1, -1, 0, 0, 0).to_iso() ==
             "2023-12-31T23:00:00", 103);
  expect(DateTime::new(2024, 2, 29, 12, 0, 0, 1500).to_iso_millis() ==
             "2024-02-29T12:00:01.500", 104);

  expect(sampleDateTime.to_epoch_seconds() == 1709210096 &&
         sampleDateTime.to_epoch_millis() == 1709210096789, 105);
  expect_near(sampleDateTime.to_unix_seconds(), 1709210096.789, 106);
  expect(DateTime::from_epoch_seconds(0).to_iso() ==
             "1970-01-01T00:00:00" &&
         DateTime::from_epoch_seconds(86400).to_iso() ==
             "1970-01-02T00:00:00", 107);
  expect(DateTime::from_epoch_seconds(1709210096).to_iso() ==
             "2024-02-29T12:34:56", 108);
  expect(DateTime::from_epoch_millis(1709210096789).to_iso_millis() ==
             "2024-02-29T12:34:56.789" &&
         DateTime::from_epoch_millis(86400123).to_iso_millis() ==
             "1970-01-02T00:00:00.123", 109);
  expect(DateTime::from_unix_seconds(-0.5).to_iso_millis() ==
             "1969-12-31T23:59:59.500" &&
         DateTime::from_unix_seconds(0.25).to_iso_millis() ==
             "1970-01-01T00:00:00.250", 110);

  expect(sampleDateTime.add_millis(250).to_iso_millis() ==
             "2024-02-29T12:34:57.039", 111);
  expect(DateTime::new(2024, 3, 1, 0, 0, 0, 0)
             .add_seconds(-0.5)
             .to_iso_millis() == "2024-02-29T23:59:59.500", 112);
  expect(sampleDateTime.add_minutes(30).to_iso_millis() ==
             "2024-02-29T13:04:56.789" &&
         sampleDateTime.add_hours(12).to_iso_millis() ==
             "2024-03-01T00:34:56.789" &&
         sampleDateTime.add_days(1).to_iso_millis() ==
             "2024-03-01T12:34:56.789", 113);
  expect(sampleDateTime
             .add_duration(Duration::from_minutes(90))
             .to_iso_millis() == "2024-02-29T14:04:56.789", 114);
  expect(sampleDateTime.difference(
             DateTime::new(2024, 2, 29, 11, 4, 56, 789)) ==
             Duration::from_minutes(90), 115);
  expect(sampleDateTime -
             DateTime::new(2024, 2, 29, 11, 4, 56, 789) ==
             Duration::from_minutes(90), 116);
  expect((sampleDateTime + Duration::from_minutes(90)).to_iso_millis() ==
             "2024-02-29T14:04:56.789" &&
         (sampleDateTime - Duration::from_minutes(90)).to_iso_millis() ==
             "2024-02-29T11:04:56.789", 117);

  expect(sampleDateTime.start_of_day().to_iso() ==
             "2024-02-29T00:00:00" &&
         sampleDateTime.end_of_day().to_iso_millis() ==
             "2024-02-29T23:59:59.999", 118);
  expect(sampleDateTime.with_date(Date::new(2024, 3, 1)).to_iso() ==
             "2024-03-01T12:34:56" &&
         sampleDateTime.with_time(TimeOfDay::noon()).to_iso() ==
             "2024-02-29T12:00:00", 119);

  DateTime earlierDateTime = DateTime::new(2024, 2, 29, 11, 0, 0, 0);
  DateTime laterDateTime = DateTime::new(2024, 2, 29, 13, 0, 0, 0);
  expect(DateTime::compare(earlierDateTime, laterDateTime) < 0 &&
         DateTime::compare(sampleDateTime, sampleDateTime) == 0 &&
         DateTime::compare(laterDateTime, earlierDateTime) > 0, 120);
  expect(DateTime::min(earlierDateTime, laterDateTime) ==
             earlierDateTime &&
         DateTime::max(earlierDateTime, laterDateTime) ==
             laterDateTime, 121);
  expect(earlierDateTime < laterDateTime &&
         laterDateTime > earlierDateTime &&
         earlierDateTime <= earlierDateTime &&
         earlierDateTime >= earlierDateTime &&
         earlierDateTime ==
             DateTime::new(2024, 2, 29, 11, 0, 0, 0) &&
         earlierDateTime != laterDateTime, 122);

  auto (parsedDateOnly, parsedDateOnlyOk) =
      DateTime::parse_iso("2024-02-29");
  expect(parsedDateOnlyOk && parsedDateOnly.to_iso() ==
             "2024-02-29T00:00:00", 123);
  auto (parsedShortTime, parsedShortTimeOk) =
      DateTime::parse_iso("2024-02-29T12:34");
  auto (parsedSpace, parsedSpaceOk) =
      DateTime::parse_iso("2024-02-29 12:34:56");
  expect(parsedShortTimeOk && parsedShortTime.to_iso() ==
             "2024-02-29T12:34:00" &&
         parsedSpaceOk && parsedSpace.to_iso() ==
             "2024-02-29T12:34:56", 124);
  auto (parsedLower, parsedLowerOk) =
      DateTime::parse_iso("2024-02-29t12:34:56z");
  expect(parsedLowerOk && parsedLower.to_iso() ==
             "2024-02-29T12:34:56", 125);
  auto (parsedMillis, parsedMillisOk) =
      DateTime::parse_iso("2024-02-29T12:34:56.789");
  expect(parsedMillisOk && parsedMillis == sampleDateTime, 126);

  auto (parsedPlus, parsedPlusOk) =
      DateTime::parse_iso("2024-02-29T12:34:56+02:00");
  expect(parsedPlusOk && parsedPlus.to_iso() ==
             "2024-02-29T10:34:56", 127);
  auto (parsedMinus, parsedMinusOk) =
      DateTime::parse_iso("2024-02-29T12:34:56-0530");
  expect(parsedMinusOk && parsedMinus.to_iso() ==
             "2024-02-29T18:04:56", 128);
  auto (parsedCross, parsedCrossOk) =
      DateTime::parse_iso("2024-03-01T00:30:00+01:00");
  expect(parsedCrossOk && parsedCross.to_iso() ==
             "2024-02-29T23:30:00", 129);
  auto (parsedZ, parsedZOk) =
      DateTime::parse_iso("2024-02-29T12:34:56Z");
  expect(parsedZOk && parsedZ.to_iso() == "2024-02-29T12:34:56", 130);

  auto (badDateTime1, badDateTime1Ok) =
      DateTime::parse_iso("2024-02-30T00:00:00");
  auto (badDateTime2, badDateTime2Ok) =
      DateTime::parse_iso("2024-02-29T25:00");
  auto (badDateTime3, badDateTime3Ok) =
      DateTime::parse_iso("2024-02-29T12:00:00+24:00");
  auto (badDateTime4, badDateTime4Ok) =
      DateTime::parse_iso("2024-02-29T12:00:00Zx");
  auto (badDateTime5, badDateTime5Ok) =
      DateTime::parse_iso("2024-02-29X12:00:00");
  auto (nullDateTime, nullDateTimeOk) = DateTime::parse_iso(nullptr);
  expect(!badDateTime1Ok && !badDateTime2Ok && !badDateTime3Ok &&
         !badDateTime4Ok && !badDateTime5Ok && !nullDateTimeOk &&
         nullDateTime.to_iso() == "0000-00-00T00:00:00", 131);

  expect(sampleDateTime.format("%Y-%m-%dT%H:%M:%S.%L") ==
             "2024-02-29T12:34:56.789" &&
         sampleDateTime.format("%F %T") ==
             "2024-02-29 12:34:56", 132);
  expect(sampleDateTime.format("%a %A %b %B") ==
             "Thu Thursday Feb February", 133);
  expect(sampleDateTime.format("%j %w %u") == "060 4 4", 134);
  expect(sampleDateTime.format("%s") == "1709210096" &&
         sampleDateTime.format("%z %Z") == "+0000 UTC", 135);
  expect(sampleDateTime.format("%%") == "%" &&
         sampleDateTime.format("%q") == "%q" &&
         sampleDateTime.format("abc%") == "abc%", 136);
  expect(sampleDateTime.format("%y %D %R") == "24 02/29/24 12:34",
         137);
  String escaped = sampleDateTime.format("A%nB%tC");
  expect(escaped.size() == 5 && escaped.c_str()[1] == '\n' &&
         escaped.c_str()[3] == '\t', 138);
  String nullPattern = sampleDateTime.format(nullptr);
  expect(nullPattern.is_empty(), 139);
  expect(format_datetime(sampleDateTime, "%F %T") ==
             "2024-02-29 12:34:56", 140);

  // -------------------------------------------------------------------------
  // Clock
  // -------------------------------------------------------------------------
  size_t epochSeconds = Clock::epoch_seconds();
  expect((epochSeconds as int) > 1700000000 &&
         (epochSeconds as int) < 2000000000, 141);
  expect(((Clock::epoch_millis() % 1000) as int) == 0, 142);
  expect(((Clock::epoch_micros() % 1000000) as int) == 0, 143);
  expect(((Clock::epoch_nanos() % 1000000000) as int) == 0, 144);
  expect(absolute(Clock::epoch_seconds_f() - (epochSeconds as double)) <
             2.0, 145);

  DateTime now = DateTime::now();
  expect(now.is_valid() && DateTime::utc_now().is_valid(), 146);
  expect(Date::today().is_valid() && Date::utc_today().is_valid() &&
         Date::today().to_epoch_days() > 20000, 147);
  expect(DateTime::now_at_offset(90).is_valid(), 148);
  Duration elapsed = Clock::elapsed_since(epochSeconds);
  expect(elapsed.in_seconds() >= 0.0 && elapsed.in_seconds() < 5.0,
         149);
  expect(absolute((now.to_epoch_seconds() as double) -
                  (Clock::epoch_seconds() as double)) < 2.0, 150);
}
