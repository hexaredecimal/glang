import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.convert;
import std.reflect;
import std.container.list;
import std.container.map;
import std.concurrency;
import std.concurrency.channel;
import std.web.style;

/// Thread-safe observable event broadcaster for reactive state updates.
struct std::web::ChangeNotifier {
    std::concurrency::Mutex mu;
    std::List<std::List<std::channel<bool>>> listeners_cell;
}

/// Construct a new `ChangeNotifier`.
std::web::ChangeNotifier std::web::ChangeNotifier::new() {
    std::List<std::channel<bool>> list = std::List<std::channel<bool>>::new();
    std::List<std::List<std::channel<bool>>> cell = std::List<std::List<std::channel<bool>>>::new();
    push(&cell, list);
    return std::web::ChangeNotifier{
        mu: std::concurrency::Mutex::new(),
        listeners_cell: cell
    };
}

/// Register an existing notification channel on `self` (deduplicated by channel handle).
void attach(std::web::ChangeNotifier self, std::channel<bool> ch) {
    self.mu.lock();
    std::List<std::channel<bool>> items = get(&self.listeners_cell, 0);
    bool exists = false;
    for (int i = 0; i < length(&items); i += 1) {
        std::any cur_raw = items.items[i].raw;
        std::any new_raw = ch.raw;
        if (std::low::asm<bool>("cur_raw == new_raw")) {
            exists = true;
            break;
        }
    }
    if (!exists) {
        push(&items, ch);
        set(&self.listeners_cell, 0, items);
    }
    self.mu.unlock();
}

/// Create and attach a new buffered notification channel to `self`.
std::channel<bool> subscribe(std::web::ChangeNotifier self) {
    std::channel<bool> ch = std::channel<bool>::buffered(16);
    attach(self, ch);
    return ch;
}

/// Notify all subscribers without blocking.
void notify(std::web::ChangeNotifier self) {
    self.mu.lock();
    std::List<std::channel<bool>> items = get(&self.listeners_cell, 0);
    std::channel<bool>[] snapshot = as_slice(&items);
    self.mu.unlock();

    for (int i = 0; i < snapshot.length; i += 1) {
        snapshot[i].try_push(true);
    }
}

/// Shared hook/signal storage for the active `WebApp` render pass.
struct std::web::DefaultContextStore {
    bool active;
    std::string path;
    int cursor;
    std::channel<bool> dirty_ch;
    std::concurrency::Mutex hooks_mu;
    std::List<std::any[std::string]> hooks_cell;
    std::List<bool[std::string]> async_started_cell;
    std::List<std::any[std::string]> async_snaps_cell;
}

/// Snapshot of parent component scope `(path, cursor)` saved across `std::web::component(...)`.
struct std::web::ContextScope {
    std::string path;
    int cursor;
}

/// Internal holder for the currently rendering default build context.
struct std::web::DefaultContextHolder {
    std::concurrency::Mutex render_mu;
    std::concurrency::Mutex lock;
    std::List<std::web::DefaultContextStore> store;
}

std::web::DefaultContextHolder __web_make_default_holder() {
    std::List<std::web::DefaultContextStore> s = std::List<std::web::DefaultContextStore>::new();
    std::any[std::string] empty_hooks = [:];
    std::List<std::any[std::string]> hc = std::List<std::any[std::string]>::new();
    push(&hc, empty_hooks);

    bool[std::string] empty_started = [:];
    std::List<bool[std::string]> sc = std::List<bool[std::string]>::new();
    push(&sc, empty_started);

    std::any[std::string] empty_snaps = [:];
    std::List<std::any[std::string]> snc = std::List<std::any[std::string]>::new();
    push(&snc, empty_snaps);

    push(&s, std::web::DefaultContextStore{
        active: false,
        path: "root",
        cursor: 0,
        dirty_ch: std::channel<bool>::buffered(1),
        hooks_mu: std::concurrency::Mutex::new(),
        hooks_cell: hc,
        async_started_cell: sc,
        async_snaps_cell: snc
    });
    return std::web::DefaultContextHolder{
        render_mu: std::concurrency::Mutex::new(),
        lock: std::concurrency::Mutex::new(),
        store: s
    };
}

