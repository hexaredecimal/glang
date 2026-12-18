import std.prelude;
import std.string;
import std.string.builder;

/// Namespace marker for simple, concurrent-by-default web UI primitives.
struct std::web {}

/// Global theme colors and font stack for standalone HTML documents.
struct std::web::ThemeData {
    std::string primary_color;
    std::string background_color;
    std::string text_color;
    std::string font_family;
}

/// Default clean light theme.
std::web::ThemeData std::web::ThemeData::light() =>
    std::web::ThemeData{
        primary_color: "#2563eb",
        background_color: "#ffffff",
        text_color: "#0f172a",
        font_family: "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    };

/// Clean dark theme.
std::web::ThemeData std::web::ThemeData::dark() =>
    std::web::ThemeData{
        primary_color: "#3b82f6",
        background_color: "#0f172a",
        text_color: "#f8fafc",
        font_family: "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    };

/// Escape `&`, `<`, `>` for safe HTML text node rendering.
std::string std::web::escape_html(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        uchar b = s[i];
        int code = b as int;
        if (code == 38) { append(&sb, "&amp;"); }
        else if (code == 60) { append(&sb, "&lt;"); }
        else if (code == 62) { append(&sb, "&gt;"); }
        else { append_byte(&sb, b); }
    }
    return to_string(&sb);
}

/// Escape `&`, `<`, `>`, `"`, `'` for safe HTML attribute rendering.
std::string std::web::escape_attr(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        uchar b = s[i];
        int code = b as int;
        if (code == 38) { append(&sb, "&amp;"); }
        else if (code == 60) { append(&sb, "&lt;"); }
        else if (code == 62) { append(&sb, "&gt;"); }
        else if (code == 34) { append(&sb, "&quot;"); }
        else if (code == 39) { append(&sb, "&#39;"); }
        else { append_byte(&sb, b); }
    }
    return to_string(&sb);
}
