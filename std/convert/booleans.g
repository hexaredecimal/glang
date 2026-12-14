import std.prelude;
import std.result;
import std.binary;
import std.convert.prelude;

/// Return the string `"true"` or `"false"` according to the value of `b`.
std::string std::convert::format_bool(bool b) {
    if (b) {
        return "true";
    }
    return "false";
}

/// Append `"true"` or `"false"` to `dst` and return the extended slice.
uchar[] std::convert::append_bool(uchar[] dst, bool b) {
    std::string text = std::convert::format_bool(b);
    for (int i = 0; i < text.length; i += 1) {
        dst = __go_append(dst, text[i]);
    }
    return dst;
}

/// Parse the boolean value represented by `s`.
///
/// Accepts `1`, `t`, `T`, `TRUE`, `true`, `True`, `0`, `f`, `F`, `FALSE`, `false`, `False`.
std::Result<bool> std::convert::parse_bool(std::string s) {
    if (s == "1" || s == "t" || s == "T" || s == "true" || s == "TRUE" || s == "True") {
        return ok(true);
    }
    if (s == "0" || s == "f" || s == "F" || s == "false" || s == "FALSE" || s == "False") {
        return ok(false);
    }
    return err<bool>("convert::parse_bool: invalid boolean syntax");
}
