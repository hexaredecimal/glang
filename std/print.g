import std.prelude;
import std.low;
import std.string;

void std::println(std::string pattern, std::any ... args) {
    std::string rendered = std::format(pattern, args);
    std::asm("fmt.Println(rendered)");
}
