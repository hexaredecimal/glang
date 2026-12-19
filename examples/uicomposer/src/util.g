import std.prelude;
import std.result;
import std.low;
import std.string;
import std.string.builder;
import std.convert;

std::string format_display_date(std::string raw) {
    std::string s = std::string::trim(raw);
    if (s.length < 10) {
        return s;
    }
    for (int i = 0; i < 10; i += 1) {
        int ch = s[i] as int;
        bool expect_dash = i == 4 || i == 7;
        if (expect_dash) {
            if (ch != 45) {
                return s;
            }
        } else if (ch < 48 || ch > 57) {
            return s;
        }
    }
    int month = ((s[5] as int) - 48) * 10 + ((s[6] as int) - 48);
    int day = ((s[8] as int) - 48) * 10 + ((s[9] as int) - 48);
    if (month < 1 || month > 12 || day < 1 || day > 31) {
        return s;
    }
    std::string[] months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ];
    return months[month - 1] + " " + int_text(day) + ", " + s[0..4];
}

std::string current_date() =>
    std::low::asm<std::string>("time.Now().Format(\"2006-01-02\")");

std::string current_timestamp() =>
    std::low::asm<std::string>("time.Now().Format(\"2006-01-02 15:04:05\")");

int parse_int_or(std::string text, int fallback) {
    std::Result<int> parsed = std::convert::parse_int(std::string::trim(text));
    if (is_error(parsed)) {
        return fallback;
    }
    return unwrap(parsed);
}

int int_value(int v) => v;
std::string int_text(int v) => std::convert::format_int(v);

std::string hex_byte(int ch) {
    std::string digits = "0123456789ABCDEF";
    int hi = ch / 16;
    int lo = ch % 16;
    return digits[hi..hi + 1] + digits[lo..lo + 1];
}

std::string form_encode(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        bool safe = (ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 45 || ch == 95 || ch == 46 || ch == 126;
        if (safe) {
            append(&sb, s[i..i + 1]);
        } else if (ch == 32) {
            append(&sb, "+");
        } else {
            append(&sb, "%" + hex_byte(ch));
        }
    }
    return to_string(&sb);
}

std::string slugify(std::string input) {
    std::string lower = std::string::to_lower(std::string::trim(input));
    std::StringBuilder sb = std::StringBuilder::new();
    bool last_dash = true;
    for (int i = 0; i < lower.length; i += 1) {
        int ch = lower[i] as int;
        bool is_alpha = (ch >= 97 && ch <= 122);
        bool is_digit = (ch >= 48 && ch <= 57);
        if (is_alpha || is_digit) {
            append(&sb, lower[i..i + 1]);
            last_dash = false;
        } else if (!last_dash) {
            append(&sb, "-");
            last_dash = true;
        }
    }
    std::string out = to_string(&sb);
    while (out.length > 0 && out[out.length - 1] == '-') {
        out = out[0..out.length - 1];
    }
    return out;
}

std::string slug_or(std::string slug, std::string title, std::string kind, int id) {
    std::string clean = std::string::trim(slug);
    if (clean == "_index") {
        return "_index";
    }
    std::string base = slugify(clean);
    if (is_empty(base)) {
        base = slugify(title);
    }
    if (is_empty(base)) {
        base = kind + "-" + int_text(id);
    }
    return base;
}

std::string sanitize_filename(std::string name, std::string default_ext) {
    std::string clean = std::string::trim(name);
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < clean.length; i += 1) {
        int ch = clean[i] as int;
        bool ok = (ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 45 || ch == 95 || ch == 46;
        if (ok) {
            append(&sb, clean[i..i + 1]);
        } else if (ch == 32) {
            append(&sb, "-");
        }
    }
    std::string out = to_string(&sb);
    while (std::string::contains(out, "..")) {
        out = std::string::replace(out, "..", ".");
    }
    while (out.length > 0 && (out[0] as int) == 46) {
        out = out[1..out.length];
    }
    if (is_empty(out)) {
        out = "file";
    }
    if (!is_empty(default_ext) && !std::string::has_suffix(std::string::to_lower(out), default_ext)) {
        out = out + default_ext;
    }
    return out;
}

