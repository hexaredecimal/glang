import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.string;
import std.string.builder;
import std.binary;
import std.convert;
import std.container.list;
import std.container.map;
import std.codec.json;
import std.reflect;
import std.concurrency.channel;
import std.network.tcp;
import std.web.widget;

/// Supported HTTP request methods.
enum std::network::Method {
    Get,
    Post,
    Put,
    Delete,
    Patch,
    Head,
    Options,
    Any
}

/// Convert an HTTP method name (e.g. `"GET"`) into `std::network::Method`.
std::network::Method std::network::parse_method(std::string m) {
    std::string up = std::string::to_upper(std::string::trim(m));
    if (up == "GET") { return std::network::Method::Get; }
    if (up == "POST") { return std::network::Method::Post; }
    if (up == "PUT") { return std::network::Method::Put; }
    if (up == "DELETE") { return std::network::Method::Delete; }
    if (up == "PATCH") { return std::network::Method::Patch; }
    if (up == "HEAD") { return std::network::Method::Head; }
    if (up == "OPTIONS") { return std::network::Method::Options; }
    return std::network::Method::Any;
}

/// Convert a `std::network::Method` enum variant into its wire method name.
std::string std::network::method_name(std::network::Method m) =>
    switch (m) {
        case std::network::Method::Get -> "GET"
        case std::network::Method::Post -> "POST"
        case std::network::Method::Put -> "PUT"
        case std::network::Method::Delete -> "DELETE"
        case std::network::Method::Patch -> "PATCH"
        case std::network::Method::Head -> "HEAD"
        case std::network::Method::Options -> "OPTIONS"
        case std::network::Method::Any -> "*"
    };

/// Standard HTTP/1.1 reason phrase for status code `code`.
std::string std::network::status_reason(int code) {
    if (code == 100) { return "Continue"; }
    if (code == 101) { return "Switching Protocols"; }
    if (code == 200) { return "OK"; }
    if (code == 201) { return "Created"; }
    if (code == 202) { return "Accepted"; }
    if (code == 204) { return "No Content"; }
    if (code == 301) { return "Moved Permanently"; }
    if (code == 302) { return "Found"; }
    if (code == 304) { return "Not Modified"; }
    if (code == 307) { return "Temporary Redirect"; }
    if (code == 308) { return "Permanent Redirect"; }
    if (code == 400) { return "Bad Request"; }
    if (code == 401) { return "Unauthorized"; }
    if (code == 403) { return "Forbidden"; }
    if (code == 404) { return "Not Found"; }
    if (code == 405) { return "Method Not Allowed"; }
    if (code == 408) { return "Request Timeout"; }
    if (code == 409) { return "Conflict"; }
    if (code == 413) { return "Payload Too Large"; }
    if (code == 415) { return "Unsupported Media Type"; }
    if (code == 422) { return "Unprocessable Entity"; }
    if (code == 429) { return "Too Many Requests"; }
    if (code == 500) { return "Internal Server Error"; }
    if (code == 502) { return "Bad Gateway"; }
    if (code == 503) { return "Service Unavailable"; }
    return "OK";
}

/// Server-Sent Event frame streamed from `Response::sse(ch)`.
struct std::network::SseEvent {
    std::string event;
    std::string data;
    std::string id;
    bool done;
}

/// Construct a default unnamed SSE data event.
std::network::SseEvent std::network::SseEvent::msg(std::string data) =>
    std::network::SseEvent{event: "", data: data, id: "", done: false};

/// Construct a named SSE event with `event` and `data`.
std::network::SseEvent std::network::SseEvent::named(std::string event, std::string data) =>
    std::network::SseEvent{event: event, data: data, id: "", done: false};

/// Construct a named SSE event with `id`.
std::network::SseEvent std::network::SseEvent::with_id(std::string id, std::string event, std::string data) =>
    std::network::SseEvent{event: event, data: data, id: id, done: false};

/// Signal clean end-of-stream for an SSE channel.
std::network::SseEvent std::network::SseEvent::finish() =>
    std::network::SseEvent{event: "", data: "", id: "", done: true};

/// Incoming HTTP/1.1 request context passed to handlers and Axum-style extractors.
struct std::network::Request {
    std::network::Method method;
    std::string method_str;
    std::string path;
    std::string raw_target;
    std::string query_string;
    std::string version;
    std::string[std::string] headers;
    std::string[std::string] params;
    std::string[std::string] query;
    uchar[] raw_body;
    std::string body;
    std::any state;
    std::any[std::string] extensions;
    std::string remote_addr;
}

/// Create an empty HTTP request (useful for unit tests and middleware simulation).
std::network::Request std::network::Request::new(std::network::Method method, std::string target) {
    std::string path_part = target;
    std::string qs_part = "";
    auto split_res = std::string::cut(target, "?");
    if (is_some(split_res)) {
        auto (p, q) = unwrap_option(split_res);
        path_part = p;
        qs_part = q;
    }
    return std::network::Request{
        method: method,
        method_str: std::network::method_name(method),
        path: path_part,
        raw_target: target,
        query_string: qs_part,
        version: "HTTP/1.1",
        headers: [:],
        params: [:],
        query: std::network::parse_query(qs_part),
        raw_body: [],
        body: "",
        state: nullptr,
        extensions: [:],
        remote_addr: ""
    };
}

/// Concise request constructors for tests and middleware simulation.
std::network::Request std::network::Request::get(std::string target) =>
    std::network::Request::new(std::network::Method::Get, target);

std::network::Request std::network::Request::post(std::string target) =>
    std::network::Request::new(std::network::Method::Post, target);

std::network::Request std::network::Request::put(std::string target) =>
    std::network::Request::new(std::network::Method::Put, target);

std::network::Request std::network::Request::patch(std::string target) =>
    std::network::Request::new(std::network::Method::Patch, target);

std::network::Request std::network::Request::del(std::string target) =>
    std::network::Request::new(std::network::Method::Delete, target);

