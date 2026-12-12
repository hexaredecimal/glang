import std.async;
import std.reflect.attributes;
import std.reflect.value;
import std.container.list;
import std.option;
import std.string;
import std.string.compare;
import std.result;

[[attribute]]
struct get {
  const char* path;
}

[[attribute]]
struct post {
  const char* path;
}

[[attribute]]
struct put {
  const char* path;
}

[[attribute]]
struct delete {
  const char* path;
}

[[attribute]]
struct patch {
  const char* path;
}

[[attribute]]
struct route {
  const char* method;
  const char* path;
}

struct PathParam {
  String name;
  String value;
}

struct Request {
  String method;
  String path;
  String body;
  List<PathParam> path_params;
}

std::Option<String> Request::path_param(Request* self, const char* name) {
  if (self == nullptr || name == nullptr) {
    return std::none();
  }
  for (int i = 0; i < self.path_params.length; i = i + 1) {
    PathParam param = self.path_params[i];
    if (std::string::compare(param.name.c_str(), name) == 0) {
      return std::some(param.value);
    }
  }
  return std::none();
}

struct Response {
  int status;
  String content_type;
  String body;
}

Response Response::new(int status, String content_type, String body) {
  Response response;
  response.status = status;
  response.content_type = content_type;
  response.body = body;
  return response;
}

Response Response::text(int status, String body) =>
    Response::new(status, String::from("text/plain; charset=utf-8"), body);

Response Response::json(int status, String body) =>
    Response::new(status, String::from("application/json"), body);

type Handler = (Request*) -> Response;
type ReflectedHandler = Task<Response> (*fn)(Request*);
type Dispatch = int (*fn)(void*, const char*, const char*, const char*, void*);

struct RouteEntry {
  String method;
  String path;
  Handler handler;
  ReflectedHandler reflected_handler;
  bool from_attribute;
}

struct Router {
  List<RouteEntry> entries;
}

Router Router::new() {
  Router router;
  router.entries = List<RouteEntry>::new();
  return router;
}

Router Router::add(const Router* self, const char* method, const char* path,
                   Handler handler) {
  Router result = Router::new();
  for (int i = 0; i < self.entries.length; i = i + 1) {
    result.entries.push(self.entries[i]);
  }
  RouteEntry entry;
  entry.method = String::from(method);
  entry.path = String::from(path);
  entry.handler = handler;
  entry.reflected_handler = nullptr;
  entry.from_attribute = false;
  result.entries.push(entry);
  return result;
}

Router Router::get(const Router* self, const char* path, Handler handler) =>
    Router::add(self, "GET", path, handler);

Router Router::post(const Router* self, const char* path, Handler handler) =>
    Router::add(self, "POST", path, handler);

Router Router::put(const Router* self, const char* path, Handler handler) =>
    Router::add(self, "PUT", path, handler);

Router Router::delete(const Router* self, const char* path, Handler handler) =>
    Router::add(self, "DELETE", path, handler);

Router Router::patch(const Router* self, const char* path, Handler handler) =>
    Router::add(self, "PATCH", path, handler);

int Router::route_count(const Router* self) => self.entries.length;

Router Router::discover_attributes(const Router* self) {
  Router result = Router::new();
  for (int i = 0; i < self.entries.length; i = i + 1) {
    result.entries.push(self.entries[i]);
  }
  auto attributes = Reflect::get_attributes();
  for (int i = 0; i < attributes.length; i = i + 1) {
    Reflect::AttributeInfo attr = attributes[i];
    if (!attr.is_function || attr.function_ptr == nullptr ||
        attr.target_name == nullptr) {
      continue;
    }
    const char* method = attribute_method(attr);
    const char* path = get(attr.data, "path").as_string();
    if (method[0] == '\0' || path[0] == '\0') {
      continue;
    }
    RouteEntry entry;
    entry.method = String::from(method);
    entry.path = String::from(path);
    entry.reflected_handler = attr.function_ptr as ReflectedHandler;
    entry.from_attribute = true;
    result.entries.push(entry);
  }
  return result;
}

[[cpp_include("glang/network/nghttp2_server.hpp"), extern, c_abi,
  link_name("glang_network_serve")]]
int __network_serve(const char* host, ushort port, int backlog,
                    int max_connections, void* router, Dispatch dispatch);

[[extern, c_abi, link_name("glang_network_set_status")]]
void __network_set_status(void* output, int status);

[[extern, c_abi, link_name("glang_network_set_content_type")]]
void __network_set_content_type(void* output, const char* value);

[[extern, c_abi, link_name("glang_network_set_body")]]
void __network_set_body(void* output, const char* value, size_t length);

[[extern, c_abi, link_name("glang_network_last_error")]]
const char* __network_last_error();

const char* attribute_method(Reflect::AttributeInfo attr) {
  if (attr.name == "get") {
    return "GET";
  }
  if (attr.name == "post") {
    return "POST";
  }
  if (attr.name == "put") {
    return "PUT";
  }
  if (attr.name == "delete") {
    return "DELETE";
  }
  if (attr.name == "patch") {
    return "PATCH";
  }
  if (attr.name == "route") {
    return get(attr.data, "method").as_string();
  }
  return "";
}