std::web::DefaultContextHolder __web_default_ctx_holder = __web_make_default_holder();

/// Activate `store` as the implicit default build context for the current render pass.
void std::web::push_default_context(
    std::string path,
    std::channel<bool> dirty_ch,
    std::concurrency::Mutex hooks_mu,
    std::List<std::any[std::string]> hooks_cell,
    std::List<bool[std::string]> async_started_cell,
    std::List<std::any[std::string]> async_snaps_cell
) {
    __web_default_ctx_holder.render_mu.lock();
    __web_default_ctx_holder.lock.lock();
    __web_default_ctx_holder.store.items[0] = std::web::DefaultContextStore{
        active: true,
        path: path,
        cursor: 0,
        dirty_ch: dirty_ch,
        hooks_mu: hooks_mu,
        hooks_cell: hooks_cell,
        async_started_cell: async_started_cell,
        async_snaps_cell: async_snaps_cell
    };
    __web_default_ctx_holder.lock.unlock();
}

/// Push a nested component scope `key` inside an active render pass, preserving parent cursor.
std::web::ContextScope std::web::push_component_scope(std::string key) {
    __web_default_ctx_holder.lock.lock();
    std::web::DefaultContextStore st = __web_default_ctx_holder.store.items[0];
    std::web::ContextScope prev = std::web::ContextScope{path: st.path, cursor: st.cursor};
    st.path = st.path + "/" + key;
    st.cursor = 0;
    __web_default_ctx_holder.store.items[0] = st;
    __web_default_ctx_holder.lock.unlock();
    return prev;
}

/// Restore the parent component `(path, cursor)` after a child component returns.
void std::web::pop_component_scope(std::web::ContextScope prev) {
    __web_default_ctx_holder.lock.lock();
    std::web::DefaultContextStore st = __web_default_ctx_holder.store.items[0];
    st.path = prev.path;
    st.cursor = prev.cursor;
    __web_default_ctx_holder.store.items[0] = st;
    __web_default_ctx_holder.lock.unlock();
}

/// Deactivate the implicit default build context after a render pass finishes.
void std::web::clear_default_context() {
    __web_default_ctx_holder.lock.lock();
    std::web::DefaultContextStore st = __web_default_ctx_holder.store.items[0];
    st.active = false;
    st.cursor = 0;
    __web_default_ctx_holder.store.items[0] = st;
    __web_default_ctx_holder.lock.unlock();
    __web_default_ctx_holder.render_mu.unlock();
}

std::Result<T> web_state_unbox<T>(std::any boxed) {
    if (std::low::asm<bool>("boxed == nil")) {
        return std::error<T>("nil boxed state");
    }
    T out;
    std::any dst = &out;
    bool ok_cast = std::low::asm<bool>(
        "func() bool {\n  rv := reflect.ValueOf(boxed)\n  dv := reflect.ValueOf(dst).Elem()\n  if rv.Type().AssignableTo(dv.Type()) {\n    dv.Set(rv)\n    return true\n  }\n  if rv.Type().ConvertibleTo(dv.Type()) {\n    dv.Set(rv.Convert(dv.Type()))\n    return true\n  }\n  return false\n}()"
    );
    if (!ok_cast) {
        return std::error<T>("state type mismatch");
    }
    return std::ok(out);
}

/// Thread-safe reactive state cell.
///
/// Inside a view rendered by `WebApp`, `State<T>::new(initial)` automatically binds
/// into the active default build context so state persists across re-renders and triggers
/// automatic UI rebuilds on `.set(...)` / `.update(...)`. Outside a view, it behaves as a
/// standalone concurrent reactive cell that auto-subscribes any view calling `.get()`.
struct std::web::State<T> {
    std::concurrency::Mutex mu;
    std::List<T> cell;
    std::web::ChangeNotifier notifier;
}

