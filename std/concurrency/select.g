import std.prelude;
import std.low;
import std.any;
import std.container.list;
import std.time.duration;
import std.concurrency.channel;

/// Internal descriptor for a single branch registered on a `Selector`.
///
/// `kind`:
/// - `0`: receive from channel (`on_recv` / `on_fetch`)
/// - `1`: send to channel (`on_send` / `on_push`)
/// - `2`: non-blocking default fallback (`on_default`)
/// - `3`: timeout duration (`on_timeout` / `on_timeout_ms`)
struct std::concurrency::SelectCase {
    int kind;
    std::any raw_chan;
    std::any send_val;
    long timeout_nanos;
    void (*on_recv)(std::any, bool);
    void (*on_ready)();
}

/// Library-form equivalent of Go's `select` statement across one or more
/// channels of any type.
///
/// Register read, write, timeout, or default handlers with `on_recv`,
/// `on_send`, `on_timeout_ms`, and `on_default`, then call `select()` (or
/// `wait()` / `run()`) to block until one branch is ready and run its handler.
struct std::concurrency::Selector {
    std::List<std::concurrency::SelectCase> cases;
}

void __glang_select_noop_recv(std::any _v, bool _ok) {}
void __glang_select_noop_ready() {}

/// Create an empty channel `Selector`.
std::concurrency::Selector std::concurrency::Selector::new() =>
    std::concurrency::Selector{
        cases: std::List<std::concurrency::SelectCase>::new()
    };

/// Convenience factory for creating a new `Selector`.
std::concurrency::Selector std::concurrency::select() =>
    std::concurrency::Selector::new();

/// Register a receive branch that calls `handler(value)` when `ch` is ready to
/// read an open value.
std::concurrency::Selector* on_recv<T>(
    std::concurrency::Selector* self,
    std::channel<T> ch,
    void (*handler)(T)
) {
    auto adapter = { (std::any raw_val, bool open) ->
        if (open) {
            T typed = std::concurrency::unbox_any<T>(raw_val);
            handler(typed);
        }
    };
    self.cases.push(std::concurrency::SelectCase{
        kind: 0,
        raw_chan: ch.raw,
        send_val: nullptr,
        timeout_nanos: 0 as long,
        on_recv: adapter,
        on_ready: __glang_select_noop_ready
    });
    return self;
}

/// Alias for `on_recv(self, ch, handler)`.
std::concurrency::Selector* on_fetch<T>(
    std::concurrency::Selector* self,
    std::channel<T> ch,
    void (*handler)(T)
) => on_recv(self, ch, handler);

/// Register a receive branch that calls `handler(value, ok)` when `ch` is ready
/// to read, allowing callers to detect channel closure (`ok == false`).
std::concurrency::Selector* on_recv_ok<T>(
    std::concurrency::Selector* self,
    std::channel<T> ch,
    void (*handler)(T, bool)
) {
    auto adapter = { (std::any raw_val, bool open) ->
        T typed = std::concurrency::unbox_any<T>(raw_val);
        handler(typed, open);
    };
    self.cases.push(std::concurrency::SelectCase{
        kind: 0,
        raw_chan: ch.raw,
        send_val: nullptr,
        timeout_nanos: 0 as long,
        on_recv: adapter,
        on_ready: __glang_select_noop_ready
    });
    return self;
}

/// Alias for `on_recv_ok(self, ch, handler)`.
std::concurrency::Selector* on_fetch_ok<T>(
    std::concurrency::Selector* self,
    std::channel<T> ch,
    void (*handler)(T, bool)
) => on_recv_ok(self, ch, handler);

/// Register a send branch that pushes `value` into `ch` when `ch` is ready to
/// write and then invokes `handler()`.
std::concurrency::Selector* on_send<T>(
    std::concurrency::Selector* self,
    std::channel<T> ch,
    T value,
    void (*handler)()
) {
    std::any boxed = value;
    self.cases.push(std::concurrency::SelectCase{
        kind: 1,
        raw_chan: ch.raw,
        send_val: boxed,
        timeout_nanos: 0 as long,
        on_recv: __glang_select_noop_recv,
        on_ready: handler
    });
    return self;
}

