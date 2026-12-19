import std.prelude;
import std.option;
import std.result;
import std.convert;
import std.container.list;
import std.concurrency;
import std.concurrency.channel;
import std.network.tcp;
import std.network.http;
import std.network.router;

/// Mutable runtime metrics cell shared safely across coroutines for `ServerHandle`.
struct std::network::ServerMetrics {
    std::concurrency::Mutex mu;
    std::List<int> counters;
}

/// Handle to a running concurrent HTTP server returned by `serve_background`.
struct std::network::ServerHandle {
    std::string addr;
    std::network::TcpListener listener;
    std::channel<bool> stop_ch;
    std::channel<bool> stopped_ch;
    std::network::ServerMetrics metrics;
}

std::network::ServerMetrics new_server_metrics() {
    std::List<int> c = std::List<int>::new();
    push(&c, 0); // [0] = active_connections
    push(&c, 0); // [1] = total_requests
    return std::network::ServerMetrics{
        mu: std::concurrency::Mutex::new(),
        counters: c
    };
}

void metrics_conn_delta(std::network::ServerMetrics m, int delta) {
    m.mu.lock();
    int cur = get(&m.counters, 0);
    set(&m.counters, 0, cur + delta);
    m.mu.unlock();
}

void metrics_inc_requests(std::network::ServerMetrics m) {
    m.mu.lock();
    int cur = get(&m.counters, 1);
    set(&m.counters, 1, cur + 1);
    m.mu.unlock();
}

/// Return the bound listening address of the server (e.g. `"127.0.0.1:45123"`).
std::string addr(std::network::ServerHandle self) => self.addr;

/// Return the base HTTP URL of the running server (e.g. `"http://127.0.0.1:45123"`).
std::string url(std::network::ServerHandle self) => "http://" + self.addr;

/// Return the number of currently active concurrent TCP connections.
int active_connections(std::network::ServerHandle self) {
    self.metrics.mu.lock();
    int v = get(&self.metrics.counters, 0);
    self.metrics.mu.unlock();
    return v;
}

/// Return the total number of HTTP requests dispatched by this server.
int total_requests(std::network::ServerHandle self) {
    self.metrics.mu.lock();
    int v = get(&self.metrics.counters, 1);
    self.metrics.mu.unlock();
    return v;
}

/// Trigger graceful shutdown of the HTTP server (closes listener and stops accept loop).
void shutdown(std::network::ServerHandle self) {
    self.stop_ch.try_push(true);
    std::network::TcpListener ln = self.listener;
    close(&ln);
}

/// Concise alias for `shutdown(self)`.
void stop(std::network::ServerHandle self) => shutdown(self);

/// Block until the server accept loop and spawned handlers exit.
void wait(std::network::ServerHandle self) {
    self.stopped_ch.fetch_or(false);
}

void serve_http_connection(
    std::network::TcpStream stream,
    std::network::Router router,
    std::network::ServerMetrics metrics
) {
    metrics_conn_delta(metrics, 1);
    std::network::HttpConnection conn = std::network::HttpConnection::new(stream);
    defer close(&conn.stream);
    defer metrics_conn_delta(metrics, -1);

    while (true) {
        std::Result<(std::network::Request, bool)> req_res = std::network::read_http_request(&conn);
        if (is_error(req_res)) {
            break;
        }
        auto (req, keep_alive) = unwrap(req_res);
        metrics_inc_requests(metrics);

        std::network::Response resp = router.handle(req);
        bool should_close = (!keep_alive) || is_sse(resp);
        bool head_only = (req.method == std::network::Method::Head);
        std::Result<bool> wr = std::network::write_http_response(&conn.stream, resp, should_close, head_only);
        if (is_error(wr) || should_close) {
            break;
        }
    }
}

