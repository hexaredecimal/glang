import std.prelude;

/// Numeric limits and bit/byte widths for Glang primitive types.
///
/// Written in pure Glang using exact IEEE-754 binary construction so all
/// constants remain accurate across both Go and C++ backends without relying
/// on scientific-notation literals.
struct std::limits {}

double limits_ldexp_double(double mant, int exp) {
    double result = mant;
    if (exp == 0) {
        return result;
    }
    double factor = 2.0;
    int e = exp;
    if (e < 0) {
        factor = 0.5;
        e = -e;
    }
    while (e > 0) {
        if ((e % 2) == 1) {
            result = result * factor;
        }
        e = e / 2;
        if (e > 0) {
            factor = factor * factor;
        }
    }
    return result;
}

float limits_ldexp_float(float mant, int exp) {
    float result = mant;
    if (exp == 0) {
        return result;
    }
    float factor = 2.0 as float;
    int e = exp;
    if (e < 0) {
        factor = 0.5 as float;
        e = -e;
    }
    while (e > 0) {
        if ((e % 2) == 1) {
            result = result * factor;
        }
        e = e / 2;
        if (e > 0) {
            factor = factor * factor;
        }
    }
    return result;
}

// IEEE-754 binary32 exact boundary builders
float limits_float_max() {
    float mant = (2.0 as float) - limits_ldexp_float(1.0 as float, -23);
    return limits_ldexp_float(mant, 127);
}

float limits_float_min_positive() => limits_ldexp_float(1.0 as float, -126);

float limits_float_denorm_min() => limits_ldexp_float(1.0 as float, -149);

float limits_float_epsilon() => limits_ldexp_float(1.0 as float, -23);

float limits_float_inf(int sign) {
    float z = 0.0 as float;
    if (sign >= 0) {
        return (1.0 as float) / z;
    }
    return (-1.0 as float) / z;
}

float limits_float_nan() {
    float z = 0.0 as float;
    return z / z;
}

// IEEE-754 binary64 exact boundary builders
double limits_double_max() {
    double mant = 2.0 - limits_ldexp_double(1.0, -52);
    return limits_ldexp_double(mant, 1023);
}

double limits_double_min_positive() => limits_ldexp_double(1.0, -1022);

double limits_double_denorm_min() => limits_ldexp_double(1.0, -1074);

double limits_double_epsilon() => limits_ldexp_double(1.0, -52);

double limits_double_inf(int sign) {
    double z = 0.0;
    if (sign >= 0) {
        return 1.0 / z;
    }
    return -1.0 / z;
}

double limits_double_nan() {
    double z = 0.0;
    return z / z;
}

ulong limits_ulong_max() {
    ulong half = 9223372036854775807 as ulong;
    return (half * (2 as ulong)) + (1 as ulong);
}

long limits_long_min() {
    long max_v = 9223372036854775807;
    return (0 - max_v) - 1;
}

// ---------------------------------------------------------------------------
// Scoped constants per primitive type
// ---------------------------------------------------------------------------

// char (signed 8-bit: int8)
char char::MAX = 127;
char char::MIN = -128;
int char::BITS = 8;
int char::BYTES = 1;
bool char::IS_SIGNED = true;

// uchar (unsigned 8-bit: uint8)
uchar uchar::MAX = 255;
uchar uchar::MIN = 0;
int uchar::BITS = 8;
int uchar::BYTES = 1;
bool uchar::IS_SIGNED = false;

// short (signed 16-bit: int16)
short short::MAX = 32767;
short short::MIN = -32768;
int short::BITS = 16;
int short::BYTES = 2;
bool short::IS_SIGNED = true;

// ushort (unsigned 16-bit: uint16)
ushort ushort::MAX = 65535;
ushort ushort::MIN = 0;
int ushort::BITS = 16;
int ushort::BYTES = 2;
bool ushort::IS_SIGNED = false;

// int (signed 32-bit: int32)
int int::MAX = 2147483647;
int int::MIN = -2147483648;
int int::BITS = 32;
int int::BYTES = 4;
bool int::IS_SIGNED = true;

// uint (unsigned 32-bit: uint32)
uint uint::MAX = 4294967295;
uint uint::MIN = 0;
int uint::BITS = 32;
int uint::BYTES = 4;
bool uint::IS_SIGNED = false;

