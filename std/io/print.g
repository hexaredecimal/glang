import std.prelude;
import std.low;
import std.string;

/// Print a formatted line to standard output.
///
/// Each `{}` in `pattern` is replaced by the next argument from `args`, using
/// `std::format`. A newline is appended by the underlying print call.
void std::println(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args);
    std::asm("fmt.Println(rendered)");
}

/// Print a formatted line to standard output.
///
/// Each `{}` in `pattern` is replaced by the next argument from `args`, using
/// `std::format`. A newline is appended by the underlying print call.
void std::print(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args);
    std::asm("fmt.Print(rendered)");
}

/// Print a value to the standard output.
///
/// Any value an be printed.
void std::println(std::any value) {
    std::asm("fmt.Println(value)");
}

/// Print a value to the standard output.
///
/// Any value an be printed.
void std::print(std::any value) {
    std::asm("fmt.Print(value)");
}

/// Print a string to the standard output.
///
/// Stolen from c/c++
void std::puts(std::any value) {
    std::asm("fmt.Print(value)");
}