/// Report whether path parameter `key` is present.
bool has_param(std::network::Request self, std::string key) =>
    contains(self.params, key);

/// Report whether query parameter `key` is present.
bool has_query(std::network::Request self, std::string key) =>
    contains(self.query, key);

/// Report whether header `key` is present (case-insensitive).
bool has_header(std::network::Request self, std::string key) =>
    contains(self.headers, std::string::to_lower(key));

/// Extract an `application/x-www-form-urlencoded` body field, or `fallback`.
std::string form_or(std::network::Request self, std::string key, std::string fallback) =>
    get_or(std::network::parse_query(self.body), key, fallback);

/// Extract a path parameter `:name` / `{name}` if present.
std::Option<std::string> param(std::network::Request self, std::string key) =>
    get_opt(self.params, key);

/// Extract a path parameter or return `fallback`.
std::string param_or(std::network::Request self, std::string key, std::string fallback) =>
    get_or(self.params, key, fallback);

/// Extract and parse an integer path parameter.
std::Result<int> param_int(std::network::Request self, std::string key) {
    std::Option<std::string> raw = get_opt(self.params, key);
    if (is_none(raw)) {
        return std::error<int>("missing path parameter: " + key);
    }
    return std::convert::parse_int(unwrap_option(raw));
}

/// Extract a query parameter by `key`.
std::Option<std::string> query_param(std::network::Request self, std::string key) =>
    get_opt(self.query, key);

/// Extract a query parameter by `key`, or `fallback` when absent.
std::string query_or(std::network::Request self, std::string key, std::string fallback) =>
    get_or(self.query, key, fallback);

/// Case-insensitive header lookup on `self`.
std::Option<std::string> header(std::network::Request self, std::string key) =>
    get_opt(self.headers, std::string::to_lower(key));

/// Attach or override a request header (stored with lowercase key).
std::network::Request with_header(std::network::Request self, std::string key, std::string value) {
    set(&self.headers, std::string::to_lower(key), value);
    return self;
}

/// Set request body string and raw bytes.
std::network::Request with_body(std::network::Request self, std::string body) {
    self.body = body;
    self.raw_body = std::binary::to_bytes(body);
    return self;
}

/// Deserialize the JSON request body into `T`.
std::Result<T> json<T>(std::network::Request self) =>
    std::codec::json::decode<T>(self.body);

/// Unbox a reflected/boxed `std::any` into `T` safely, returning `Err` if absent or incompatible.
std::Result<T> std::network::try_unbox<T>(std::any boxed, std::string label) {
    if (std::low::asm<bool>("boxed == nil")) {
        return std::error<T>(label + " not present");
    }
    T out;
    std::any dst = &out;
    bool ok_cast = std::low::asm<bool>(
        "func() bool {\n  rv := reflect.ValueOf(boxed)\n  dv := reflect.ValueOf(dst).Elem()\n  if rv.Type().AssignableTo(dv.Type()) {\n    dv.Set(rv)\n    return true\n  }\n  if rv.Type().ConvertibleTo(dv.Type()) {\n    dv.Set(rv.Convert(dv.Type()))\n    return true\n  }\n  return false\n}()"
    );
    if (!ok_cast) {
        return std::error<T>(label + " has incompatible type");
    }
    return std::ok(out);
}

/// Extract shared router state `S` injected via `Router::with_state`.
std::Result<S> state_as<S>(std::network::Request self) =>
    std::network::try_unbox<S>(self.state, "router state");

/// Store a typed request extension value `val` under `key` (useful in middleware).
std::network::Request with_extension<V>(std::network::Request self, std::string key, V val) {
    std::any boxed = val;
    set(&self.extensions, key, boxed);
    return self;
}

/// Retrieve a typed request extension stored under `key`.
std::Option<V> extension<V>(std::network::Request self, std::string key) {
    std::Option<std::any> raw_opt = get_opt(self.extensions, key);
    if (is_none(raw_opt)) {
        return none<V>();
    }
    std::Result<V> res = std::network::try_unbox<V>(unwrap_option(raw_opt), "extension");
    if (is_error(res)) {
        return none<V>();
    }
    return some(unwrap(res));
}

/// Concrete HTTP/1.1 response payload (status, headers, body, or Streaming SSE channel).
struct std::network::HttpResponse {
    int status;
    std::string[std::string] headers;
    uchar[] body_bytes;
    std::string body;
    bool is_sse;
    std::channel<std::network::SseEvent> sse_channel;
}

/// HTTP response value produced by handlers, middleware, and the HTTP client.
///
/// A `Response` is either a concrete `HttpResponse` or a `std::web::Widget`
/// rendered as an HTML document response (`200 OK`, `text/html; charset=utf-8`).
union std::network::Response {
    std::network::HttpResponse,
    std::web::Widget
}

/// Build a concrete non-streaming `HttpResponse` with `content_type`.
std::network::HttpResponse std::network::http_response_new(
    int status,
    std::string body,
    std::string content_type
) {
    std::string[std::string] hdrs = [:];
    set(&hdrs, "content-type", content_type);
    return std::network::HttpResponse{
        status: status,
        headers: hdrs,
        body_bytes: std::binary::to_bytes(body),
        body: body,
        is_sse: false,
        sse_channel: std::channel<std::network::SseEvent>::buffered(1)
    };
}

/// Construct an HTTP response with `status` and plain text `body`.
std::network::Response std::network::Response::new(int status, std::string body) {
    std::network::HttpResponse r = std::network::http_response_new(
        status,
        body,
        "text/plain; charset=utf-8"
    );
    return r;
}

/// Construct a `200 OK` plain text response.
std::network::Response std::network::Response::ok(std::string body) =>
    std::network::Response::new(200, body);

/// Construct a `200 OK` `text/plain` response (Axum helper).
std::network::Response std::network::text(std::string body) =>
    std::network::Response::new(200, body);