// long (signed 64-bit: int64)
long long::MAX = 9223372036854775807;
long long::MIN = limits_long_min();
int long::BITS = 64;
int long::BYTES = 8;
bool long::IS_SIGNED = true;

// ulong (unsigned 64-bit: uint64)
ulong ulong::MAX = limits_ulong_max();
ulong ulong::MIN = 0;
int ulong::BITS = 64;
int ulong::BYTES = 8;
bool ulong::IS_SIGNED = false;

// float (IEEE-754 binary32)
float float::MAX = limits_float_max();
float float::MIN = -limits_float_max();
float float::MIN_POSITIVE = limits_float_min_positive();
float float::DENORM_MIN = limits_float_denorm_min();
float float::EPSILON = limits_float_epsilon();
float float::INF = limits_float_inf(1);
float float::NEG_INF = limits_float_inf(-1);
float float::NAN = limits_float_nan();
int float::BITS = 32;
int float::BYTES = 4;
int float::DIGITS = 6;
int float::MANT_DIG = 24;
int float::MIN_EXP = -125;
int float::MAX_EXP = 128;
int float::MIN_10_EXP = -37;
int float::MAX_10_EXP = 38;

// double (IEEE-754 binary64)
double double::MAX = limits_double_max();
double double::MIN = -limits_double_max();
double double::MIN_POSITIVE = limits_double_min_positive();
double double::DENORM_MIN = limits_double_denorm_min();
double double::EPSILON = limits_double_epsilon();
double double::INF = limits_double_inf(1);
double double::NEG_INF = limits_double_inf(-1);
double double::NAN = limits_double_nan();
int double::BITS = 64;
int double::BYTES = 8;
int double::DIGITS = 15;
int double::MANT_DIG = 53;
int double::MIN_EXP = -1021;
int double::MAX_EXP = 1024;
int double::MIN_10_EXP = -307;
int double::MAX_10_EXP = 308;

// ---------------------------------------------------------------------------
// std::limits helper functions
// ---------------------------------------------------------------------------

/// Minimum value of signed 8-bit `char`.
char std::limits::char_min() => -128;
/// Maximum value of signed 8-bit `char`.
char std::limits::char_max() => 127;

/// Minimum value of unsigned 8-bit `uchar`.
uchar std::limits::uchar_min() => 0;
/// Maximum value of unsigned 8-bit `uchar`.
uchar std::limits::uchar_max() => 255;

/// Minimum value of signed 16-bit `short`.
short std::limits::short_min() => -32768;
/// Maximum value of signed 16-bit `short`.
short std::limits::short_max() => 32767;

/// Minimum value of unsigned 16-bit `ushort`.
ushort std::limits::ushort_min() => 0;
/// Maximum value of unsigned 16-bit `ushort`.
ushort std::limits::ushort_max() => 65535;

/// Minimum value of signed 32-bit `int`.
int std::limits::int_min() => -2147483648;
/// Maximum value of signed 32-bit `int`.
int std::limits::int_max() => 2147483647;

/// Minimum value of unsigned 32-bit `uint`.
uint std::limits::uint_min() => 0;
/// Maximum value of unsigned 32-bit `uint`.
uint std::limits::uint_max() => 4294967295;

/// Minimum value of signed 64-bit `long`.
long std::limits::long_min() => limits_long_min();
/// Maximum value of signed 64-bit `long`.
long std::limits::long_max() => 9223372036854775807;

/// Minimum value of unsigned 64-bit `ulong`.
ulong std::limits::ulong_min() => 0;
/// Maximum value of unsigned 64-bit `ulong`.
ulong std::limits::ulong_max() => limits_ulong_max();

/// Lowest finite value of IEEE-754 `float`.
float std::limits::float_min() => -limits_float_max();
/// Highest finite value of IEEE-754 `float`.
float std::limits::float_max() => limits_float_max();
/// Smallest positive normal value of IEEE-754 `float`.
float std::limits::float_min_positive() => limits_float_min_positive();
/// Smallest positive subnormal value of IEEE-754 `float`.
float std::limits::float_denorm_min() => limits_float_denorm_min();
/// Difference between `1.0f` and the next representable `float`.
float std::limits::float_epsilon() => limits_float_epsilon();

