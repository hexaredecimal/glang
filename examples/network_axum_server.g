import std.option;
import std.result;
import std.env;
import std.fmt;
import std.print;
import std.container.list;
import std.concurrency;
import std.concurrency.channel;
import std.network;
import std.network.http;
import std.network.router;
import std.network.server;

struct AppState {
    std::string app_name;
    std::concurrency::Mutex mu;
    std::List<std::string> items;
}

struct CreateItemReq {
    std::string name;
}

struct ItemCreatedResp {
    std::string app;
    int total;
    std::string added;
}

bool has_smoke_flag() {
    std::string[] argv = std::env::args();
    for (int i = 1; i < argv.length; i += 1) {
        if (argv[i] == "--smoke") {
            return true;
        }
    }
    return false;
}

std::network::Response request_logger_mw(std::network::Request req, std::network::Next next) {
    req = req.with_extension("req_tag", "logged-by-layer");
    std::network::Response resp = next.run(req);
    return resp.with_header("x-powered-by", "glang-axum");
}

std::network::Response handle_root(std::network::Request req) {
    std::string tag = unwrap_or(extension<std::string>(req, "req_tag"), "none");
    return std::network::text("Welcome to std::network (tag=" + tag + ")");
}

std::network::Response handle_user(std::network::Request req) {
    std::string id = req.param_or("id", "unknown");
    std::string role = req.query_or("role", "member");
    return std::network::text("user=" + id + ",role=" + role);
}

std::network::Response handle_files(std::network::Request req) {
    return std::network::text("asset=" + req.param_or("rest", ""));
}

std::network::Response handle_add_item(std::network::Request req) {
    auto state_res = state_as<AppState>(req);
    if (is_error(state_res)) {
        return std::network::internal_error(unwrap_error(state_res));
    }
    auto body_res = json<CreateItemReq>(req);
    if (is_error(body_res)) {
        return std::network::bad_request(unwrap_error(body_res));
    }
    AppState st = unwrap(state_res);
    CreateItemReq payload = unwrap(body_res);

    st.mu.lock();
    push(&st.items, payload.name);
    int count = length(&st.items);
    st.mu.unlock();

    return std::network::status_json(201, ItemCreatedResp{
        app: st.app_name,
        total: count,
        added: payload.name
    });
}

std::network::Response handle_events(std::network::Request _req) {
    auto stream = std::channel<std::network::SseEvent>::buffered(4);
    std::spawn(() -> {
        stream.push(std::network::SseEvent::named("tick", "1"));
        stream.push(std::network::SseEvent::named("tick", "2"));
        stream.close();
    });
    return std::network::sse(stream);
}

int main() {
    AppState state = AppState{
        app_name: "AxumDemo",
        mu: std::concurrency::Mutex::new(),
        items: std::List<std::string>::new()
    };

    auto api = std::network::Router::new()
        .get("/users/:id", handle_user)
        .post("/items", handle_add_item)
        .get("/files/*rest", handle_files)
        .get("/events", handle_events)
        .with_state(state);

    auto app = std::network::Router::new()
        .get("/", handle_root)
        .nest("/api", api)
        .layer(request_logger_mw);

    std::string listen_addr = std::network::resolve_listen_addr("127.0.0.1:8080");
    auto srv_res = app.serve_background(listen_addr);
    if (is_error(srv_res)) {
        std::println("Failed to start server on {}: {}", listen_addr, unwrap_error(srv_res));
        return 1;
    }
    auto server = unwrap(srv_res);
    defer server.shutdown();

    std::string base = "http://" + server.addr();
    std::println("Serving Axum-style concurrent router on {}", base);

    auto r1 = unwrap(std::network::get_url(base + "/"));
    std::println("GET / -> {} {}", r1.status, r1.body);

    auto r2 = unwrap(std::network::get_url(base + "/api/users/42?role=admin"));
    std::println("GET /api/users/42 -> {} {}", r2.status, r2.body);

    auto r3 = unwrap(std::network::post_json(base + "/api/items", CreateItemReq{name: "alpha"}));
    std::println("POST /api/items -> {} {}", r3.status, r3.body);

    auto r4 = unwrap(std::network::get_url(base + "/api/events"));
    std::println("GET /api/events SSE:\n{}", r4.body);

    if (has_smoke_flag()) {
        return 0;
    }

    std::println("Server is live on {}. Pass --port <port> or set GLANG_PORT to change port.", base);
    server.wait();
    return 0;
}