bool route_path_matches(const char* pattern, const char* request_path,
                      List<PathParam>* captured) {
  if (pattern == nullptr || request_path == nullptr) {
    return false;
  }
  int pattern_index = 0;
  int request_index = 0;
  if (pattern[pattern_index] == '/') {
    pattern_index = pattern_index + 1;
  }
  if (request_path[request_index] == '/') {
    request_index = request_index + 1;
  }

  while (true) {
    int pattern_start = pattern_index;
    while (pattern[pattern_index] != '\0' && pattern[pattern_index] != '/' &&
         pattern[pattern_index] != '?') {
    pattern_index = pattern_index + 1;
    }
    int request_start = request_index;
    while (request_path[request_index] != '\0' &&
         request_path[request_index] != '/' &&
         request_path[request_index] != '?') {
    request_index = request_index + 1;
    }

    int pattern_length = pattern_index - pattern_start;
    int request_length = request_index - request_start;
    int name_start = pattern_start;
    int name_length = pattern_length;
    bool is_parameter = false;
    if (pattern_length >= 3 && pattern[pattern_start] == '{' &&
      pattern[pattern_start + pattern_length - 1] == '}') {
    name_start = pattern_start + 1;
    name_length = pattern_length - 2;
    is_parameter = true;
    } else if (pattern_length >= 2 && pattern[pattern_start] == ':') {
    name_start = pattern_start + 1;
    name_length = pattern_length - 1;
    is_parameter = true;
    }

    if (is_parameter) {
    if (request_length == 0 || name_length == 0) {
      return false;
    }
    if (captured != nullptr) {
      PathParam param;
      param.name = String::from(pattern + name_start, name_length as ulong);
      param.value =
          String::from(request_path + request_start, request_length as ulong);
      captured.push(param);
    }
    } else {
    if (pattern_length != request_length) {
      return false;
    }
    for (int i = 0; i < pattern_length; i = i + 1) {
      if (pattern[pattern_start + i] != request_path[request_start + i]) {
        return false;
      }
    }
    }

    bool pattern_done = pattern[pattern_index] == '\0' ||
                      pattern[pattern_index] == '?';
    bool request_done = request_path[request_index] == '\0' ||
                      request_path[request_index] == '?';
    if (pattern_done || request_done) {
    return pattern_done && request_done;
    }
    if (pattern[pattern_index] != '/' || request_path[request_index] != '/') {
    return false;
    }
    pattern_index = pattern_index + 1;
    request_index = request_index + 1;
  }
}

bool route_path_matches(const char* pattern, const char* request_path) {
  return route_path_matches(pattern, request_path, nullptr);
}

int dispatch_request(void* router_ptr, const char* method, const char* path,
                     const char* body, void* output) {
  Router* router = router_ptr as Router*;
  bool path_found = false;
  for (int i = 0; i < router.entries.length; i = i + 1) {
    RouteEntry entry = router.entries[i];
    List<PathParam> path_params = List<PathParam>::new();
    if (!route_path_matches(entry.path.c_str(), path, &path_params)) {
      continue;
    }
    path_found = true;
    if (std::string::compare_ignore_case(entry.method.c_str(), method) != 0) {
      continue;
    }

    Request request;
    request.method = String::from(method);
    request.path = String::from(path);
    request.body = String::from(body);
    request.path_params = path_params;
    Response response;
    if (entry.from_attribute) {
      response = block_on(entry.reflected_handler(&request));
    } else {
      response = entry.handler(&request);
    }
    __network_set_status(output, response.status);
    __network_set_content_type(output, response.content_type.c_str());
    __network_set_body(output, response.body.c_str(),
                       response.body.length as size_t);
    return 0;
  }

  if (path_found) {
    __network_set_status(output, 405);
    __network_set_content_type(output, "text/plain; charset=utf-8");
    __network_set_body(output, "Method Not Allowed", 18 as size_t);
    return 0;
  }

  __network_set_status(output, 404);
  __network_set_content_type(output, "text/plain; charset=utf-8");
  __network_set_body(output, "Not Found", 9 as size_t);
  return 0;
}

struct Config {
  String host;
  ushort port;
  int backlog;
  int max_connections;
}

Config Config::new() {
  Config config;
  config.host = String::from("127.0.0.1");
  config.port = 8080 as ushort;
  config.backlog = 64;
  config.max_connections = 0;
  return config;
}

type RouteConfigurator = (Router) -> Router;

struct ServerBuilder {
  Config config;
  Router router;
}

struct Server {
  Config config;
  Router router;
}

ServerBuilder Server::new() {
  ServerBuilder builder;
  builder.config = Config::new();
  builder.router = Router::new();
  return builder;
}

ServerBuilder ServerBuilder::config(ServerBuilder* self, Config config) {
  self.config = config;
  return *self;
}

ServerBuilder ServerBuilder::port(ServerBuilder* self, ushort port) {
  self.config.port = port;
  return *self;
}

ServerBuilder ServerBuilder::routes(ServerBuilder* self,
                                    RouteConfigurator configure) {
  self.router = configure(self.router);
  return *self;
}

Server ServerBuilder::build(ServerBuilder* self) {
  Server server;
  server.config = self.config;
  server.router = self.router;
  return server;
}

/// Run a sequential cleartext HTTP/2 prior-knowledge server.
/// Attribute-based async handlers are eagerly completed with `block_on`.
Result<int> Server::run(Server* self) {
  if (self == nullptr) {
    return std::error("Server is null");
  }
  int result = __network_serve(self.config.host.c_str(), self.config.port,
                               self.config.backlog,
                               self.config.max_connections,
                               &self.router as void*,
                               dispatch_request);
  if (result < 0) {
    return std::error(__network_last_error());
  }
  return std::ok(result);
}