/// Construct a `200 OK` `text/html` response.
std::network::Response std::network::html(std::string body) {
    std::network::HttpResponse r = std::network::http_response_new(
        200,
        body,
        "text/html; charset=utf-8"
    );
    return r;
}

/// Construct a `200 OK` raw JSON response without re-encoding.
std::network::Response std::network::json_raw(std::string raw_json) {
    std::network::HttpResponse r = std::network::http_response_new(
        200,
        raw_json,
        "application/json; charset=utf-8"
    );
    return r;
}

/// Serialize `value` as JSON and construct a `200 OK` `application/json` response.
std::network::Response std::network::json<T>(T value) {
    std::Result<std::string> encoded = std::codec::json::encode<T>(value);
    if (is_error(encoded)) {
        return std::network::internal_error(unwrap_error(encoded));
    }
    return std::network::json_raw(unwrap(encoded));
}

/// Serialize `value` as JSON with custom HTTP status `code`.
std::network::Response std::network::status_json<T>(int code, T value) {
    std::network::Response r = std::network::json<T>(value);
    return with_status(r, code);
}

/// Construct a response with custom HTTP `code` and plain text `body`.
std::network::Response std::network::status(int code, std::string body) =>
    std::network::Response::new(code, body);

/// Construct a `302 Found` redirect response to `location`.
std::network::Response std::network::redirect(std::string location) {
    std::network::HttpResponse r = std::network::http_response_new(
        302,
        "",
        "text/plain; charset=utf-8"
    );
    set(&r.headers, "location", location);
    return r;
}

/// Construct a `201 Created` response with plain text `body`.
std::network::Response std::network::created(std::string body) =>
    std::network::Response::new(201, body);

/// Construct a `202 Accepted` response with plain text `body`.
std::network::Response std::network::accepted(std::string body) =>
    std::network::Response::new(202, body);

/// Construct a `204 No Content` response.
std::network::Response std::network::no_content() =>
    std::network::Response::new(204, "");

/// Construct a `204 No Content` response with an explicit status code.
std::network::Response std::network::empty(int code) =>
    std::network::Response::new(code, "");

/// Construct a `400 Bad Request` response.
std::network::Response std::network::bad_request(std::string msg) =>
    std::network::Response::new(400, msg);

/// Construct a `401 Unauthorized` response.
std::network::Response std::network::unauthorized(std::string msg) =>
    std::network::Response::new(401, msg);

/// Construct a `404 Not Found` response.
std::network::Response std::network::not_found(std::string msg) =>
    std::network::Response::new(404, msg);

/// Construct a `403 Forbidden` response.
std::network::Response std::network::forbidden(std::string msg) =>
    std::network::Response::new(403, msg);

/// Construct a `405 Method Not Allowed` response.
std::network::Response std::network::method_not_allowed(std::string msg) =>
    std::network::Response::new(405, msg);

/// Construct a `409 Conflict` response.
std::network::Response std::network::conflict(std::string msg) =>
    std::network::Response::new(409, msg);

/// Construct a `422 Unprocessable Entity` response.
std::network::Response std::network::unprocessable(std::string msg) =>
    std::network::Response::new(422, msg);

/// Construct a `429 Too Many Requests` response.
std::network::Response std::network::too_many_requests(std::string msg) =>
    std::network::Response::new(429, msg);

/// Construct a `500 Internal Server Error` response.
std::network::Response std::network::internal_error(std::string msg) =>
    std::network::Response::new(500, msg);

/// Convert any `Response` variant into a concrete `HttpResponse`.
///
/// `std::web::Widget` responses are rendered to HTML with status `200 OK`
/// and `content-type: text/html; charset=utf-8`.
std::network::HttpResponse std::network::to_http_response(std::network::Response self) =>
    switch (self) {
        case std::network::HttpResponse h -> h
        case std::web::Widget w -> {
            std::string rendered = std::web::render_widget(w);
            std::string[std::string] hdrs = [:];
            set(&hdrs, "content-type", "text/html; charset=utf-8");
            yield std::network::HttpResponse{
                status: 200,
                headers: hdrs,
                body_bytes: std::binary::to_bytes(rendered),
                body: rendered,
                is_sse: false,
                sse_channel: std::channel<std::network::SseEvent>::buffered(1)
            };
        }
    };

/// Return the HTTP status code of a `Response`.
int status(std::network::Response self) =>
    std::network::to_http_response(self).status;

/// Return the textual body of a `Response` (rendering `Widget` values as HTML).
std::string body(std::network::Response self) =>
    std::network::to_http_response(self).body;

/// Return the raw body bytes of a `Response` (rendering `Widget` values as HTML).
uchar[] body_bytes(std::network::Response self) =>
    std::network::to_http_response(self).body_bytes;

/// Return the header map of a `Response`.
std::string[std::string] headers(std::network::Response self) =>
    std::network::to_http_response(self).headers;

/// Report whether a `Response` is a streaming Server-Sent Events response.
bool is_sse(std::network::Response self) =>
    std::network::to_http_response(self).is_sse;

/// Return the SSE channel of a `Response` (empty channel for non-SSE responses).
std::channel<std::network::SseEvent> sse_channel(std::network::Response self) =>
    std::network::to_http_response(self).sse_channel;

/// Report whether `self.status` is a 2xx success code.
bool is_success(std::network::Response self) =>
    status(self) >= 200 && status(self) < 300;

/// Construct a streaming Server-Sent Events (`text/event-stream`) response fed concurrently from `ch`.
std::network::Response std::network::sse(std::channel<std::network::SseEvent> ch) {
    std::string[std::string] hdrs = [:];
    set(&hdrs, "content-type", "text/event-stream; charset=utf-8");
    set(&hdrs, "cache-control", "no-cache");
    set(&hdrs, "connection", "keep-alive");
    set(&hdrs, "x-accel-buffering", "no");
    std::network::HttpResponse r = std::network::HttpResponse{
        status: 200,
        headers: hdrs,
        body_bytes: [],
        body: "",
        is_sse: true,
        sse_channel: ch
    };
    return r;
}