/// Global convenience alias so users can write `State<int>::new(5)`.
type State<T> = std::web::State<T>;

/// Create (or resume from the active default build context) a reactive `State<T>`.
std::web::State<T> std::web::State<T>::new(T initial) {
    __web_default_ctx_holder.lock.lock();
    std::web::DefaultContextStore ctx = __web_default_ctx_holder.store.items[0];
    if (ctx.active) {
        int idx = ctx.cursor;
        ctx.cursor = idx + 1;
        __web_default_ctx_holder.store.items[0] = ctx;
        __web_default_ctx_holder.lock.unlock();

        std::string slot_key = ctx.path + "#s_" + std::convert::format_int(idx);
        ctx.hooks_mu.lock();
        std::any[std::string] hooks = ctx.hooks_cell.items[0];
        std::Option<std::any> existing = get_opt(hooks, slot_key);
        if (is_some(existing)) {
            std::Result<std::web::State<T>> parsed = web_state_unbox<std::web::State<T>>(unwrap_option(existing));
            if (is_ok(parsed)) {
                ctx.hooks_mu.unlock();
                return unwrap(parsed);
            }
        }
        std::List<T> c = std::List<T>::new();
        push(&c, initial);
        std::web::State<T> created = std::web::State<T>{
            mu: std::concurrency::Mutex::new(),
            cell: c,
            notifier: std::web::ChangeNotifier::new()
        };
        attach(created.notifier, ctx.dirty_ch);
        std::any boxed = created;
        set(&hooks, slot_key, boxed);
        ctx.hooks_cell.items[0] = hooks;
        ctx.hooks_mu.unlock();
        return created;
    }
    __web_default_ctx_holder.lock.unlock();

    std::List<T> c = std::List<T>::new();
    push(&c, initial);
    return std::web::State<T>{
        mu: std::concurrency::Mutex::new(),
        cell: c,
        notifier: std::web::ChangeNotifier::new()
    };
}

/// Concise helper alias for `std::web::State<T>::new(initial)`.
std::web::State<T> std::web::state<T>(T initial) =>
    std::web::State<T>::new(initial);

/// React-style hook alias using the default build context (`use_state(initial)`).
std::web::State<T> std::web::use_state<T>(T initial) =>
    std::web::State<T>::new(initial);

/// Read the current value of `self` safely from any coroutine.
/// Automatically subscribes the active UI render context when read inside a view.
T get<T>(std::web::State<T> self) {
    __web_default_ctx_holder.lock.lock();
    bool active = __web_default_ctx_holder.store.items[0].active;
    std::channel<bool> dirty = __web_default_ctx_holder.store.items[0].dirty_ch;
    __web_default_ctx_holder.lock.unlock();
    if (active) {
        attach(self.notifier, dirty);
    }

    self.mu.lock();
    T val = self.cell.items[0];
    self.mu.unlock();
    return val;
}

/// Concise alias for `get(self)`.
T value<T>(std::web::State<T> self) =>
    get(self);

/// Replace the value stored in `self` and trigger observers / UI re-renders.
void set<T>(std::web::State<T> self, T next) {
    self.mu.lock();
    self.cell.items[0] = next;
    self.mu.unlock();
    notify(self.notifier);
}

/// Atomically transform `self` via `updater(current)` and trigger UI re-renders.
T update<T>(std::web::State<T> self, T (*updater)(T)) {
    self.mu.lock();
    T cur = self.cell.items[0];
    T next = updater(cur);
    self.cell.items[0] = next;
    self.mu.unlock();
    notify(self.notifier);
    return next;
}

/// Attach an external notification channel to `self`.
void attach<T>(std::web::State<T> self, std::channel<bool> ch) {
    attach(self.notifier, ch);
}

/// Subscribe to updates on `self`.
std::channel<bool> subscribe<T>(std::web::State<T> self) =>
    subscribe(self.notifier);

