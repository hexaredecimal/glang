import std.prelude;
import std.option;
import std.result;
import std.convert;
import std.concurrency;
import std.concurrency.channel;
import std.network;
import std.network.http;
import std.network.router;
import std.network.server;
import std.web.widget;
import std.web.runtime;

/// JSON payload sent by browser or test clients for click actions.
struct std::web::WebClickPayload {
    std::string id;
}

/// JSON payload sent for controlled `TextField` updates.
struct std::web::WebInputPayload {
    std::string id;
    std::string value;
}

/// JSON payload sent for controlled `Checkbox` toggles.
struct std::web::WebTogglePayload {
    std::string id;
    bool checked;
}

std::network::Response handle_web_index(std::network::Request req) {
    std::Result<std::web::WebApp> app_res = state_as<std::web::WebApp>(req);
    if (is_error(app_res)) {
        return std::network::internal_error(unwrap_error(app_res));
    }
    return std::network::html(html(unwrap(app_res)));
}

std::network::Response handle_web_fragment(std::network::Request req) {
    std::Result<std::web::WebApp> app_res = state_as<std::web::WebApp>(req);
    if (is_error(app_res)) {
        return std::network::internal_error(unwrap_error(app_res));
    }
    return std::network::html(fragment(unwrap(app_res)));
}

std::network::Response handle_web_click(std::network::Request req) {
    std::Result<std::web::WebApp> app_res = state_as<std::web::WebApp>(req);
    if (is_error(app_res)) {
        return std::network::internal_error(unwrap_error(app_res));
    }
    std::web::WebApp app = unwrap(app_res);
    std::string action_id = req.query_or("id", "");
    if (is_empty(action_id)) {
        std::Result<std::web::WebClickPayload> body_res = json<std::web::WebClickPayload>(req);
        if (is_error(body_res)) {
            return std::network::bad_request("invalid click payload: " + unwrap_error(body_res));
        }
        action_id = unwrap(body_res).id;
    }
    bool ok_hit = dispatch_click(app, action_id);
    if (!ok_hit) {
        return std::network::not_found("unknown click target: " + action_id);
    }
    return std::network::html(fragment(app));
}

std::network::Response handle_web_input(std::network::Request req) {
    std::Result<std::web::WebApp> app_res = state_as<std::web::WebApp>(req);
    if (is_error(app_res)) {
        return std::network::internal_error(unwrap_error(app_res));
    }
    std::web::WebApp app = unwrap(app_res);
    std::Result<std::web::WebInputPayload> body_res = json<std::web::WebInputPayload>(req);
    if (is_error(body_res)) {
        return std::network::bad_request("invalid input payload: " + unwrap_error(body_res));
    }
    std::web::WebInputPayload p = unwrap(body_res);
    bool ok_hit = dispatch_input(app, p.id, p.value);
    if (!ok_hit) {
        return std::network::not_found("unknown input target: " + p.id);
    }
    return std::network::html(fragment(app));
}

std::network::Response handle_web_toggle(std::network::Request req) {
    std::Result<std::web::WebApp> app_res = state_as<std::web::WebApp>(req);
    if (is_error(app_res)) {
        return std::network::internal_error(unwrap_error(app_res));
    }
    std::web::WebApp app = unwrap(app_res);
    std::Result<std::web::WebTogglePayload> body_res = json<std::web::WebTogglePayload>(req);
    if (is_error(body_res)) {
        return std::network::bad_request("invalid toggle payload: " + unwrap_error(body_res));
    }
    std::web::WebTogglePayload p = unwrap(body_res);
    bool ok_hit = dispatch_toggle(app, p.id, p.checked);
    if (!ok_hit) {
        return std::network::not_found("unknown toggle target: " + p.id);
    }
    return std::network::html(fragment(app));
}