/// Return a copy of `self` with updated HTTP status `code`.
std::network::Response with_status(std::network::Response self, int code) {
    std::network::HttpResponse h = std::network::to_http_response(self);
    h.status = code;
    return h;
}

/// Return a copy of a concrete `HttpResponse` with updated HTTP status `code`.
std::network::Response with_status(std::network::HttpResponse self, int code) {
    self.status = code;
    return self;
}

/// Return a `200 OK` HTML response from a `Widget` with updated HTTP status `code`.
std::network::Response with_status(std::web::Widget self, int code) {
    std::network::Response r = self;
    return with_status(r, code);
}

/// Return a response from any widget variant with updated HTTP status `code`.
std::network::Response with_status<T>(T self, int code) {
    std::web::Widget w = self;
    return with_status(w, code);
}

/// Return a copy of `self` with header `key: value` added/updated.
std::network::Response with_header(std::network::Response self, std::string key, std::string value) {
    std::network::HttpResponse h = std::network::to_http_response(self);
    set(&h.headers, std::string::to_lower(key), value);
    return h;
}

/// Return a copy of a concrete `HttpResponse` with header `key: value` added/updated.
std::network::Response with_header(std::network::HttpResponse self, std::string key, std::string value) {
    set(&self.headers, std::string::to_lower(key), value);
    return self;
}

/// Return a `Widget` response with header `key: value` added/updated.
std::network::Response with_header(std::web::Widget self, std::string key, std::string value) {
    std::network::Response r = self;
    return with_header(r, key, value);
}

/// Return a response from any widget variant with header `key: value` added/updated.
std::network::Response with_header<T>(T self, std::string key, std::string value) {
    std::web::Widget w = self;
    return with_header(w, key, value);
}

/// Return a copy of `self` with `Content-Type` header set to `content_type`.
std::network::Response with_content_type(std::network::Response self, std::string content_type) {
    std::network::HttpResponse h = std::network::to_http_response(self);
    set(&h.headers, "content-type", content_type);
    return h;
}

/// Return a copy of a concrete `HttpResponse` with `Content-Type` header set.
std::network::Response with_content_type(std::network::HttpResponse self, std::string content_type) {
    set(&self.headers, "content-type", content_type);
    return self;
}

/// Return a `Widget` response with `Content-Type` header set to `content_type`.
std::network::Response with_content_type(std::web::Widget self, std::string content_type) {
    std::network::Response r = self;
    return with_content_type(r, content_type);
}

/// Return a response from any widget variant with `Content-Type` header set.
std::network::Response with_content_type<T>(T self, std::string content_type) {
    std::web::Widget w = self;
    return with_content_type(w, content_type);
}

/// Return a copy of `self` carrying raw binary bytes `data`.
std::network::Response with_bytes(std::network::Response self, uchar[] data) {
    std::network::HttpResponse h = std::network::to_http_response(self);
    h.body_bytes = data;
    h.body = std::binary::from_bytes(data);
    return h;
}

/// Return a copy of a concrete `HttpResponse` carrying raw binary bytes `data`.
std::network::Response with_bytes(std::network::HttpResponse self, uchar[] data) {
    self.body_bytes = data;
    self.body = std::binary::from_bytes(data);
    return self;
}

/// Look up a response header case-insensitively.
std::Option<std::string> header(std::network::Response self, std::string key) =>
    get_opt(std::network::to_http_response(self).headers, std::string::to_lower(key));

int http_hex_val(int b) {
    if (b >= 48 && b <= 57) { return b - 48; }
    if (b >= 65 && b <= 70) { return b - 55; }
    if (b >= 97 && b <= 102) { return b - 87; }
    return -1;
}

/// Percent-decode a URL/query component (also converting `+` to space when `plus_as_space` is true).
std::string http_url_decode_impl(std::string s, bool plus_as_space) {
    std::List<uchar> out = std::List<uchar>::new();
    int i = 0;
    while (i < s.length) {
        int b = s[i] as int;
        if (plus_as_space && b == 43) {
            push(&out, 32 as uchar);
            i += 1;
            continue;
        }
        if (b == 37 && i + 2 < s.length) {
            int hi = http_hex_val(s[i + 1] as int);
            int lo = http_hex_val(s[i + 2] as int);
            if (hi >= 0 && lo >= 0) {
                push(&out, (hi * 16 + lo) as uchar);
                i += 3;
                continue;
            }
        }
        push(&out, s[i]);
        i += 1;
    }
    return std::binary::from_bytes(as_slice(&out));
}

/// Percent-decode a URL path or query token.
std::string std::network::url_decode(std::string s) =>
    http_url_decode_impl(s, true);

/// Parse an application/x-www-form-urlencoded or URL query string into a map.
std::string[std::string] std::network::parse_query(std::string qs) {
    std::string[std::string] out = [:];
    if (is_empty(qs)) {
        return out;
    }
    std::string clean = qs;
    if (clean[0] == '?') {
        clean = clean[1..clean.length];
    }
    std::string[] pairs = std::string::split(clean, "&");
    for (int i = 0; i < pairs.length; i += 1) {
        std::string pair = pairs[i];
        if (is_empty(pair)) {
            continue;
        }
        auto kv = std::string::cut(pair, "=");
        if (is_some(kv)) {
            auto (k, v) = unwrap_option(kv);
            set(&out, http_url_decode_impl(k, true), http_url_decode_impl(v, true));
        } else {
            set(&out, http_url_decode_impl(pair, true), "");
        }
    }
    return out;
}

/// Buffered HTTP/1.1 connection state preserving leftover bytes across keep-alive requests.
struct std::network::HttpConnection {
    std::network::TcpStream stream;
    uchar[] unread;
}

/// Wrap an accepted or connected `TcpStream` in a buffered `HttpConnection`.
std::network::HttpConnection std::network::HttpConnection::new(std::network::TcpStream stream) =>
    std::network::HttpConnection{stream: stream, unread: []};

