import std.prelude;
import std.any;
import std.option;
import std.string;
import std.string.builder;
import std.container.list;
import std.container.map;
import std.network.http;
import std.web.widget;

/// Continuation handle passed to Axum-style middleware functions (`(Request, Next) -> Response`).
struct std::network::Next {
    std::network::Response (*dispatch)(std::network::Request);
}

/// Invoke the remaining middleware layers and final route handler on `req`.
std::network::Response run(std::network::Next self, std::network::Request req) =>
    self.dispatch(req);

/// Wrapper struct for a single Axum-style middleware layer.
struct std::network::Middleware {
    std::network::Response (*fn)(std::network::Request, std::network::Next);
}

/// Registered route definition inside `std::network::Router`.
struct std::network::RouteEntry {
    std::network::Method method;
    std::string pattern;
    std::network::Response (*handler)(std::network::Request);
    bool has_state;
    std::any state;
    std::network::Middleware[] middlewares;
}

/// Composable Rust Axum-inspired HTTP router supporting path parameters (`:id`, `{id}`),
/// wildcards (`*rest`, `{*rest}`), nested subrouters, middleware layers, and shared state.
struct std::network::Router {
    std::List<std::network::RouteEntry> routes;
    bool has_fallback;
    std::network::Response (*fallback_handler)(std::network::Request);
    bool fallback_has_state;
    std::any fallback_state;
    std::network::Middleware[] fallback_middlewares;
}

std::network::Response __network_default_fallback(std::network::Request req) =>
    std::network::not_found("Not Found: " + req.path);

/// Construct an empty `Router`.
std::network::Router std::network::Router::new() =>
    std::network::Router{
        routes: std::List<std::network::RouteEntry>::new(),
        has_fallback: false,
        fallback_handler: __network_default_fallback,
        fallback_has_state: false,
        fallback_state: nullptr,
        fallback_middlewares: []
    };

/// Concise factory alias for `Router::new()`.
std::network::Router router() => std::network::Router::new();

std::string normalize_route_path(std::string p) {
    if (is_empty(p)) {
        return "/";
    }
    if (p[0] != '/') {
        return "/" + p;
    }
    return p;
}

std::string join_route_paths(std::string prefix, std::string sub) {
    std::string p = normalize_route_path(prefix);
    std::string s = normalize_route_path(sub);
    if (p == "/") {
        return s;
    }
    while (p.length > 1 && p[p.length - 1] == '/') {
        p = p[0..p.length - 1];
    }
    if (s == "/") {
        return p;
    }
    return p + s;
}

std::string[] split_path_segments(std::string path) {
    std::List<std::string> out = std::List<std::string>::new();
    std::string[] raw = std::string::split(path, "/");
    for (int i = 0; i < raw.length; i += 1) {
        if (!is_empty(raw[i])) {
            push(&out, raw[i]);
        }
    }
    return as_slice(&out);
}

std::Option<std::string[std::string]> match_route_pattern(std::string pattern, std::string path) {
    std::string[] psegs = split_path_segments(pattern);
    std::string[] rsegs = split_path_segments(path);
    std::string[std::string] params = [:];

    int i = 0;
    while (i < psegs.length) {
        std::string pseg = psegs[i];
        // Wildcard capture: *rest or {*rest}
        if (pseg.length >= 2 && pseg[0] == '*') {
            std::string key = pseg[1..pseg.length];
            std::List<std::string> tail = std::List<std::string>::new();
            for (int j = i; j < rsegs.length; j += 1) {
                push(&tail, rsegs[j]);
            }
            set(&params, key, std::string::join(as_slice(&tail), "/"));
            return some(params);
        }
        if (pseg.length >= 4 && pseg[0] == '{' && pseg[1] == '*' && pseg[pseg.length - 1] == '}') {
            std::string key = pseg[2..pseg.length - 1];
            std::List<std::string> tail = std::List<std::string>::new();
            for (int j = i; j < rsegs.length; j += 1) {
                push(&tail, rsegs[j]);
            }
            set(&params, key, std::string::join(as_slice(&tail), "/"));
            return some(params);
        }

        if (i >= rsegs.length) {
            return none<std::string[std::string]>();
        }
        std::string rseg = rsegs[i];
        if (pseg.length >= 2 && pseg[0] == ':') {
            set(&params, pseg[1..pseg.length], rseg);
        } else if (pseg.length >= 3 && pseg[0] == '{' && pseg[pseg.length - 1] == '}') {
            set(&params, pseg[1..pseg.length - 1], rseg);
        } else if (pseg != rseg) {
            return none<std::string[std::string]>();
        }
        i += 1;
    }

    if (i != rsegs.length) {
        return none<std::string[std::string]>();
    }
    return some(params);
}

