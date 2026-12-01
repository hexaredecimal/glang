import std.fs.stds;
import std.io.print;
import std.string.conv;
import std.string.string;
import std.string.builder;
import std.result;

[[extern]]
int getc(File* fp);

[[extern]]
int getchar();

struct StdinData {
    String text;
}

/// Read an entire line of arbitrary length from stdin into a `String`, stripping
/// trailing `\r` / `\n`. Returns an error on EOF with no characters read.
Result<String> read_line() {
    StringBuilder sb = StringBuilder::new();
    bool sawAny = false;
    while (true) {
        int ch = getc(File::StdIn);
        if (ch < 0) {
            break;
        }
        sawAny = true;
        if (ch == ('\n' as int)) {
            break;
        }
        if (ch != ('\r' as int)) {
            sb.push(ch as char);
        }
    }
    if (!sawAny) {
        return std::error("Failed to read line from stdin (EOF)");
    }
    return std::ok(sb.build());
}

Result<String> read_line(const char* prompt) {
    if (prompt != nullptr) {
        prompt.print();
    }
    return read_line();
}

/// Read all remaining bytes from stdin into a `String` (no fixed limit).
Result<String> read_all() {
    StringBuilder sb = StringBuilder::new();
    while (true) {
        int ch = getc(File::StdIn);
        if (ch < 0) {
            break;
        }
        sb.push(ch as char);
    }
    return std::ok(sb.build());
}

/// Prompt and read a line of arbitrary length from stdin wrapped in `StdinData`.
Result<StdinData> read_in(const char* message) {
    if (message != nullptr) {
        message.print();
    }
    auto lineRes = read_line();
    if (lineRes.is_err()) {
        return std::error("Failed to read from stdin");
    }
    return std::ok(StdinData{lineRes.unwrap()});
}

double to_double(StdinData* data) => data.text.c_str().to_double();
float to_float(StdinData* data) => data.text.c_str().to_double() as float;
long to_long(StdinData* data) => data.text.c_str().to_long();
int to_int(StdinData* data) => data.text.c_str().to_int();
String to_string(StdinData* data) => data.text.clone();
