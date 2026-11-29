import std.prelude;
import std.string.string;
import std.string.format;

[[extern]]
int printf(const char* fmt, void*...args);

[[extern]]
int puts(const char* str);

int std::puts(const char* s) => s.puts();

void print(const char* s) {
    if (s != nullptr) {
        printf("%s", s);
    }
}

void println(const char* s) {
    if (s != nullptr) {
        printf("%s\n", s);
    } else {
        printf("(null)\n");
    }
}

void print(String val) {
    printf("%s", val.c_str());
}

void println(String val) {
    printf("%s\n", val.c_str());
}

void print<T...>(const char* fmt, T... args) {
    String s = format(fmt, args...);
    printf("%s", s.c_str());
}

void println<T...>(const char* fmt, T... args) {
    String s = format(fmt, args...);
    printf("%s\n", s.c_str());
}

void print<T>(T val) {
    String s = format("{}", val);
    printf("%s", s.c_str());
}

void println<T>(T val) {
    String s = format("{}", val);
    printf("%s\n", s.c_str());
}

void println() {
    printf("\n");
}

void std::print(const char* s) => print(s);
void std::println(const char* s) => println(s);
void std::print(String val) => print(val);
void std::println(String val) => println(val);
void std::print<T...>(const char* fmt, T... args) => print(fmt, args...);
void std::println<T...>(const char* fmt, T... args) => println(fmt, args...);
void std::print<T>(T val) => print(val);
void std::println<T>(T val) => println(val);
void std::println() => println();