/// Bind `addr` and run the Axum-style `router` in a background concurrent accept loop.
/// Every incoming connection and request is dispatched concurrently via `std::spawn`.
std::Result<std::network::ServerHandle> std::network::serve_background(
    std::string addr,
    std::network::Router router
) {
    std::Result<std::network::TcpListener> ln_res = std::network::TcpListener::bind(addr);
    if (is_error(ln_res)) {
        return std::error<std::network::ServerHandle>(unwrap_error(ln_res));
    }
    std::network::TcpListener listener = unwrap(ln_res);
    std::string bound_addr = addr_str(&listener);
    std::channel<bool> stop_ch = std::channel<bool>::buffered(1);
    std::channel<bool> stopped_ch = std::channel<bool>::buffered(1);
    std::network::ServerMetrics metrics = new_server_metrics();

    std::network::ServerHandle handle = std::network::ServerHandle{
        addr: bound_addr,
        listener: listener,
        stop_ch: stop_ch,
        stopped_ch: stopped_ch,
        metrics: metrics
    };

    std::spawn(() -> {
        std::network::TcpListener ln = listener;
        std::concurrency::WaitGroup conn_wg = std::concurrency::WaitGroup::new();
        while (true) {
            if (is_some(stop_ch.try_fetch())) {
                break;
            }
            std::Result<std::network::TcpStream> acc = accept(&ln);
            if (is_error(acc)) {
                break;
            }
            std::network::TcpStream conn_stream = unwrap(acc);
            conn_wg.add(1);
            std::spawn(() -> {
                defer conn_wg.done();
                serve_http_connection(conn_stream, router, metrics);
            });
        }
        close(&ln);
        conn_wg.wait();
        stopped_ch.try_push(true);
    });

    return std::ok(handle);
}

/// Bind `port` (e.g. `8080`) and run `router` concurrently in the background.
std::Result<std::network::ServerHandle> std::network::serve_background(
    int port,
    std::network::Router router
) {
    if (port < 0 || port > 65535) {
        return std::error<std::network::ServerHandle>("network::server: invalid port " + std::convert::format_int(port));
    }
    return std::network::serve_background(std::network::addr_from_port(port), router);
}

/// Bind `addr` and serve `router` concurrently, blocking until shutdown.
std::Result<bool> std::network::serve(std::string addr, std::network::Router router) {
    std::Result<std::network::ServerHandle> h_res = std::network::serve_background(addr, router);
    if (is_error(h_res)) {
        return std::error<bool>(unwrap_error(h_res));
    }
    std::network::ServerHandle h = unwrap(h_res);
    wait(h);
    return std::ok(true);
}

/// Bind `port` (e.g. `8080`) and serve `router` concurrently, blocking until shutdown.
std::Result<bool> std::network::serve(int port, std::network::Router router) {
    if (port < 0 || port > 65535) {
        return std::error<bool>("network::server: invalid port " + std::convert::format_int(port));
    }
    return std::network::serve(std::network::addr_from_port(port), router);
}

/// Axum-style method: serve `self` concurrently on `addr` in the background.
std::Result<std::network::ServerHandle> serve_background(std::network::Router self, std::string addr) =>
    std::network::serve_background(addr, self);

/// Axum-style method: serve `self` concurrently on `port` in the background.
std::Result<std::network::ServerHandle> serve_background(std::network::Router self, int port) =>
    std::network::serve_background(port, self);

/// Axum-style method: serve `self` concurrently using CLI/env port or `"127.0.0.1:8080"` in the background.
std::Result<std::network::ServerHandle> serve_background(std::network::Router self) =>
    std::network::serve_background(std::network::resolve_listen_addr("127.0.0.1:8080"), self);

/// Axum-style method: serve `self` concurrently on `addr` until shutdown.
std::Result<bool> serve(std::network::Router self, std::string addr) =>
    std::network::serve(addr, self);

/// Axum-style method: serve `self` concurrently on `port` until shutdown.
std::Result<bool> serve(std::network::Router self, int port) =>
    std::network::serve(port, self);

/// Axum-style method: serve `self` concurrently using CLI/env port or `"127.0.0.1:8080"` until shutdown.
std::Result<bool> serve(std::network::Router self) =>
    std::network::serve(std::network::resolve_listen_addr("127.0.0.1:8080"), self);