std::network::Response invoke_middleware_chain(
    std::network::Response (*handler)(std::network::Request),
    std::network::Middleware[] middlewares,
    int index,
    std::network::Request req
) {
    if (index >= middlewares.length) {
        return handler(req);
    }
    std::network::Middleware mw = middlewares[index];
    auto dispatch_fn = { (std::network::Request next_req) ->
        return invoke_middleware_chain(handler, middlewares, index + 1, next_req);
    };
    return mw.fn(req, std::network::Next{dispatch: dispatch_fn});
}

/// Normalize a route handler return value into a `std::network::Response`.
std::network::Response to_response_value(std::network::Response value) => value;

/// Wrap a `Widget` handler return value as a `Response`.
std::network::Response to_response_value(std::web::Widget value) {
    std::network::Response r = value;
    return r;
}

/// Wrap any concrete widget variant handler return value as a `Response`.
std::network::Response to_response_value<T>(T value) {
    std::web::Widget w = value;
    std::network::Response r = w;
    return r;
}

std::network::Router register_route_entry(
    std::network::Router self,
    std::network::Method method,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) {
    std::List<std::network::RouteEntry> updated = std::List<std::network::RouteEntry>::from_slice(as_slice(&self.routes));
    push(&updated, std::network::RouteEntry{
        method: method,
        pattern: normalize_route_path(path),
        handler: handler,
        has_state: false,
        state: nullptr,
        middlewares: []
    });
    self.routes = updated;
    return self;
}

/// Register a route handler for `method` and `path`.
std::network::Router route(
    std::network::Router self,
    std::network::Method method,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => register_route_entry(self, method, path, handler);

/// Register a route handler returning `Widget`, a widget variant, or `Response`.
std::network::Router route<R>(
    std::network::Router self,
    std::network::Method method,
    std::string path,
    R (*handler)(std::network::Request)
) {
    std::network::Response (*adapted)(std::network::Request) = {
        (std::network::Request req) -> to_response_value(handler(req))
    };
    return register_route_entry(self, method, path, adapted);
}

/// Concise alias for `route(self, method, path, handler)`.
std::network::Router on(
    std::network::Router self,
    std::network::Method method,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, method, path, handler);

/// Concise alias for `route(self, method, path, handler)` accepting widget handlers.
std::network::Router on<R>(
    std::network::Router self,
    std::network::Method method,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, method, path, handler);

/// Register a `GET` route handler at `path`.
std::network::Router get(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Get, path, handler);

/// Register a `GET` route handler returning `Widget`, a widget variant, or `Response`.
std::network::Router get<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Get, path, handler);

/// Register a `POST` route handler at `path`.
std::network::Router post(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Post, path, handler);

/// Register a `POST` route handler returning `Widget`, a widget variant, or `Response`.
std::network::Router post<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Post, path, handler);

/// Register a `PUT` route handler at `path`.
std::network::Router put(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Put, path, handler);

/// Register a `PUT` route handler returning `Widget`, a widget variant, or `Response`.
std::network::Router put<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Put, path, handler);

/// Register a `DELETE` route handler at `path`.
std::network::Router del(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Delete, path, handler);

/// Register a `DELETE` route handler returning `Widget`, a widget variant, or `Response`.
std::network::Router del<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Delete, path, handler);

/// Alias for `del` matching HTTP DELETE method name.
std::network::Router delete_route(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Delete, path, handler);

/// Alias for `del` accepting widget handlers.
std::network::Router delete_route<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Delete, path, handler);

/// Register a `PATCH` route handler at `path`.
std::network::Router patch(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Patch, path, handler);

/// Register a `PATCH` route handler returning `Widget`, a widget variant, or `Response`.
std::network::Router patch<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Patch, path, handler);

/// Register a handler matching any HTTP method at `path`.
std::network::Router any(
    std::network::Router self,
    std::string path,
    std::network::Response (*handler)(std::network::Request)
) => route(self, std::network::Method::Any, path, handler);

/// Register an any-method handler returning `Widget`, a widget variant, or `Response`.
std::network::Router any<R>(
    std::network::Router self,
    std::string path,
    R (*handler)(std::network::Request)
) => route(self, std::network::Method::Any, path, handler);

/// Attach shared state `state` to all routes currently registered on `self`
/// that do not already have an explicit state bound.
std::network::Router with_state<S>(std::network::Router self, S state) {
    std::any boxed = state;
    std::List<std::network::RouteEntry> updated = std::List<std::network::RouteEntry>::new();
    std::network::RouteEntry[] existing = as_slice(&self.routes);
    for (int i = 0; i < existing.length; i += 1) {
        std::network::RouteEntry e = existing[i];
        if (!e.has_state) {
            e.has_state = true;
            e.state = boxed;
        }
        push(&updated, e);
    }
    self.routes = updated;
    if (!self.fallback_has_state) {
        self.fallback_has_state = true;
        self.fallback_state = boxed;
    }
    return self;
}

/// Concise alias for `with_state(self, state)`.
std::network::Router state<S>(std::network::Router self, S state) =>
    with_state(self, state);