/// Alias for `on_send(self, ch, value, handler)`.
std::concurrency::Selector* on_push<T>(
    std::concurrency::Selector* self,
    std::channel<T> ch,
    T value,
    void (*handler)()
) => on_send(self, ch, value, handler);

/// Register a non-blocking default branch that runs `handler()` immediately if
/// no other channel branch is ready.
std::concurrency::Selector* on_default(
    std::concurrency::Selector* self,
    void (*handler)()
) {
    self.cases.push(std::concurrency::SelectCase{
        kind: 2,
        raw_chan: nullptr,
        send_val: nullptr,
        timeout_nanos: 0 as long,
        on_recv: __glang_select_noop_recv,
        on_ready: handler
    });
    return self;
}

/// Register a timeout branch that fires after `duration` if no other channel
/// branch becomes ready first.
std::concurrency::Selector* on_timeout(
    std::concurrency::Selector* self,
    std::time::Duration duration,
    void (*handler)()
) {
    self.cases.push(std::concurrency::SelectCase{
        kind: 3,
        raw_chan: nullptr,
        send_val: nullptr,
        timeout_nanos: duration.nanos,
        on_recv: __glang_select_noop_recv,
        on_ready: handler
    });
    return self;
}

/// Register a timeout branch that fires after `ms` milliseconds.
std::concurrency::Selector* on_timeout_ms(
    std::concurrency::Selector* self,
    int ms,
    void (*handler)()
) => on_timeout(self, std::time::Duration::from_millis(ms as long), handler);

/// Execute one Go `select` operation across all registered cases, invoking the
/// winning case's callback and returning its 0-based case index (`-1` if empty).
int select(std::concurrency::Selector* self) =>
    std::low::asm<int>(
        "func() int32 {\n  items := self.cases.items\n  if len(items) == 0 { return -1 }\n  goCases := make([]reflect.SelectCase, len(items))\n  anyZero := reflect.Zero(reflect.TypeOf((*any)(nil)).Elem())\n  for i, c := range items {\n    switch c.kind {\n    case 0:\n      goCases[i] = reflect.SelectCase{Dir: reflect.SelectRecv, Chan: reflect.ValueOf(c.raw_chan)}\n    case 1:\n      sendRv := anyZero\n      if c.send_val != nil { sendRv = reflect.ValueOf(c.send_val) }\n      goCases[i] = reflect.SelectCase{Dir: reflect.SelectSend, Chan: reflect.ValueOf(c.raw_chan), Send: sendRv}\n    case 2:\n      goCases[i] = reflect.SelectCase{Dir: reflect.SelectDefault}\n    case 3:\n      goCases[i] = reflect.SelectCase{Dir: reflect.SelectRecv, Chan: reflect.ValueOf(time.After(time.Duration(c.timeout_nanos)))}\n    }\n  }\n  chosen, recvVal, recvOK := reflect.Select(goCases)\n  c := items[chosen]\n  if c.kind == 0 {\n    var v any\n    if recvOK && recvVal.IsValid() { v = recvVal.Interface() }\n    if c.on_recv != nil { c.on_recv(v, recvOK) }\n  } else {\n    if c.on_ready != nil { c.on_ready() }\n  }\n  return int32(chosen)\n}()"
    );

/// Alias for `select(self)`.
int wait(std::concurrency::Selector* self) => select(self);

/// Alias for `select(self)`.
int run(std::concurrency::Selector* self) => select(self);

/// Execute `select(self)` `count` times in sequence.
void run_times(std::concurrency::Selector* self, int count) {
    for (int i = 0; i < count; i += 1) {
        select(self);
    }
}

/// Remove all registered cases from `self` so it can be reused.
void reset(std::concurrency::Selector* self) {
    self.cases.clear();
}
