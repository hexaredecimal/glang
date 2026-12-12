import std.panic;
import std.string;

void assert(bool condition) {
    if (!condition) {
        panic("assertion failed");
    }
}

void assert(bool condition, std::string message) {
    if (!condition) {
        panic(message);
    }
}
