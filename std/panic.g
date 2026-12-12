import std.prelude;

[[extern]]
void __go_panic(std::string message);

void panic(std::string message) {
    __go_panic(message);
}

T panic_value<T>(std::string message) {
    __go_panic(message);
    return panic_value<T>(message);
}
