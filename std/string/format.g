import std.string.prelude;
import std.string.string;
import std.string.builder;

StringBuilder format_append(StringBuilder sb, const char* val) {
    if (val == nullptr) {
        return sb.append("(null)");
    }
    return sb.append(val);
}

StringBuilder format_append(StringBuilder sb, String val) {
    return sb.append(val.c_str());
}

StringBuilder format_append(StringBuilder sb, int val) {
    return sb.append(val);
}

StringBuilder format_append(StringBuilder sb, long val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%ld", val);
    return sb.append(&buf[0]);
}

StringBuilder format_append(StringBuilder sb, ulong val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%lu", val);
    return sb.append(&buf[0]);
}

StringBuilder format_append(StringBuilder sb, uint val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%u", val);
    return sb.append(&buf[0]);
}

StringBuilder format_append(StringBuilder sb, short val) {
    return sb.append(val as int);
}

StringBuilder format_append(StringBuilder sb, ushort val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%u", val as uint);
    return sb.append(&buf[0]);
}

StringBuilder format_append(StringBuilder sb, char val) {
    return sb.append(val);
}

StringBuilder format_append(StringBuilder sb, uchar val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%u", val as uint);
    return sb.append(&buf[0]);
}

StringBuilder format_append(StringBuilder sb, float val) {
    return sb.append(val as double);
}

StringBuilder format_append(StringBuilder sb, double val) {
    return sb.append(val);
}

StringBuilder format_append(StringBuilder sb, bool val) {
    return sb.append(val);
}

StringBuilder format_append(StringBuilder sb, void* val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%p", val);
    return sb.append(&buf[0]);
}

/// Format a string with positional `{}` placeholders.
/// Escapes `{{` to `{` and `}}` to `}`.
String format<T...>(const char* fmt, T... args) {
    if (fmt == nullptr) {
        return String::new();
    }
    StringBuilder sb = StringBuilder::new();
    int i = 0;
    for (auto arg : args) {
        while (fmt[i] != '\0') {
            if (fmt[i] == '{' && fmt[i + 1] == '{') {
                sb = sb.append('{');
                i = i + 2;
            } else if (fmt[i] == '}' && fmt[i + 1] == '}') {
                sb = sb.append('}');
                i = i + 2;
            } else if (fmt[i] == '{' && fmt[i + 1] == '}') {
                i = i + 2;
                break;
            } else {
                sb = sb.append(fmt[i]);
                i = i + 1;
            }
        }
        sb = format_append(sb, arg);
    }
    while (fmt[i] != '\0') {
        if (fmt[i] == '{' && fmt[i + 1] == '{') {
            sb = sb.append('{');
            i = i + 2;
        } else if (fmt[i] == '}' && fmt[i + 1] == '}') {
            sb = sb.append('}');
            i = i + 2;
        } else {
            sb = sb.append(fmt[i]);
            i = i + 1;
        }
    }
    return String::from(sb.c_str());
}

String format<T...>(String fmt, T... args) => format(fmt.c_str(), args...);

String std::string::format<T...>(const char* fmt, T... args) => format(fmt, args...);
String std::string::format<T...>(String fmt, T... args) => format(fmt.c_str(), args...);