int find_crlfcrlf(uchar[] buf) {
    if (buf.length < 4) {
        return -1;
    }
    int limit = buf.length - 4;
    for (int i = 0; i <= limit; i += 1) {
        if ((buf[i] as int) == 13 &&
            (buf[i + 1] as int) == 10 &&
            (buf[i + 2] as int) == 13 &&
            (buf[i + 3] as int) == 10) {
            return i;
        }
    }
    return -1;
}

int find_crlf(uchar[] buf, int start) {
    if (buf.length < 2) {
        return -1;
    }
    int limit = buf.length - 2;
    for (int i = start; i <= limit; i += 1) {
        if ((buf[i] as int) == 13 && (buf[i + 1] as int) == 10) {
            return i;
        }
    }
    return -1;
}

int parse_hex_int(std::string s) {
    std::string clean = std::string::trim(s);
    auto semi = std::string::cut(clean, ";");
    if (is_some(semi)) {
        clean = std::string::trim(unwrap_option(semi).0);
    }
    std::Result<int> parsed = std::convert::parse_int_base(clean, 16);
    if (is_error(parsed)) {
        return -1;
    }
    return unwrap(parsed);
}

std::Result<(uchar[], uchar[])> read_exact_from_conn(
    std::network::TcpStream* stream,
    uchar[] initial_buf,
    int needed
) {
    std::List<uchar> acc = std::List<uchar>::from_slice(initial_buf);
    while (length(&acc) < needed) {
        std::Result<uchar[]> chunk_res = read_some(stream, 8192);
        if (is_error(chunk_res)) {
            return std::error<(uchar[], uchar[])>(unwrap_error(chunk_res));
        }
        uchar[] chunk = unwrap(chunk_res);
        if (chunk.length == 0) {
            return std::error<(uchar[], uchar[])>("unexpected EOF reading HTTP body");
        }
        extend(&acc, chunk);
    }
    uchar[] all = as_slice(&acc);
    uchar[] body = std::binary::clone(all[0..needed]);
    uchar[] rem = std::binary::clone(all[needed..all.length]);
    return std::ok((body, rem));
}

std::Result<(uchar[], uchar[])> read_chunked_from_conn(
    std::network::TcpStream* stream,
    uchar[] initial_buf
) {
    std::List<uchar> raw = std::List<uchar>::from_slice(initial_buf);
    std::List<uchar> out = std::List<uchar>::new();
    while (true) {
        uchar[] cur = as_slice(&raw);
        int line_end = find_crlf(cur, 0);
        while (line_end < 0) {
            std::Result<uchar[]> chunk_res = read_some(stream, 8192);
            if (is_error(chunk_res)) {
                return std::error<(uchar[], uchar[])>(unwrap_error(chunk_res));
            }
            uchar[] chunk = unwrap(chunk_res);
            if (chunk.length == 0) {
                return std::error<(uchar[], uchar[])>("unexpected EOF in chunked body");
            }
            extend(&raw, chunk);
            cur = as_slice(&raw);
            line_end = find_crlf(cur, 0);
        }
        std::string size_line = std::binary::from_bytes(cur[0..line_end]);
        int chunk_size = parse_hex_int(size_line);
        if (chunk_size < 0) {
            return std::error<(uchar[], uchar[])>("invalid chunk size");
        }
        int after_size = line_end + 2;
        if (chunk_size == 0) {
            int need_end = after_size + 2;
            while (length(&raw) < need_end) {
                std::Result<uchar[]> extra = read_some(stream, 1024);
                if (is_error(extra)) { break; }
                uchar[] ex = unwrap(extra);
                if (ex.length == 0) { break; }
                extend(&raw, ex);
            }
            cur = as_slice(&raw);
            uchar[] rem = [];
            if (cur.length >= need_end) {
                rem = std::binary::clone(cur[need_end..cur.length]);
            }
            return std::ok((as_slice(&out), rem));
        }
        int needed = after_size + chunk_size + 2;
        while (length(&raw) < needed) {
            std::Result<uchar[]> chunk_res = read_some(stream, 8192);
            if (is_error(chunk_res)) {
                return std::error<(uchar[], uchar[])>(unwrap_error(chunk_res));
            }
            uchar[] chunk = unwrap(chunk_res);
            if (chunk.length == 0) {
                return std::error<(uchar[], uchar[])>("unexpected EOF reading chunk payload");
            }
            extend(&raw, chunk);
        }
        cur = as_slice(&raw);
        extend(&out, cur[after_size..after_size + chunk_size]);
        raw = std::List<uchar>::from_slice(cur[needed..cur.length]);
    }
    return std::ok((as_slice(&out), as_slice(&raw)));
}

