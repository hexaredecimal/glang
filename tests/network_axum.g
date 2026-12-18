import std.assert;
import std.option;
import std.result;
import std.fmt;
import std.print;
import std.container.list;
import std.container.map;
import std.concurrency;
import std.concurrency.channel;
import std.network;
import std.network.http;
import std.network.router;
import std.network.server;

struct ServiceState {
    std::string prefix;
    std::concurrency::Mutex mu;
    std::List<int> hit_counts;
}

struct MathReq {
    int a;
    int b;
}

struct MathResp {
    std::string service;
    int sum;
    int hits;
}

std::network::Response trace_outer_mw(std::network::Request req, std::network::Next next) {
    std::string prev = unwrap_or(extension<std::string>(req, "trace"), "");
    req = req.with_extension("trace", prev + "outer>");
    std::network::Response resp = next.run(req);
    return resp.with_header("x-outer", "yes");
}

std::network::Response trace_inner_mw(std::network::Request req, std::network::Next next) {
    std::string prev = unwrap_or(extension<std::string>(req, "trace"), "");
    req = req.with_extension("trace", prev + "inner");
    std::network::Response resp = next.run(req);
    return resp.with_header("x-inner", "yes");
}

std::network::Response h_hello(std::network::Request req) {
    std::string tr = unwrap_or(extension<std::string>(req, "trace"), "");
    std::string hdr = unwrap_or(req.header("X-Custom-Hdr"), "missing");
    return std::network::text("hello|" + tr + "|" + hdr);
}

std::network::Response h_user_brace(std::network::Request req) {
    auto id_res = req.param_int("id");
    assert(is_ok(id_res), "param_int should parse numeric id");
    int id = unwrap(id_res);
    std::string tab = req.query_or("tab", "overview");
    return std::network::text(std::format("uid={};tab={}", id, tab));
}

std::network::Response h_wildcard(std::network::Request req) =>
    std::network::text("path=" + req.param_or("rest", ""));

std::network::Response h_post_math(std::network::Request req) {
    auto st_res = state_as<ServiceState>(req);
    assert(is_ok(st_res), "state_as<ServiceState> succeeds");
    ServiceState st = unwrap(st_res);

    auto body_res = json<MathReq>(req);
    if (is_error(body_res)) {
        return std::network::bad_request(unwrap_error(body_res));
    }
    MathReq m = unwrap(body_res);

    st.mu.lock();
    int cur = st.hit_counts.items[0] + 1;
    st.hit_counts.items[0] = cur;
    st.mu.unlock();

    return std::network::status_json(201, MathResp{
        service: st.prefix,
        sum: m.a + m.b,
        hits: cur
    });
}

std::network::Response h_fallback(std::network::Request req) =>
    with_status(std::network::text("custom-404:" + req.path), 404);

std::network::Response h_sse(std::network::Request _req) {
    auto ch = std::channel<std::network::SseEvent>::buffered(4);
    std::spawn(() -> {
        ch.push(std::network::SseEvent::with_id("1", "msg", "alpha"));
        ch.push(std::network::SseEvent::named("msg", "beta"));
        ch.push(std::network::SseEvent::finish());
    });
    return std::network::sse(ch);
}