/// Lowest finite value of IEEE-754 `double`.
double std::limits::double_min() => -limits_double_max();
/// Highest finite value of IEEE-754 `double`.
double std::limits::double_max() => limits_double_max();
/// Smallest positive normal value of IEEE-754 `double`.
double std::limits::double_min_positive() => limits_double_min_positive();
/// Smallest positive subnormal value of IEEE-754 `double`.
double std::limits::double_denorm_min() => limits_double_denorm_min();
/// Difference between `1.0` and the next representable `double`.
double std::limits::double_epsilon() => limits_double_epsilon();

// Range-checking helpers
/// Report whether `v` fits in a signed 8-bit `char` (`-128..127`).
bool std::limits::fits_char(long v) => v >= (-128 as long) && v <= (127 as long);
/// Report whether `v` fits in an unsigned 8-bit `uchar` (`0..255`).
bool std::limits::fits_uchar(long v) => v >= (0 as long) && v <= (255 as long);
/// Report whether `v` fits in a signed 16-bit `short` (`-32768..32767`).
bool std::limits::fits_short(long v) => v >= (-32768 as long) && v <= (32767 as long);
/// Report whether `v` fits in an unsigned 16-bit `ushort` (`0..65535`).
bool std::limits::fits_ushort(long v) => v >= (0 as long) && v <= (65535 as long);
/// Report whether `v` fits in a signed 32-bit `int` (`-2147483648..2147483647`).
bool std::limits::fits_int(long v) => v >= (-2147483648 as long) && v <= (2147483647 as long);
/// Report whether `v` fits in an unsigned 32-bit `uint` (`0..4294967295`).
bool std::limits::fits_uint(long v) => v >= (0 as long) && v <= (4294967295 as long);

// Saturating clamp helpers
/// Clamp `v` into the `char` range and convert to `char`.
char std::limits::clamp_char(long v) {
    if (v < (-128 as long)) { return -128; }
    if (v > (127 as long)) { return 127; }
    return v as char;
}

/// Clamp `v` into the `uchar` range and convert to `uchar`.
uchar std::limits::clamp_uchar(long v) {
    if (v < (0 as long)) { return 0; }
    if (v > (255 as long)) { return 255; }
    return v as uchar;
}

/// Clamp `v` into the `short` range and convert to `short`.
short std::limits::clamp_short(long v) {
    if (v < (-32768 as long)) { return -32768; }
    if (v > (32767 as long)) { return 32767; }
    return v as short;
}

/// Clamp `v` into the `ushort` range and convert to `ushort`.
ushort std::limits::clamp_ushort(long v) {
    if (v < (0 as long)) { return 0; }
    if (v > (65535 as long)) { return 65535; }
    return v as ushort;
}

/// Clamp `v` into the `int` range and convert to `int`.
int std::limits::clamp_int(long v) {
    if (v < (-2147483648 as long)) { return -2147483648; }
    if (v > (2147483647 as long)) { return 2147483647; }
    return v as int;
}

/// Clamp `v` into the `uint` range and convert to `uint`.
uint std::limits::clamp_uint(long v) {
    if (v < (0 as long)) { return 0; }
    if (v > (4294967295 as long)) { return 4294967295; }
    return v as uint;
}

/// Return the bit width of a primitive numeric type name, or `0` if unknown.
int std::limits::bits_of(std::string type_name) {
    if (type_name == "char" || type_name == "uchar" || type_name == "int8" || type_name == "uint8") {
        return 8;
    }
    if (type_name == "short" || type_name == "ushort" || type_name == "int16" || type_name == "uint16") {
        return 16;
    }
    if (type_name == "int" || type_name == "uint" || type_name == "float" || type_name == "int32" || type_name == "uint32" || type_name == "float32") {
        return 32;
    }
    if (type_name == "long" || type_name == "ulong" || type_name == "size_t" || type_name == "double" || type_name == "int64" || type_name == "uint64" || type_name == "float64") {
        return 64;
    }
    return 0;
}

/// Return the byte size of a primitive numeric type name, or `0` if unknown.
int std::limits::bytes_of(std::string type_name) =>
    std::limits::bits_of(type_name) / 8;

/// Report whether a primitive integer type name is signed.
bool std::limits::is_signed(std::string type_name) {
    return type_name == "char" || type_name == "short" || type_name == "int" || type_name == "long" ||
           type_name == "int8" || type_name == "int16" || type_name == "int32" || type_name == "int64" ||
           type_name == "float" || type_name == "double" || type_name == "float32" || type_name == "float64";
}