/// Read and parse a single HTTP/1.1 request from `conn`. Returns `(request, keep_alive)`.
std::Result<(std::network::Request, bool)> std::network::read_http_request(std::network::HttpConnection* conn) {
    std::List<uchar> buf = std::List<uchar>::from_slice(conn.unread);
    int header_end = find_crlfcrlf(as_slice(&buf));
    while (header_end < 0) {
        if (length(&buf) > 1048576) {
            return std::error<(std::network::Request, bool)>("HTTP headers exceed 1MB limit");
        }
        std::Result<uchar[]> chunk_res = read_some(&conn.stream, 8192);
        if (is_error(chunk_res)) {
            return std::error<(std::network::Request, bool)>(unwrap_error(chunk_res));
        }
        uchar[] chunk = unwrap(chunk_res);
        if (chunk.length == 0) {
            if (length(&buf) == 0) {
                return std::error<(std::network::Request, bool)>("EOF");
            }
            return std::error<(std::network::Request, bool)>("unexpected EOF reading HTTP headers");
        }
        extend(&buf, chunk);
        header_end = find_crlfcrlf(as_slice(&buf));
    }

    uchar[] full = as_slice(&buf);
    std::string header_block = std::binary::from_bytes(full[0..header_end]);
    uchar[] rest = full[header_end + 4..full.length];

    std::string[] lines = std::string::split(header_block, "\r\n");
    if (lines.length == 0 || is_empty(lines[0])) {
        return std::error<(std::network::Request, bool)>("empty HTTP request line");
    }

    std::string[] req_parts = std::string::split_n(std::string::trim(lines[0]), " ", 3);
    if (req_parts.length < 2) {
        return std::error<(std::network::Request, bool)>("malformed HTTP request line");
    }
    std::string method_str = std::string::to_upper(req_parts[0]);
    std::string raw_target = req_parts[1];
    std::string version = if (req_parts.length >= 3) { yield req_parts[2]; } else { yield "HTTP/1.1"; };

    std::string[std::string] hdrs = [:];
    for (int i = 1; i < lines.length; i += 1) {
        std::string line = lines[i];
        if (is_empty(line)) {
            continue;
        }
        auto kv = std::string::cut(line, ":");
        if (is_some(kv)) {
            auto (k, v) = unwrap_option(kv);
            set(&hdrs, std::string::to_lower(std::string::trim(k)), std::string::trim(v));
        }
    }

    std::string te = std::string::to_lower(get_or(hdrs, "transfer-encoding", ""));
    uchar[] body_bytes = [];
    if (std::string::contains(te, "chunked")) {
        auto chunk_res = read_chunked_from_conn(&conn.stream, rest);
        if (is_error(chunk_res)) {
            return std::error<(std::network::Request, bool)>(unwrap_error(chunk_res));
        }
        auto (decoded_bytes, rem) = unwrap(chunk_res);
        body_bytes = decoded_bytes;
        conn.unread = rem;
    } else {
        int content_len = 0;
        std::Option<std::string> cl_opt = get_opt(hdrs, "content-length");
        if (is_some(cl_opt)) {
            std::Result<int> parsed_len = std::convert::parse_int(unwrap_option(cl_opt));
            if (is_error(parsed_len) || unwrap(parsed_len) < 0) {
                return std::error<(std::network::Request, bool)>("invalid Content-Length header");
            }
            content_len = unwrap(parsed_len);
        }
        if (content_len > 0) {
            auto body_res = read_exact_from_conn(&conn.stream, rest, content_len);
            if (is_error(body_res)) {
                return std::error<(std::network::Request, bool)>(unwrap_error(body_res));
            }
            auto (b_bytes, rem) = unwrap(body_res);
            body_bytes = b_bytes;
            conn.unread = rem;
        } else {
            conn.unread = std::binary::clone(rest);
        }
    }

    std::string path_part = raw_target;
    std::string qs_part = "";
    auto qsplit = std::string::cut(raw_target, "?");
    if (is_some(qsplit)) {
        auto (p, q) = unwrap_option(qsplit);
        path_part = p;
        qs_part = q;
    }
    path_part = http_url_decode_impl(path_part, false);
    if (is_empty(path_part)) {
        path_part = "/";
    }

    bool keep_alive = version != "HTTP/1.0";
    std::string conn_hdr = std::string::to_lower(get_or(hdrs, "connection", ""));
    if (conn_hdr == "close") {
        keep_alive = false;
    } else if (conn_hdr == "keep-alive") {
        keep_alive = true;
    }

    std::network::Request req = std::network::Request{
        method: std::network::parse_method(method_str),
        method_str: method_str,
        path: path_part,
        raw_target: raw_target,
        query_string: qs_part,
        version: version,
        headers: hdrs,
        params: [:],
        query: std::network::parse_query(qs_part),
        raw_body: body_bytes,
        body: std::binary::from_bytes(body_bytes),
        state: nullptr,
        extensions: [:],
        remote_addr: conn.stream.remote_addr
    };
    return std::ok((req, keep_alive));
}

/// Serialize and write an HTTP/1.1 response (including streaming SSE channels) to `stream`.
std::Result<bool> std::network::write_http_response(
    std::network::TcpStream* stream,
    std::network::Response resp,
    bool close_conn,
    bool head_only
) {
    std::network::HttpResponse http = std::network::to_http_response(resp);
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "HTTP/1.1 ");
    append_int(&sb, http.status);
    append(&sb, " ");
    append(&sb, std::network::status_reason(http.status));
    append(&sb, "\r\n");

    if (http.is_sse) {
        append(&sb, "content-type: text/event-stream; charset=utf-8\r\n");
        append(&sb, "cache-control: no-cache\r\n");
        append(&sb, "connection: close\r\n");
        append(&sb, "x-accel-buffering: no\r\n");
        std::string[] ks = keys(http.headers);
        for (int i = 0; i < ks.length; i += 1) {
            std::string k = std::string::to_lower(ks[i]);
            if (k == "content-type" || k == "cache-control" || k == "connection" || k == "content-length" || k == "x-accel-buffering") {
                continue;
            }
            append(&sb, ks[i]);
            append(&sb, ": ");
            append(&sb, get(http.headers, ks[i]));
            append(&sb, "\r\n");
        }
        append(&sb, "\r\n");
        std::Result<int> wh = write_str(stream, to_string(&sb));
        if (is_error(wh)) {
            return std::error<bool>(unwrap_error(wh));
        }
        while (true) {
            auto (ev, open) = http.sse_channel.fetch_ok();
            if (!open || ev.done) {
                break;
            }
            std::StringBuilder frame = std::StringBuilder::new();
            if (!is_empty(ev.id)) {
                append(&frame, "id: ");
                append(&frame, ev.id);
                append(&frame, "\n");
            }
            if (!is_empty(ev.event)) {
                append(&frame, "event: ");
                append(&frame, ev.event);
                append(&frame, "\n");
            }
            std::string[] data_lines = std::string::split(ev.data, "\n");
            for (int j = 0; j < data_lines.length; j += 1) {
                append(&frame, "data: ");
                append(&frame, data_lines[j]);
                append(&frame, "\n");
            }
            append(&frame, "\n");
            std::Result<int> wf = write_str(stream, to_string(&frame));
            if (is_error(wf)) {
                break;
            }
        }
        return std::ok(true);
    }

    uchar[] payload = http.body_bytes;
    if (payload.length == 0 && !is_empty(http.body)) {
        payload = std::binary::to_bytes(http.body);
    }

    std::string[] ks = keys(http.headers);
    bool has_cl = false;
    bool has_conn = false;
    for (int i = 0; i < ks.length; i += 1) {
        std::string k = std::string::to_lower(ks[i]);
        if (k == "content-length") { has_cl = true; }
        if (k == "connection") { has_conn = true; }
        append(&sb, ks[i]);
        append(&sb, ": ");
        append(&sb, get(http.headers, ks[i]));
        append(&sb, "\r\n");
    }
    if (!has_cl) {
        append(&sb, "content-length: ");
        append_int(&sb, payload.length);
        append(&sb, "\r\n");
    }
    if (!has_conn) {
        append(&sb, if (close_conn) { yield "connection: close\r\n"; } else { yield "connection: keep-alive\r\n"; });
    }
    append(&sb, "\r\n");

    std::Result<int> w_hdr = write_str(stream, to_string(&sb));
    if (is_error(w_hdr)) {
        return std::error<bool>(unwrap_error(w_hdr));
    }
    if (!head_only && payload.length > 0 && http.status != 204 && http.status != 304) {
        std::Result<int> w_body = write_bytes(stream, payload);
        if (is_error(w_body)) {
            return std::error<bool>(unwrap_error(w_body));
        }
    }
    return std::ok(true);
}