std::string plural_kind(std::string kind) {
    if (kind == "page") {
        return "pages";
    }
    return "posts";
}

std::string singular_label(std::string kind) {
    if (kind == "page") {
        return "Page";
    }
    return "Post";
}

std::string plural_label(std::string kind) {
    if (kind == "page") {
        return "Pages";
    }
    return "Posts";
}

int find_substring(std::string hay, std::string needle, int start) {
    if (is_empty(needle) || needle.length > hay.length) {
        return -1;
    }
    if (start < 0) {
        start = 0;
    }
    int limit = hay.length - needle.length;
    for (int i = start; i <= limit; i += 1) {
        if (hay[i..i + needle.length] == needle) {
            return i;
        }
    }
    return -1;
}

bool is_space_char(int ch) =>
    ch == 32 || ch == 9 || ch == 10 || ch == 13;

bool is_ident_start_char(int ch) =>
    (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95;

bool is_ident_char(int ch) =>
    is_ident_start_char(ch) || (ch >= 48 && ch <= 57);

bool is_valid_identifier(std::string s) {
    if (is_empty(s)) {
        return false;
    }
    if (!is_ident_start_char(s[0] as int)) {
        return false;
    }
    for (int i = 1; i < s.length; i += 1) {
        if (!is_ident_char(s[i] as int)) {
            return false;
        }
    }
    return true;
}

std::string js_string(std::string value) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "\"");
    for (int i = 0; i < value.length; i += 1) {
        int ch = value[i] as int;
        if (ch == 92) {
            append(&sb, "\\\\");
        } else if (ch == 34) {
            append(&sb, "\\\"");
        } else if (ch == 10) {
            append(&sb, "\\n");
        } else if (ch == 13) {
            append(&sb, "\\r");
        } else if (ch == 9) {
            append(&sb, "\\t");
        } else if (ch == 60) {
            append(&sb, "\\u003c");
        } else if (ch == 62) {
            append(&sb, "\\u003e");
        } else if (ch == 38) {
            append(&sb, "\\u0026");
        } else {
            append(&sb, value[i..i + 1]);
        }
    }
    append(&sb, "\"");
    return to_string(&sb);
}

std::string format_byte_size(long bytes) {
    if (bytes < (1024 as long)) {
        return int_text(bytes as int) + " B";
    }
    long kb = bytes / (1024 as long);
    if (kb < (1024 as long)) {
        return int_text(kb as int) + " KB";
    }
    long mb = kb / (1024 as long);
    return int_text(mb as int) + " MB";
}

std::string media_gradient(int index) {
    std::string[] palette = [
        "linear-gradient(135deg,#0f172a,#334155)",
        "linear-gradient(135deg,#0ea5e9,#2563eb)",
        "linear-gradient(135deg,#10b981,#047857)",
        "linear-gradient(135deg,#475569,#1e293b)",
        "linear-gradient(135deg,#f59e0b,#d97706)",
        "linear-gradient(135deg,#6366f1,#4338ca)"
    ];
    int idx = index % palette.length;
    if (idx < 0) {
        idx = idx + palette.length;
    }
    return palette[idx];
}

std::string[] split_csv(std::string csv) {
    std::List<std::string> out = std::List<std::string>::new();
    std::string[] parts = std::string::split(csv, ",");
    for (int i = 0; i < parts.length; i += 1) {
        std::string trimmed = std::string::trim(parts[i]);
        if (!is_empty(trimmed)) {
            push(&out, trimmed);
        }
    }
    return as_slice(&out);
}

bool csv_contains(std::string csv, std::string target) {
    std::string[] parts = split_csv(csv);
    for (int i = 0; i < parts.length; i += 1) {
        if (parts[i] == target) {
            return true;
        }
    }
    return false;
}