/// Status of an async task or stream.
enum std::web::ConnectionState {
    Waiting,
    Active,
    Done,
    Error
}

/// Snapshot representing async loading/streaming progress.
struct std::web::AsyncSnapshot<T> {
    std::web::ConnectionState state;
    bool has_value;
    T value;
    std::string error_msg;
}

/// Pending snapshot.
std::web::AsyncSnapshot<T> std::web::AsyncSnapshot<T>::waiting() {
    T zero;
    return std::web::AsyncSnapshot<T>{
        state: std::web::ConnectionState::Waiting,
        has_value: false,
        value: zero,
        error_msg: ""
    };
}

/// Active streaming snapshot carrying `val`.
std::web::AsyncSnapshot<T> std::web::AsyncSnapshot<T>::active(T val) =>
    std::web::AsyncSnapshot<T>{
        state: std::web::ConnectionState::Active,
        has_value: true,
        value: val,
        error_msg: ""
    };

/// Completed snapshot carrying `val`.
std::web::AsyncSnapshot<T> std::web::AsyncSnapshot<T>::done(T val) =>
    std::web::AsyncSnapshot<T>{
        state: std::web::ConnectionState::Done,
        has_value: true,
        value: val,
        error_msg: ""
    };

/// Failed snapshot carrying `msg`.
std::web::AsyncSnapshot<T> std::web::AsyncSnapshot<T>::with_error(std::string msg) {
    T zero;
    return std::web::AsyncSnapshot<T>{
        state: std::web::ConnectionState::Error,
        has_value: false,
        value: zero,
        error_msg: msg
    };
}

bool is_waiting<T>(std::web::AsyncSnapshot<T> self) => self.state == std::web::ConnectionState::Waiting;
bool is_active<T>(std::web::AsyncSnapshot<T> self) => self.state == std::web::ConnectionState::Active;
bool is_done<T>(std::web::AsyncSnapshot<T> self) => self.state == std::web::ConnectionState::Done;
bool has_data<T>(std::web::AsyncSnapshot<T> self) => self.has_value;
bool has_error<T>(std::web::AsyncSnapshot<T> self) => self.state == std::web::ConnectionState::Error;
T require_data<T>(std::web::AsyncSnapshot<T> self) => self.value;
T data_or<T>(std::web::AsyncSnapshot<T> self, T fallback) {
    if (self.has_value) { return self.value; }
    return fallback;
}

/// Launch `task()` concurrently using the default build context and return its `AsyncSnapshot<T>`.
std::web::AsyncSnapshot<T> std::web::use_future<T>(std::string key, std::Result<T> (*task)()) {
    __web_default_ctx_holder.lock.lock();
    std::web::DefaultContextStore ctx = __web_default_ctx_holder.store.items[0];
    __web_default_ctx_holder.lock.unlock();

    if (!ctx.active) {
        std::Result<T> r = task();
        return switch (r) {
            case std::Ok<T> v -> std::web::AsyncSnapshot<T>::done(v.value)
            case std::Err e -> std::web::AsyncSnapshot<T>::with_error(e.message)
        };
    }

    std::string slot_key = ctx.path + "#fut_" + key;
    ctx.hooks_mu.lock();
    bool[std::string] started = ctx.async_started_cell.items[0];
    if (!get_or(started, slot_key, false)) {
        set(&started, slot_key, true);
        ctx.async_started_cell.items[0] = started;

        std::any[std::string] snaps = ctx.async_snaps_cell.items[0];
        std::any wbox = std::web::AsyncSnapshot<T>::waiting();
        set(&snaps, slot_key, wbox);
        ctx.async_snaps_cell.items[0] = snaps;
        ctx.hooks_mu.unlock();

        std::concurrency::Mutex mu = ctx.hooks_mu;
        std::List<std::any[std::string]> scell = ctx.async_snaps_cell;
        std::channel<bool> dirty = ctx.dirty_ch;
        std::spawn(() -> {
            std::Result<T> res = task();
            std::web::AsyncSnapshot<T> next_snap = switch (res) {
                case std::Ok<T> v -> std::web::AsyncSnapshot<T>::done(v.value)
                case std::Err e -> std::web::AsyncSnapshot<T>::with_error(e.message)
            };
            mu.lock();
            std::any[std::string] ss = scell.items[0];
            std::any box = next_snap;
            set(&ss, slot_key, box);
            scell.items[0] = ss;
            mu.unlock();
            dirty.try_push(true);
        });
        return std::web::AsyncSnapshot<T>::waiting();
    }

    std::any[std::string] snaps = ctx.async_snaps_cell.items[0];
    std::Option<std::any> cur = get_opt(snaps, slot_key);
    ctx.hooks_mu.unlock();
    if (is_some(cur)) {
        auto parsed = web_state_unbox<std::web::AsyncSnapshot<T>>(unwrap_option(cur));
        if (is_ok(parsed)) {
            return unwrap(parsed);
        }
    }
    return std::web::AsyncSnapshot<T>::waiting();
}

