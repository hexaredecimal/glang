import std.prelude;
import std.low;
import std.string;

/// Print a formatted line to standard output.
///
/// Each `{}` in `pattern` is replaced by the next argument from `args`, using
/// `std::format`. A newline is appended.
void std::println(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args) + "\n";
    std::asm("os.Stdout.WriteString(rendered)");
}

/// Print formatted text to standard output without a trailing newline.
void std::print(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args);
    std::asm("os.Stdout.WriteString(rendered)");
}

/// Print any value followed by a newline to standard output.
void std::println(std::any value) {
    std::asm("fmt.Println(value)");
}

/// Print any value to standard output without a trailing newline.
void std::print(std::any value) {
    std::asm("fmt.Print(value)");
}

/// Print a formatted line to standard error (`stderr`).
void std::eprintln(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args) + "\n";
    std::asm("os.Stderr.WriteString(rendered)");
}

/// Print formatted text to standard error (`stderr`) without a trailing newline.
void std::eprint(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args);
    std::asm("os.Stderr.WriteString(rendered)");
}

/// Print a value to standard output without a trailing newline.
void std::puts(std::any value) {
    std::asm("fmt.Print(value)");
}
