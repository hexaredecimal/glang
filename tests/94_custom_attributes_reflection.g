import std.reflect.attributes;
import std.string.compare;
import std.lib;

enum AuthRole {
  Guest,
  Admin
}

[[attribute]]
struct AuthConfig {
  AuthRole role;
  bool required;
  int level;
}

[[attribute]]
struct RateLimit {
  int rpm;
  double burst;
}

[[attribute]]
struct RouteMeta {
  const char* summary;
  AuthConfig auth;
  RateLimit limits;
}

[[attribute]]
struct Get {
  const char* path;
  RouteMeta meta
}

[[attribute]]
struct Ping { const char* endpoint }

[[attribute]]
struct Entity {
  const char* table;
  bool cached;
}

int g_handler_calls = 0;
int g_last_user_id = 0;

[[get(path = "/users/:id", meta = RouteMeta{
  summary: "Fetch user",
  auth: AuthConfig{role: AuthRole::Admin, required: true, level: 9},
  limits: RateLimit{rpm: 120, burst: 1.5}
})]]
void get_user() {
  g_handler_calls = g_handler_calls + 1;
}

[[Get(path: "/health")]]
void health_check(int code) {
  g_last_user_id = code;
}

[[entity(table = "users", cached = true)]]
struct UserRecord {
  int id;
  const char* email;
}

void expect(bool cond, int code) {
  if (!cond) std::exit(code);
}

void test_attributes() {
  auto all_attributes = Reflect::get_attributes();
  expect(all_attributes.length == 3, 1);

  auto all_attributes_with_shape = Reflect::get_attributes(
      Reflect::Attribute{name: "Get", fields: [Reflect::Attribute::Field{name: "path"}]});
  expect(all_attributes_with_shape.length == 2, 2);

  bool sawGetUser = false;
  bool sawHealthCheck = false;
  for (int i = 0; i < all_attributes_with_shape.length; ++i) {
    Reflect::AttributeInfo attr = all_attributes_with_shape[i];
    expect(attr.is_function, 3);
    expect(attr.function_ptr != nullptr, 4);
    expect(attr.data.is_object(), 5);
    expect(attr.data.has("path"), 6);

    if (std::string::compare(attr.target_name, "get_user") == 0) {
      sawGetUser = true;
      expect(std::string::compare(attr.data.get("path").as_string(), "/users/:id") == 0, 7);

      // Deep JSON-like nesting inspection across composed attribute structs
      Reflect::Value meta = attr.data.get("meta");
      expect(meta.is_object(), 8);
      expect(std::string::compare(meta.get("summary").as_string(), "Fetch user") == 0, 9);

      Reflect::Value auth = meta.get("auth");
      expect(std::string::compare(auth.get("role").as_string(), "Admin") == 0, 10);
      expect(auth.get("required").is_bool() && auth.get("required").as_bool(), 11);
      expect(auth.get("level").is_int() && auth.get("level").as_int() == 9, 12);

      Reflect::Value limits = meta.get("limits");
      expect(limits.get("rpm").as_int() == 120, 13);
      expect(limits.get("burst").is_float() && limits.get("burst").as_float() > 1.4, 14);

      expect(attr.data.get("missing").is_null(), 15);
      expect(attr.data.get("missing").get("deep").as_int_or(77) == 77, 16);

      // Keys preserved
      auto k = meta.keys();
      expect(k.length == 3 && meta.size() == 3, 17);

      // Invoke reflected function via function_ptr
      type VoidFn = void (*fn)();
      VoidFn fn = attr.function_ptr as VoidFn;
      fn();
      expect(g_handler_calls == 1, 18);
    }

    if (std::string::compare(attr.target_name, "health_check") == 0) {
      sawHealthCheck = true;
      expect(std::string::compare(attr.data.get("path").as_string(), "/health") == 0, 19);
      // Invoke parameterized reflected function via function_ptr
      auto fn2 = attr.function_ptr as (int) -> void;
      fn2(204);
      expect(g_last_user_id == 204, 20);
    }
  }
  expect(sawGetUser && sawHealthCheck, 21);

  auto entities = Reflect::get_attributes(
      Reflect::Attribute{name: "Entity", fields: [Reflect::Attribute::Field{name: "table"}]});
  expect(entities.length == 1, 22);
  expect(!entities[0].is_function, 23);
  expect(entities[0].function_ptr == nullptr, 24);
  expect(std::string::compare(entities[0].target_name, "UserRecord") == 0, 25);
  expect(std::string::compare(entities[0].data.get("table").as_string(), "users") == 0, 26);
  expect(entities[0].data.get("cached").as_bool(), 27);
}

int main() {
  test_attributes();
  return 0;
}
