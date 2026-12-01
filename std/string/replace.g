import std.string.prelude;
import std.string.string;
import std.string.len;
import std.string.builder;

/// Copy of `text` with every occurrence of `from` replaced by `to`. The
/// input is not modified.
String std::string::replace_char(const char* text, char from, char to) {
    auto result = String::from(text);
    char* buffer = result.data();
    int length = result.size();
    for (int index = 0; index < length; ++index) {
        if (buffer[index] == from) {
            buffer[index] = to;
        }
    }
    return result;
}

/// Copy of `text` with every non-overlapping occurrence of `needle` replaced
/// by `replacement`. Uses an unbounded `StringBuilder`.
String std::string::replace(const char* text, const char* needle,
                            const char* replacement) {
    if (text == nullptr) {
        return String::new();
    }
    if (needle == nullptr || needle[0] == '\0') {
        return String::from(text);
    }
    const char* rep = "";
    if (replacement != nullptr) {
        rep = replacement;
    }
    int textLen = text.length() as int;
    int needleLen = needle.length() as int;
    if (needleLen > textLen) {
        return String::from(text);
    }

    StringBuilder sb = StringBuilder::with_capacity(textLen);
    int i = 0;
    while (i <= textLen - needleLen) {
        bool matches = true;
        for (int j = 0; j < needleLen; j = j + 1) {
            if (text[i + j] != needle[j]) {
                matches = false;
                break;
            }
        }
        if (matches) {
            sb.push(rep);
            i = i + needleLen;
        } else {
            sb.push(text[i]);
            i = i + 1;
        }
    }
    if (i < textLen) {
        sb.append_bytes(text + i, (textLen - i) as ulong);
    }
    return sb.build();
}

/// String-receiver forms.
String String::replace_char(String* self, char from, char to) =>
    std::string::replace_char(String::c_str(self), from, to);

String String::replace(String* self, const char* needle,
                       const char* replacement) =>
    std::string::replace(String::c_str(self), needle, replacement);

String replace_char(const char* text, char from, char to) =>
    std::string::replace_char(text, from, to);

String replace(const char* text, const char* needle,
               const char* replacement) =>
    std::string::replace(text, needle, replacement);
