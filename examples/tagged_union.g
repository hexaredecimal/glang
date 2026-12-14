import std.any;
import std.string;
import std.math;
import std.container;
import std.option;
import std.result;
import std.fs;
import std.assert;
import std.container.array;
import std.low;
import std.symbol;
import std.string_builder;
import std.print;

struct A {}
struct B {}
struct Key {
  int[] values;
}

union C {A, B};

int count_items(int base, std::any ... values) =>
    base + values.length;

int main() {
  std::asm("_ = 1");
  std::any opaque = A{};
  std::string formatted = std::format("{} {} {}", 42, true, "glang");
  assert(formatted == "42 true glang", "heterogeneous formatting");
  std::string concatenated = "Glang";
  concatenated += "!";
  assert(concatenated == "Glang!", "stdlib string concatenation operators");
  std::println("formatted: {} {}", "glang", 42);
  std::println("empty variadic call");
  int (*counter)(int, ...) = count_items;
  assert(counter(5) == 5, "function pointer empty variadic slice");
  assert(counter(5, "item", true) == 7,
         "function pointer heterogeneous variadic slice");
  std::string text = "works";
  int textLength = text.length;
  std::string[] pieces = std::string::split(text, "o");
  assert(std::string::trim(" \tworks \n") == "works", "string trim");
  assert(std::string::trim("   ") == "", "trim all whitespace");
  assert(std::string::contains(text, "ork"), "string contains");
  assert(std::string::has_prefix(text, "wo"), "string prefix");
  assert(std::string::has_suffix(text, "ks"), "string suffix");
  assert(std::string::to_lower("HELLO") == "hello", "string lowercase");
  assert(std::string::to_upper("hello") == "HELLO", "string uppercase");
  assert(std::string::to_lower("É") == "é", "unicode lowercase");
  assert(std::string::trim(" text ") == "text", "unicode trim");
  assert(std::string::replace(text, "or", "ar") == "warks",
         "string replacement");
  assert(std::string::join(pieces, "-") == "w-rks",
         "string split and join");
  std::StringBuilder builder = std::StringBuilder::new();
  builder.append("hello");
  builder.append_line(" world");
  assert(builder.to_string() == "hello world\n", "string builder");
  assert(builder.length() == 12, "string builder length");
  builder.clear();
  assert(builder.is_empty(), "string builder clear");
  std::string joinedPath = "build" / "symbol-smoke.tmp";
  assert(std::fs::path::file_name(joinedPath) == "symbol-smoke.tmp",
         "filesystem path join operator");
  std::symbol symbol = :A, B, C:;
  assert(symbol.size() == 3, "symbol part count");
  assert(symbol.part(1) == "B,", "symbol part lookup");
  assert(symbol.contains("C"), "symbol part search");
  assert(unwrap_option(symbol.first()) == "A,", "symbol first part");
  assert(unwrap_option(symbol.last()) == "C", "symbol last part");
  assert(symbol.to_string() == "A, B, C", "symbol string conversion");
  int symbolMatch = switch (symbol) {
    case :A, B, C: -> 1
    default -> 0
  };
  assert(symbolMatch == 1, "symbol switch comparison");
  C c = A{};
  int result = switch (c) {
    case A{} -> 1
    case B{} -> 2
  };
  assert(result == 1, "tagged union dispatch");
  double root = sqrt(81.0);
  assert(root == 9.0, "generic square root");
  std::List<int> values = std::List<int>::new();
  values.push(result);
  std::Option<int> last = values.pop();
  assert(is_some(last), "Option contains popped value");
  assert(unwrap_option(last) == result, "Option payload");
  std::Result<int> outcome = ok(result);
  assert(is_ok(outcome), "Result contains success");
  assert(unwrap(outcome) == result, "Result payload");
  std::Array<int, 1> array = std::Array<int, 1>::new();
  array.set(0, result);
  assert(array.length == 1, "fixed array length");
  assert(array.get(0) == result, "Array indexing");
  int arraySum = 0;
  for (int item : array) {
    arraySum += item;
  }
  assert(arraySum == result, "std::Array range iteration");
  int[2] fixed = [result, result];
  int fixedSum = 0;
  for (int item : fixed) {
    fixedSum += item;
  }
  assert(fixedSum == result * 2, "built-in array range iteration");
  int stringCount = 0;
  for (char character : text) {
    stringCount += 1;
  }
  assert(stringCount == text.length, "string range iteration");
  std::Set<int> seen = std::Set<int>::new();
  seen.add(result);
  bool found = seen.contains(result);
  int[std::string] scores = [:];
  scores.set("glang", result);
  int score = scores.get("glang");
  assert(score == result && scores.contains("glang"),
         "built-in hashmap UFCS");
  assert(values.size() == 0, "List size");
  values.push(result);
  int listSum = 0;
  for (int item : values) {
    listSum += item;
  }
  assert(listSum == result, "List range iteration");
  assert(seen.size() == 1, "Set size");
  int setSum = 0;
  for (int item : seen) {
    setSum += item;
  }
  assert(setSum == result, "Set range iteration");
  assert(scores.size() == 1, "Map size");
  int mapSum = 0;
  for (auto entry : scores) {
    mapSum += entry.second;
  }
  assert(mapSum == result, "built-in hashmap range iteration");
  assert(textLength == 5, "string length");
  assert(pieces.length == 2, "slice length");
  Key firstKey = Key{values: [1, 2]};
  Key secondKey = Key{values: [1, 2]};
  assert(firstKey == secondKey, "structural equality");
  int[Key] keyed = [firstKey: 7];
  assert(keyed[secondKey].0 == 7, "aggregate hashmap key");
  assert(keyed[secondKey].1, "aggregate hashmap key lookup");
  std::Stack<int> stack = std::Stack<int>::new();
  stack.push(result);
  assert(unwrap_option(stack.top()) == result, "Stack top");
  int stackSum = 0;
  for (int item : stack) {
    stackSum += item;
  }
  assert(stackSum == result, "Stack range iteration");
  std::Queue<int> queue = std::Queue<int>::new();
  queue.enqueue(result);
  assert(unwrap_option(queue.front()) == result, "Queue front");
  int queueSum = 0;
  for (int item : queue) {
    queueSum += item;
  }
  assert(queueSum == result, "Queue range iteration");
  assert(unwrap_option(queue.dequeue()) == result, "Queue dequeue");
  bool hasText = contains(text, "or");
  std::Result<std::string> source =
      std::fs::read_file("examples/tagged_union.g");
  std::Result<bool> fileWritten =
      std::fs::write_file("build/fs-smoke.tmp", "glang\n");
  assert(is_ok(fileWritten), "write file");
  std::Result<std::string> fileContent =
      std::fs::read_file("build/fs-smoke.tmp");
  assert(is_ok(fileContent), "read file");
  assert(unwrap(fileContent) == "glang\n", "filesystem content");
  assert(unwrap(std::fs::remove_file("build/fs-smoke.tmp")), "remove file");
  assert(!unwrap(std::fs::exists("build/fs-smoke.tmp")), "filesystem exists");
  assert(std::fs::path::file_name("build/fs-smoke.tmp") == "fs-smoke.tmp",
         "filesystem path module");
  return 0;
}
