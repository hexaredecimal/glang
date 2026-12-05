import std.json;
import std.result;
import std.option;
import std.string.compare;
import std.lib;

const char* fallback_error() => "lazy fallback";
int fallback_value() => 11;

Json get_user() => Json::new()
    .field("name", "Hello")
    .field("age", 10)
    .field("active", true);

void main() {
  Json user = get_user();
  auto decoded = Json::parse(stringify(&user));
  if (decoded.is_err()) std::exit(1);

  Json value = decoded.unwrap();
  if (value.get_string("name").unwrap().compare("Hello") != 0) {
    std::exit(2);
  }
  if (value.get_number("age").unwrap() != 10.0) std::exit(3);
  if (!value.get_bool("active").unwrap()) std::exit(4);
  if (value.get_string("missing").is_some()) std::exit(5);
  if (value.get_string("age").is_some()) std::exit(6);

  auto failure = std::error<int>("expected");
  if (!failure.is_err()) std::exit(7);
  if (failure.unwrap_err_or("fallback").compare("expected") != 0) {
    std::exit(8);
  }
  if (std::ok(1).unwrap_err_or("fallback").compare("fallback") != 0) {
    std::exit(9);
  }
  if (failure.unwrap_err_or(fallback_error).compare("expected") != 0) {
    std::exit(13);
  }
  if (std::ok(1).unwrap_err_or(fallback_error).compare("lazy fallback") != 0) {
    std::exit(14);
  }
  auto (errorValue, hasError) = failure.unwrap_err_safe();
  if (!hasError || errorValue.compare("expected") != 0) std::exit(10);

  auto empty = std::none<int>();
  if (!empty.is_none() || empty.unwrap_or(7) != 7) std::exit(11);
  if (empty.unwrap_or(fallback_value) != 11) std::exit(15);
  auto present = std::some(3);
  if (!present.is_some() || present.unwrap() != 3) std::exit(12);
}
