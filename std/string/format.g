import std.string.prelude;
import std.string.string;
import std.string.builder;

void format_push(StringBuilder* sb, const char* val) {
    if (val == nullptr) {
        sb.push("(null)");
        return;
    }
    sb.push(val);
}

void format_push(StringBuilder* sb, String val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, int val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, long val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, ulong val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, uint val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%u", val);
    sb.push(&buf[0]);
}

void format_push(StringBuilder* sb, short val) {
    sb.push(val as int);
}

void format_push(StringBuilder* sb, ushort val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%u", val as uint);
    sb.push(&buf[0]);
}

void format_push(StringBuilder* sb, char val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, uchar val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%u", val as uint);
    sb.push(&buf[0]);
}

void format_push(StringBuilder* sb, float val) {
    sb.push(val as double);
}

void format_push(StringBuilder* sb, double val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, bool val) {
    sb.push(val);
}

void format_push(StringBuilder* sb, void* val) {
    char[32] buf;
    snprintf(&buf[0], 32, "%p", val);
    sb.push(&buf[0]);
}

StringBuilder format_append(StringBuilder sb, const char* val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, String val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, int val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, long val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, ulong val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, uint val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, short val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, ushort val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, char val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, uchar val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, float val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, double val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, bool val) {
    format_push(&sb, val);
    return sb;
}
StringBuilder format_append(StringBuilder sb, void* val) {
    format_push(&sb, val);
    return sb;
}

/// Format a string with positional `{}` placeholders using in-place StringBuilder
/// appends with no capacity limit. Escapes `{{` to `{` and `}}` to `}`.
String format<T...>(const char* fmt, T... args) {
    if (fmt == nullptr) {
        return String::new();
    }
    StringBuilder sb = StringBuilder::new();
    int i = 0;
    for (auto arg : args) {
        while (fmt[i] != '\0') {
            if (fmt[i] == '{' && fmt[i + 1] == '{') {
                sb.push('{');
                i = i + 2;
            } else if (fmt[i] == '}' && fmt[i + 1] == '}') {
                sb.push('}');
                i = i + 2;
            } else if (fmt[i] == '{' && fmt[i + 1] == '}') {
                i = i + 2;
                break;
            } else {
                sb.push(fmt[i]);
                i = i + 1;
            }
        }
        format_push(&sb, arg);
    }
    while (fmt[i] != '\0') {
        if (fmt[i] == '{' && fmt[i + 1] == '{') {
            sb.push('{');
            i = i + 2;
        } else if (fmt[i] == '}' && fmt[i + 1] == '}') {
            sb.push('}');
            i = i + 2;
        } else {
            sb.push(fmt[i]);
            i = i + 1;
        }
    }
    return sb.build();
}

String format<T...>(String fmt, T... args) => format(fmt.c_str(), args...);

String std::string::format<T...>(const char* fmt, T... args) => format(fmt, args...);
String std::string::format<T...>(String fmt, T... args) => format(fmt.c_str(), args...);