/// Apply an outer Axum middleware layer to all currently registered routes (and fallback).
std::network::Router layer(
    std::network::Router self,
    std::network::Response (*mw)(std::network::Request, std::network::Next)
) {
    std::network::Middleware layer_item = std::network::Middleware{fn: mw};
    std::List<std::network::RouteEntry> updated = std::List<std::network::RouteEntry>::new();
    std::network::RouteEntry[] existing = as_slice(&self.routes);
    for (int i = 0; i < existing.length; i += 1) {
        std::network::RouteEntry e = existing[i];
        std::List<std::network::Middleware> mws = std::List<std::network::Middleware>::new();
        push(&mws, layer_item);
        extend(&mws, e.middlewares);
        e.middlewares = as_slice(&mws);
        push(&updated, e);
    }
    self.routes = updated;

    std::List<std::network::Middleware> fb_mws = std::List<std::network::Middleware>::new();
    push(&fb_mws, layer_item);
    extend(&fb_mws, self.fallback_middlewares);
    self.fallback_middlewares = as_slice(&fb_mws);
    return self;
}

/// Concise alias for `layer(self, mw)`.
std::network::Router use(
    std::network::Router self,
    std::network::Response (*mw)(std::network::Request, std::network::Next)
) => layer(self, mw);

/// Concise alias for `nest(self, prefix, sub)`.
std::network::Router group(std::network::Router self, std::string prefix, std::network::Router sub) =>
    nest(self, prefix, sub);

/// Mount all routes of `sub` beneath path `prefix` (preserving `sub`'s state & layers).
std::network::Router nest(
    std::network::Router self,
    std::string prefix,
    std::network::Router sub
) {
    std::List<std::network::RouteEntry> updated = std::List<std::network::RouteEntry>::from_slice(as_slice(&self.routes));
    std::network::RouteEntry[] sub_routes = as_slice(&sub.routes);
    for (int i = 0; i < sub_routes.length; i += 1) {
        std::network::RouteEntry e = sub_routes[i];
        e.pattern = join_route_paths(prefix, e.pattern);
        push(&updated, e);
    }
    self.routes = updated;
    return self;
}

/// Merge all routes of `other` directly into `self`.
std::network::Router merge(std::network::Router self, std::network::Router other) {
    std::List<std::network::RouteEntry> updated = std::List<std::network::RouteEntry>::from_slice(as_slice(&self.routes));
    extend(&updated, as_slice(&other.routes));
    self.routes = updated;
    if (!self.has_fallback && other.has_fallback) {
        self.has_fallback = true;
        self.fallback_handler = other.fallback_handler;
        self.fallback_has_state = other.fallback_has_state;
        self.fallback_state = other.fallback_state;
        self.fallback_middlewares = other.fallback_middlewares;
    }
    return self;
}

/// Register a custom fallback handler invoked when no route matches the request path.
std::network::Router fallback(
    std::network::Router self,
    std::network::Response (*handler)(std::network::Request)
) {
    self.has_fallback = true;
    self.fallback_handler = handler;
    return self;
}

/// Register a fallback handler returning `Widget`, a widget variant, or `Response`.
std::network::Router fallback<R>(
    std::network::Router self,
    R (*handler)(std::network::Request)
) {
    std::network::Response (*adapted)(std::network::Request) = {
        (std::network::Request req) -> to_response_value(handler(req))
    };
    self.has_fallback = true;
    self.fallback_handler = adapted;
    return self;
}

/// Dispatch an HTTP `Request` synchronously through matching middleware and handlers.
std::network::Response handle(std::network::Router self, std::network::Request req) {
    std::network::RouteEntry[] entries = as_slice(&self.routes);
    std::List<std::string> allowed = std::List<std::string>::new();

    for (int i = 0; i < entries.length; i += 1) {
        std::network::RouteEntry e = entries[i];
        std::Option<std::string[std::string]> m = match_route_pattern(e.pattern, req.path);
        if (is_none(m)) {
            continue;
        }
        bool method_ok = (e.method == req.method) ||
                         (e.method == std::network::Method::Any) ||
                         (req.method == std::network::Method::Head && e.method == std::network::Method::Get);
        if (!method_ok) {
            push(&allowed, std::network::method_name(e.method));
            continue;
        }
        req.params = unwrap_option(m);
        if (e.has_state) {
            req.state = e.state;
        }
        return invoke_middleware_chain(e.handler, e.middlewares, 0, req);
    }

    if (length(&allowed) > 0) {
        std::string allow_hdr = std::string::join(as_slice(&allowed), ", ");
        return with_header(
            std::network::method_not_allowed("Method Not Allowed: " + req.method_str + " " + req.path),
            "allow",
            allow_hdr
        );
    }

    if (self.fallback_has_state) {
        req.state = self.fallback_state;
    }
    return invoke_middleware_chain(self.fallback_handler, self.fallback_middlewares, 0, req);
}