/// Parse `"http://host:port/path?query"` (or `"host:port/path"`) into `(host_port, target)`.
std::Result<(std::string, std::string)> std::network::parse_http_url(std::string url) {
    std::string rest = url;
    if (std::string::has_prefix(rest, "http://")) {
        rest = rest[7..rest.length];
    }
    if (is_empty(rest)) {
        return std::error<(std::string, std::string)>("empty HTTP URL");
    }
    std::string authority = rest;
    std::string target = "/";
    auto slash = std::string::cut(rest, "/");
    if (is_some(slash)) {
        auto (auth, tail) = unwrap_option(slash);
        authority = auth;
        target = "/" + tail;
    } else {
        auto qm = std::string::cut(rest, "?");
        if (is_some(qm)) {
            auto (auth, q) = unwrap_option(qm);
            authority = auth;
            target = "/?" + q;
        }
    }
    if (!std::string::contains(authority, ":")) {
        authority = authority + ":80";
    }
    return std::ok((authority, target));
}

/// Read an HTTP/1.1 response from an outbound client connection.
std::Result<std::network::Response> std::network::read_http_response(std::network::HttpConnection* conn) {
    std::List<uchar> buf = std::List<uchar>::from_slice(conn.unread);
    int header_end = find_crlfcrlf(as_slice(&buf));
    while (header_end < 0) {
        std::Result<uchar[]> chunk_res = read_some(&conn.stream, 8192);
        if (is_error(chunk_res)) {
            return std::error<std::network::Response>(unwrap_error(chunk_res));
        }
        uchar[] chunk = unwrap(chunk_res);
        if (chunk.length == 0) {
            return std::error<std::network::Response>("unexpected EOF reading HTTP response headers");
        }
        extend(&buf, chunk);
        header_end = find_crlfcrlf(as_slice(&buf));
    }

    uchar[] full = as_slice(&buf);
    std::string header_block = std::binary::from_bytes(full[0..header_end]);
    uchar[] rest = full[header_end + 4..full.length];

    std::string[] lines = std::string::split(header_block, "\r\n");
    if (lines.length == 0 || is_empty(lines[0])) {
        return std::error<std::network::Response>("empty HTTP status line");
    }
    std::string[] status_parts = std::string::split_n(std::string::trim(lines[0]), " ", 3);
    if (status_parts.length < 2) {
        return std::error<std::network::Response>("malformed HTTP status line");
    }
    std::Result<int> code_res = std::convert::parse_int(status_parts[1]);
    if (is_error(code_res)) {
        return std::error<std::network::Response>("invalid HTTP status code");
    }
    int code = unwrap(code_res);

    std::string[std::string] hdrs = [:];
    for (int i = 1; i < lines.length; i += 1) {
        auto kv = std::string::cut(lines[i], ":");
        if (is_some(kv)) {
            auto (k, v) = unwrap_option(kv);
            set(&hdrs, std::string::to_lower(std::string::trim(k)), std::string::trim(v));
        }
    }

    std::string te = std::string::to_lower(get_or(hdrs, "transfer-encoding", ""));
    uchar[] body_bytes = [];
    if (std::string::contains(te, "chunked")) {
        auto chunk_res = read_chunked_from_conn(&conn.stream, rest);
        if (is_error(chunk_res)) {
            return std::error<std::network::Response>(unwrap_error(chunk_res));
        }
        auto (b, rem) = unwrap(chunk_res);
        body_bytes = b;
        conn.unread = rem;
    } else if (contains(hdrs, "content-length")) {
        std::Result<int> cl_res = std::convert::parse_int(get(hdrs, "content-length"));
        if (is_error(cl_res) || unwrap(cl_res) < 0) {
            return std::error<std::network::Response>("invalid response Content-Length");
        }
        int cl = unwrap(cl_res);
        if (cl > 0) {
            auto body_res = read_exact_from_conn(&conn.stream, rest, cl);
            if (is_error(body_res)) {
                return std::error<std::network::Response>(unwrap_error(body_res));
            }
            auto (b, rem) = unwrap(body_res);
            body_bytes = b;
            conn.unread = rem;
        }
    } else if (code != 204 && code != 304) {
        std::List<uchar> rem_acc = std::List<uchar>::from_slice(rest);
        while (true) {
            std::Result<uchar[]> chunk_res = read_some(&conn.stream, 8192);
            if (is_error(chunk_res)) {
                break;
            }
            uchar[] chunk = unwrap(chunk_res);
            if (chunk.length == 0) {
                break;
            }
            extend(&rem_acc, chunk);
        }
        body_bytes = as_slice(&rem_acc);
    }

    std::network::HttpResponse http = std::network::HttpResponse{
        status: code,
        headers: hdrs,
        body_bytes: body_bytes,
        body: std::binary::from_bytes(body_bytes),
        is_sse: false,
        sse_channel: std::channel<std::network::SseEvent>::buffered(1)
    };
    std::network::Response resp = http;
    return std::ok(resp);
}