std::network::Response handle_web_events(std::network::Request req) {
    std::Result<std::web::WebApp> app_res = state_as<std::web::WebApp>(req);
    if (app_res.is_error()) {
        return std::network::internal_error(unwrap_error(app_res));
    }
    std::web::WebApp app = app_res.unwrap();
    std::channel<bool> updates = app.subscribe_updates();
    std::channel<std::network::SseEvent> sse_ch = std::channel<std::network::SseEvent>::buffered(16);

    sse_ch.try_push(std::network::SseEvent::named("ready", "connected"));

    std::spawn(() -> {
        while (true) {
            auto (_sig, open) = updates.fetch_ok();
            if (!open) {
                break;
            }
            std::string rc = std::convert::format_int(render_count(app));
            if (!sse_ch.try_push(std::network::SseEvent::named("render", rc))) {
                break;
            }
        }
        sse_ch.close();
    });

    return std::network::sse(sse_ch);
}

/// Build a `std::network::Router` serving the mounted `WebApp` (full HTML, live fragment,
/// click/input/toggle dispatch endpoints, and concurrent SSE push events).
std::network::Router std::web::router(std::web::WebApp app) =>
    std::network::Router::new()
        .get("/", handle_web_index)
        .get("/__web/fragment", handle_web_fragment)
        .post("/__web/click", handle_web_click)
        .post("/__web/input", handle_web_input)
        .post("/__web/toggle", handle_web_toggle)
        .get("/__web/events", handle_web_events)
        .with_state(app);

/// Build a combined `std::network::Router` serving both `app` and custom `extra` routes.
std::network::Router std::web::router_with(
    std::web::WebApp app,
    std::network::Router extra
) => std::web::router(app).merge(extra);

/// Serve a mounted `WebApp` concurrently in the background on `addr`.
std::Result<std::network::ServerHandle> std::web::serve_background(
    std::string addr,
    std::web::WebApp app
) => std::network::serve_background(addr, std::web::router(app));

/// Serve a mounted `WebApp` concurrently in the background on integer `port` (e.g. `8080`).
std::Result<std::network::ServerHandle> std::web::serve_background(
    int port,
    std::web::WebApp app
) => std::network::serve_background(port, std::web::router(app));

/// Serve a mounted `WebApp` concurrently on `addr` until shutdown.
std::Result<bool> std::web::serve(
    std::string addr,
    std::web::WebApp app
) => std::network::serve(addr, std::web::router(app));

/// Serve a mounted `WebApp` concurrently on integer `port` until shutdown.
std::Result<bool> std::web::serve(
    int port,
    std::web::WebApp app
) => std::network::serve(port, std::web::router(app));

/// Concise self-first overload for `serve(port, app)`.
std::Result<bool> std::web::serve(std::web::WebApp self, int port) =>
    std::web::serve(port, self);

/// Concise self-first overload for `serve(addr, app)`.
std::Result<bool> std::web::serve(std::web::WebApp self, std::string addr) =>
    std::web::serve(addr, self);

/// Concise self-first overload for `serve_background(port, app)`.
std::Result<std::network::ServerHandle> std::web::serve_background(std::web::WebApp self, int port) =>
    std::web::serve_background(port, self);

/// Concise self-first overload for `serve_background(addr, app)`.
std::Result<std::network::ServerHandle> std::web::serve_background(std::web::WebApp self, std::string addr) =>
    std::web::serve_background(addr, self);

/// Mount `root_view` and serve it concurrently on `addr` until shutdown.
std::Result<bool> std::web::serve(
    std::string addr,
    std::string title,
    std::web::Widget (*root_view)()
) {
    std::web::WebApp app = std::web::WebApp::mount(title, root_view);
    defer stop(app);
    return std::network::serve(addr, std::web::router(app));
}

/// Mount `root_view` and serve it concurrently on integer `port` until shutdown.
std::Result<bool> std::web::serve(
    int port,
    std::string title,
    std::web::Widget (*root_view)()
) {
    std::web::WebApp app = std::web::WebApp::mount(title, root_view);
    defer stop(app);
    return std::network::serve(port, std::web::router(app));
}

/// Mount `root_view` and serve it concurrently on CLI/env port (default `"127.0.0.1:8080"`) until shutdown.
std::Result<bool> std::web::serve(
    std::string title,
    std::web::Widget (*root_view)()
) => std::web::serve(
    std::network::resolve_listen_addr("127.0.0.1:8080"),
    title,
    root_view
);
