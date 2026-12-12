import std.assert;
import std.any;
import std.string;
import std.print;
import std.string_builder;
import std.symbol;
import std.option;
import std.result;
import std.math;
import std.container.array;
import std.container.list;
import std.container.map;
import std.container.set;
import std.container.stack;
import std.container.queue;
import std.fs;
import std.fs.path;

int main() {
    std::string phrase = "  Glang Library  ";
    assert(std::string::trim(phrase) == "Glang Library", "string trim");
    assert(std::string::contains(phrase, "Library"), "string contains");
    assert(std::string::has_prefix(phrase, "  Glang"), "string prefix");
    assert(std::string::has_suffix(phrase, "Library  "), "string suffix");
    assert(std::string::to_lower("HELLO") == "hello", "string lowercase");
    assert(std::string::to_upper("hello") == "HELLO", "string uppercase");
    assert(std::string::replace("one fish", "fish", "bird") == "one bird",
           "string replace");
    std::string[] pieces = std::string::split("red,green,blue", ",");
    assert(pieces.length == 3 && pieces[1] == "green", "string split");
    assert(std::string::join(pieces, "|") == "red|green|blue", "string join");
    std::string concatenated = "source";
    concatenated += " library";
    assert(concatenated == "source library", "stdlib string + and +=");

    std::StringBuilder builder = std::StringBuilder::new();
    builder.append("hello");
    builder.append_line(" world");
    assert(builder.to_string() == "hello world\n", "string builder append");
    assert(builder.length() == 12, "string builder length");
    builder.clear();
    assert(builder.is_empty(), "string builder clear");

    std::symbol query = :users, name, email:;
    assert(query.size() == 3 && query.part(1) == "name,",
           "symbol literals and part access");
    assert(query.contains("email"), "symbol membership");
    assert(query.to_string() == "users, name, email", "symbol conversion");
    assert(unwrap_option(query.first()) == "users,",
           "symbol first part and Option");
    assert(unwrap_option(query.last()) == "email",
           "symbol last part and Option");
    int symbol_case = switch (query) {
        case :users, name, email: -> 1
        default -> 0
    };
    assert(symbol_case == 1, "symbol switch case");

    std::Array<int, 3> array = std::Array<int, 3>::new();
    array.set(0, 4);
    array.set(1, 5);
    array.set(2, 6);
    int array_sum = 0;
    for (int value : array) {
        array_sum += value;
    }
    assert(array.length == 3 && array.get(1) == 5 && array_sum == 15,
           "fixed-size standard array and iterator");

    std::List<int> list = std::List<int>::new();
    list.push(10);
    list.push(20);
    assert(list.size() == 2 && list.get(0) == 10, "list operations");
    assert(unwrap_option(list.pop()) == 20, "list pop and Option");

    std::Set<int> set = std::Set<int>::new();
    set.add(3);
    set.add(3);
    set.add(7);
    assert(set.size() == 2 && set.contains(7), "set uniqueness and lookup");

    int[std::string] table = [:];
    table.set("answer", 42);
    assert(table.size() == 1 && table.get("answer") == 42,
           "built-in hashmap helpers");
    assert(table.contains("answer"), "hashmap membership");
    table.remove("answer");
    assert(!table.contains("answer"), "hashmap removal");

    std::Stack<int> stack = std::Stack<int>::new();
    stack.push(1);
    stack.push(2);
    assert(unwrap_option(stack.top()) == 2, "stack top");
    assert(unwrap_option(stack.pop()) == 2, "stack pop");

    std::Queue<int> queue = std::Queue<int>::new();
    queue.enqueue(1);
    queue.enqueue(2);
    assert(unwrap_option(queue.front()) == 1, "queue front");
    assert(unwrap_option(queue.dequeue()) == 1, "queue dequeue");

    std::Option<int> some_value = some(11);
    assert(is_some(some_value) && unwrap_option(some_value) == 11,
           "Option constructors and unwrap");
    std::Option<int> no_value = none<int>();
    assert(is_none(no_value), "empty Option");
    std::Result<int> success = ok(12);
    std::Result<int> failure = err<int>("failure");
    assert(is_ok(success) && unwrap(success) == 12, "Result success");
    assert(is_err(failure) && unwrap_or(failure, 13) == 13,
           "Result error and fallback");

    assert(abs(-4) == 4 && min(2, 3) == 2 && max(2, 3) == 3,
           "generic absolute value and extrema");
    assert(sqrt(81.0) == 9.0, "generic square root");
    assert(pow(2, 5) == 32, "generic power");
    assert(factorial(5) == 120, "generic factorial");
    assert(clamp(12, 0, 10) == 10, "generic clamp");

    std::string path = "build" / "tests" / "stdlib-fixture.txt";
    assert(std::fs::path::file_name(path) == "stdlib-fixture.txt",
           "filesystem path join and filename");
    std::Result<bool> written = std::fs::write_file(path, "first");
    assert(is_ok(written), "filesystem write");
    std::Result<bool> appended = std::fs::append_file(path, " second");
    assert(is_ok(appended), "filesystem append");
    std::Result<std::string> content = std::fs::read_file(path);
    assert(is_ok(content) && unwrap(content) == "first second",
           "filesystem read");
    assert(is_ok(std::fs::exists(path)) && unwrap(std::fs::exists(path)),
           "filesystem exists");
    std::Result<bool> file_check = std::fs::is_file(path);
    assert(is_ok(file_check) && unwrap(file_check), "filesystem is_file");
    std::string[] lines_to_write = ["first line", "second line"];
    std::Result<bool> lines_written = std::fs::write_lines(path, lines_to_write);
    assert(is_ok(lines_written), "filesystem write_lines");
    std::Result<std::string[]> lines_read = std::fs::read_lines(path);
    assert(is_ok(lines_read) && unwrap(lines_read).length == 2 &&
               unwrap(lines_read)[1] == "second line",
           "filesystem read_lines");
    std::Result<bool> removed = std::fs::remove_file(path);
    assert(is_ok(removed) && unwrap(removed), "filesystem removal");
    std::Result<bool> gone = std::fs::exists(path);
    assert(is_ok(gone) && !unwrap(gone), "filesystem absence after removal");

    std::string formatted = std::format("{} {}", "Glang", 42);
    assert(formatted == "Glang 42", "format with heterogeneous values");
    std::println("standard library tests passed: {}", formatted);
    return 0;
}