/// Send an HTTP/1.1 request to `url` with explicit method, headers, and body.
std::Result<std::network::Response> std::network::client_request(
    std::network::Method method,
    std::string url,
    std::string[std::string] headers,
    std::string body
) {
    auto parsed_url = std::network::parse_http_url(url);
    if (is_error(parsed_url)) {
        return std::error<std::network::Response>(unwrap_error(parsed_url));
    }
    auto (addr, target) = unwrap(parsed_url);
    std::Result<std::network::TcpStream> conn_res = std::network::TcpStream::connect(addr);
    if (is_error(conn_res)) {
        return std::error<std::network::Response>(unwrap_error(conn_res));
    }
    std::network::TcpStream stream = unwrap(conn_res);
    defer close(&stream);

    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, std::network::method_name(method));
    append(&sb, " ");
    append(&sb, target);
    append(&sb, " HTTP/1.1\r\n");

    bool has_host = false;
    bool has_cl = false;
    bool has_conn = false;
    std::string[] ks = keys(headers);
    for (int i = 0; i < ks.length; i += 1) {
        std::string lk = std::string::to_lower(ks[i]);
        if (lk == "host") { has_host = true; }
        if (lk == "content-length") { has_cl = true; }
        if (lk == "connection") { has_conn = true; }
        append(&sb, ks[i]);
        append(&sb, ": ");
        append(&sb, get(headers, ks[i]));
        append(&sb, "\r\n");
    }
    if (!has_host) {
        append(&sb, "host: ");
        append(&sb, addr);
        append(&sb, "\r\n");
    }
    if (!has_cl && !is_empty(body)) {
        append(&sb, "content-length: ");
        append_int(&sb, body.length);
        append(&sb, "\r\n");
    }
    if (!has_conn) {
        append(&sb, "connection: close\r\n");
    }
    append(&sb, "\r\n");
    if (!is_empty(body)) {
        append(&sb, body);
    }

    std::Result<int> wr = write_str(&stream, to_string(&sb));
    if (is_error(wr)) {
        return std::error<std::network::Response>(unwrap_error(wr));
    }
    std::network::HttpConnection hc = std::network::HttpConnection::new(stream);
    return std::network::read_http_response(&hc);
}

/// Perform an HTTP `GET` request to `url`.
std::Result<std::network::Response> std::network::get_url(std::string url) =>
    std::network::client_request(std::network::Method::Get, url, [:], "");

/// Perform an HTTP `POST` request to `url` with `content_type` and `body`.
std::Result<std::network::Response> std::network::post_url(
    std::string url,
    std::string content_type,
    std::string body
) {
    std::string[std::string] hdrs = [:];
    set(&hdrs, "content-type", content_type);
    return std::network::client_request(std::network::Method::Post, url, hdrs, body);
}

/// Serialize `payload` to JSON and `POST` it to `url`.
std::Result<std::network::Response> std::network::post_json<T>(std::string url, T payload) {
    std::Result<std::string> enc = std::codec::json::encode<T>(payload);
    if (is_error(enc)) {
        return std::error<std::network::Response>(unwrap_error(enc));
    }
    return std::network::post_url(url, "application/json", unwrap(enc));
}

/// Decode a JSON response body into type `T`.
std::Result<T> decode_json<T>(std::network::Response self) =>
    std::codec::json::decode<T>(std::network::to_http_response(self).body);

/// Concise alias for `get_url(url)`.
std::Result<std::network::Response> fetch(std::string url) =>
    std::network::get_url(url);

/// Send an HTTP request with explicit `method`, `url`, and optional headers/body.
std::Result<std::network::Response> request(
    std::network::Method method,
    std::string url
) => std::network::client_request(method, url, [:], "");

std::Result<std::network::Response> request(
    std::network::Method method,
    std::string url,
    std::string body
) => std::network::client_request(method, url, [:], body);

std::Result<std::network::Response> request(
    std::network::Method method,
    std::string url,
    std::string[std::string] headers,
    std::string body
) => std::network::client_request(method, url, headers, body);

/// Perform an HTTP `POST` with a plain text body.
std::Result<std::network::Response> post_text(std::string url, std::string body) =>
    std::network::post_url(url, "text/plain; charset=utf-8", body);

/// Serialize `payload` as JSON and send an HTTP `PUT` request.
std::Result<std::network::Response> put_json<T>(std::string url, T payload) {
    std::Result<std::string> enc = std::codec::json::encode<T>(payload);
    if (is_error(enc)) {
        return std::error<std::network::Response>(unwrap_error(enc));
    }
    std::string[std::string] hdrs = [:];
    set(&hdrs, "content-type", "application/json");
    return std::network::client_request(std::network::Method::Put, url, hdrs, unwrap(enc));
}

/// Serialize `payload` as JSON and send an HTTP `PATCH` request.
std::Result<std::network::Response> patch_json<T>(std::string url, T payload) {
    std::Result<std::string> enc = std::codec::json::encode<T>(payload);
    if (is_error(enc)) {
        return std::error<std::network::Response>(unwrap_error(enc));
    }
    std::string[std::string] hdrs = [:];
    set(&hdrs, "content-type", "application/json");
    return std::network::client_request(std::network::Method::Patch, url, hdrs, unwrap(enc));
}

/// Perform an HTTP `DELETE` request to `url`.
std::Result<std::network::Response> del_url(std::string url) =>
    std::network::client_request(std::network::Method::Delete, url, [:], "");