int main() {
    // 1. State + Nested Routers + Axum Middleware Ordering + Extractors (sync router dispatch)
    std::List<int> counts = std::List<int>::new();
    push(&counts, 0);
    ServiceState st = ServiceState{
        prefix: "calc-v1",
        mu: std::concurrency::Mutex::new(),
        hit_counts: counts
    };

    auto sub = std::network::Router::new()
        .get("/users/{id}", h_user_brace)
        .get("/assets/{*rest}", h_wildcard)
        .post("/math", h_post_math)
        .get("/events", h_sse)
        .with_state(st);

    auto router = std::network::Router::new()
        .get("/hello", h_hello)
        .nest("/v1", sub)
        .fallback(h_fallback)
        .layer(trace_inner_mw)
        .layer(trace_outer_mw);

    // Direct router handle test
    auto req_hello = std::network::Request::new(std::network::Method::Get, "/hello")
        .with_header("x-custom-hdr", "ok");
    auto res_hello = router.handle(req_hello);
    assert(res_hello.status == 200, "hello status 200");
    assert(res_hello.body == "hello|outer>inner|ok", "middleware ordering outer->inner + extension + header");
    assert(unwrap_or(res_hello.header("x-outer"), "") == "yes", "outer response header");
    assert(unwrap_or(res_hello.header("x-inner"), "") == "yes", "inner response header");

    // 405 Method Not Allowed when path matches wrong method
    auto req_405 = std::network::Request::new(std::network::Method::Get, "/v1/math");
    auto res_405 = router.handle(req_405);
    assert(res_405.status == 405, "GET on POST-only route returns 405");
    assert(unwrap_or(res_405.header("allow"), "") == "POST", "405 includes Allow header");

    // Custom fallback 404 still wrapped by outer middleware layers
    auto req_404 = std::network::Request::new(std::network::Method::Get, "/nope");
    auto res_404 = router.handle(req_404);
    assert(res_404.status == 404 && res_404.body == "custom-404:/nope", "custom 404 fallback");

    // 2. Live concurrent TCP/HTTP server on ephemeral port :0
    auto srv_res = router.serve_background("127.0.0.1:0");
    assert(is_ok(srv_res), "server bound ephemeral port");
    auto server = unwrap(srv_res);
    defer server.shutdown();

    std::string base = "http://" + server.addr();

    // GET with {id} param + decoded query param
    auto r_user = unwrap(std::network::get_url(base + "/v1/users/99?tab=billing%20info"));
    assert(r_user.status == 200 && r_user.body == "uid=99;tab=billing info", "live GET path param + url-decoded query");

    // Wildcard {*rest}
    auto r_wild = unwrap(std::network::get_url(base + "/v1/assets/css/app/main.css"));
    assert(r_wild.status == 200 && r_wild.body == "path=css/app/main.css", "live GET wildcard capture");

    // POST JSON + state extraction + JSON response decode
    auto r_math = unwrap(std::network::post_json(base + "/v1/math", MathReq{a: 15, b: 27}));
    assert(r_math.status == 201, "live POST JSON status 201");
    auto decoded_math = unwrap(decode_json<MathResp>(r_math));
    assert(decoded_math.service == "calc-v1" && decoded_math.sum == 42 && decoded_math.hits == 1, "live POST JSON decoded");

    // Concurrent client storm: 10 spawned coroutines firing parallel HTTP requests
    auto wg = std::concurrency::WaitGroup::new();
    auto err_ch = std::channel<std::string>::buffered(16);
    for (int i = 0; i < 10; i += 1) {
        wg.add(1);
        int idx = i;
        std::spawn(() -> {
            defer wg.done();
            auto res = std::network::post_json(base + "/v1/math", MathReq{a: idx, b: 10});
            if (is_error(res)) {
                err_ch.push(unwrap_error(res));
                return;
            }
            auto resp = unwrap(res);
            if (resp.status != 201) {
                err_ch.push("unexpected status");
                return;
            }
            auto m = decode_json<MathResp>(resp);
            if (is_error(m) || unwrap(m).sum != idx + 10) {
                err_ch.push("sum mismatch");
            }
        });
    }
    wg.wait();
    err_ch.close();
    assert(err_ch.is_empty(), "all 10 concurrent HTTP POST requests succeeded");
    assert(st.hit_counts.items[0] == 11, "all 11 stateful POST mutations applied safely under Mutex");

    // Live SSE streaming response
    auto r_sse = unwrap(std::network::get_url(base + "/v1/events"));
    assert(r_sse.status == 200, "SSE status 200");
    assert(std::string::contains(r_sse.body, "id: 1\nevent: msg\ndata: alpha\n\n"), "SSE frame 1");
    assert(std::string::contains(r_sse.body, "event: msg\ndata: beta\n\n"), "SSE frame 2");

    assert(server.total_requests() >= 14, "server tracked total requests");

    // 3. Port formatting helpers and int-port serve_background overload
    assert(std::network::normalize_listen_addr("8080") == "127.0.0.1:8080", "bare numeric port normalizes to 127.0.0.1:8080");
    assert(std::network::normalize_listen_addr("localhost:9000") == "127.0.0.1:9000", "localhost port normalizes cleanly");
    assert(std::network::addr_from_port(8080) == "127.0.0.1:8080", "addr_from_port formats integer port");

    auto srv_int_res = router.serve_background(0);
    assert(is_ok(srv_int_res), "int-port serve_background(0) succeeds");
    auto srv_int = unwrap(srv_int_res);
    defer srv_int.shutdown();
    auto r_int = unwrap(std::network::get_url("http://" + srv_int.addr() + "/hello"));
    assert(r_int.status == 200, "int-port server responds to HTTP GET");

    std::println("All std.network Axum server & concurrent HTTP tests passed!");
    return 0;
}