/// Subscribe concurrently to `stream` using the default build context and return its `AsyncSnapshot<T>`.
std::web::AsyncSnapshot<T> std::web::use_stream<T>(std::string key, std::channel<T> stream) {
    __web_default_ctx_holder.lock.lock();
    std::web::DefaultContextStore ctx = __web_default_ctx_holder.store.items[0];
    __web_default_ctx_holder.lock.unlock();
    if (!ctx.active) {
        return std::web::AsyncSnapshot<T>::waiting();
    }

    std::string slot_key = ctx.path + "#stream_" + key;
    ctx.hooks_mu.lock();
    bool[std::string] started = ctx.async_started_cell.items[0];
    if (!get_or(started, slot_key, false)) {
        set(&started, slot_key, true);
        ctx.async_started_cell.items[0] = started;

        std::any[std::string] snaps = ctx.async_snaps_cell.items[0];
        std::any wbox = std::web::AsyncSnapshot<T>::waiting();
        set(&snaps, slot_key, wbox);
        ctx.async_snaps_cell.items[0] = snaps;
        ctx.hooks_mu.unlock();

        std::concurrency::Mutex mu = ctx.hooks_mu;
        std::List<std::any[std::string]> scell = ctx.async_snaps_cell;
        std::channel<bool> dirty = ctx.dirty_ch;
        std::spawn(() -> {
            T last_val;
            bool had_val = false;
            while (true) {
                auto (v, open) = stream.fetch_ok();
                if (!open) {
                    mu.lock();
                    std::any[std::string] ss = scell.items[0];
                    T zero;
                    std::any dbox = if (had_val) { yield std::web::AsyncSnapshot<T>::done(last_val); } else { yield std::web::AsyncSnapshot<T>::done(zero); };
                    set(&ss, slot_key, dbox);
                    scell.items[0] = ss;
                    mu.unlock();
                    dirty.try_push(true);
                    break;
                }
                last_val = v;
                had_val = true;
                mu.lock();
                std::any[std::string] ss = scell.items[0];
                std::any abox = std::web::AsyncSnapshot<T>::active(v);
                set(&ss, slot_key, abox);
                scell.items[0] = ss;
                mu.unlock();
                dirty.try_push(true);
            }
        });
        return std::web::AsyncSnapshot<T>::waiting();
    }

    std::any[std::string] snaps = ctx.async_snaps_cell.items[0];
    std::Option<std::any> cur = get_opt(snaps, slot_key);
    ctx.hooks_mu.unlock();
    if (is_some(cur)) {
        auto parsed = web_state_unbox<std::web::AsyncSnapshot<T>>(unwrap_option(cur));
        if (is_ok(parsed)) {
            return unwrap(parsed);
        }
    }
    return std::web::AsyncSnapshot<T>::waiting();
}
