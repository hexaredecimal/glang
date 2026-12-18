import std.prelude;
import std.low;
import std.any;
import std.option;
import std.panic;

/// Namespace marker for concurrency primitives.
struct std::concurrency {}

/// A typed, thread-safe communication channel backed by a Go channel.
///
/// Channels can be unbuffered (`std::channel<T>::new()`) for synchronous
/// hand-off between coroutines, or buffered (`std::channel<T>::buffered(cap)`)
/// for asynchronous queueing. Copying a `std::channel<T>` shares the same
/// underlying channel handle, matching Go channel semantics.
struct std::channel<T> {
    std::any raw;
}

/// Unbox a `std::any` value into concrete type `T`, returning the zero value
/// of `T` if `raw_val` is nil.
T std::concurrency::unbox_any<T>(std::any raw_val) {
    T out;
    std::any dst = &out;
    std::asm(
        "if raw_val != nil {\n  rv := reflect.ValueOf(raw_val)\n  dv := reflect.ValueOf(dst).Elem()\n  if rv.Type().AssignableTo(dv.Type()) {\n    dv.Set(rv)\n  } else if rv.Type().ConvertibleTo(dv.Type()) {\n    dv.Set(rv.Convert(dv.Type()))\n  }\n}"
    );
    return out;
}

/// Create a new unbuffered channel for values of type `T`.
std::channel<T> std::channel<T>::new() =>
    std::channel<T>{
        raw: std::low::asm<std::any>("make(chan any)")
    };

/// Create a new buffered channel with capacity `capacity_val`.
///
/// Negative capacities are clamped to 0 (unbuffered).
std::channel<T> std::channel<T>::buffered(int capacity_val) {
    int cap_n = if (capacity_val < 0) { yield 0; } else { yield capacity_val; };
    return std::channel<T>{
        raw: std::low::asm<std::any>("make(chan any, int(cap_n))")
    };
}

/// Alias for `std::channel<T>::buffered(capacity_val)`.
std::channel<T> std::channel<T>::with_capacity(int capacity_val) =>
    std::channel<T>::buffered(capacity_val);

/// Push `value` into the channel, blocking until a receiver is ready or buffer
/// space is available.
void push<T>(std::channel<T> self, T value) {
    std::any boxed = value;
    std::asm(
        "if ch, ok := self.raw.(chan any); ok && ch != nil {\n  ch <- boxed\n}"
    );
}

/// Alias for `push(self, value)`.
void send<T>(std::channel<T> self, T value) {
    push(self, value);
}

/// Attempt to push `value` without blocking.
///
/// Returns `true` if `value` was sent immediately, or `false` if the channel
/// was not ready to accept a write.
bool try_push<T>(std::channel<T> self, T value) {
    std::any boxed = value;
    return std::low::asm<bool>(
        "func() bool {\n  ch, ok := self.raw.(chan any)\n  if !ok || ch == nil { return false }\n  select {\n  case ch <- boxed:\n    return true\n  default:\n    return false\n  }\n}()"
    );
}

/// Alias for `try_push(self, value)`.
bool try_send<T>(std::channel<T> self, T value) =>
    try_push(self, value);

/// Blocking receive returning `(value, ok)`.
///
/// When the channel is closed and drained, returns `(zero_value, false)`.
(T, bool) fetch_ok<T>(std::channel<T> self) {
    T out;
    std::any dst = &out;
    bool received = std::low::asm<bool>(
        "func() bool {\n  ch, valid := self.raw.(chan any)\n  if !valid || ch == nil { return false }\n  v, open := <-ch\n  if !open { return false }\n  if v != nil {\n    rv := reflect.ValueOf(v)\n    dv := reflect.ValueOf(dst).Elem()\n    if rv.Type().AssignableTo(dv.Type()) {\n      dv.Set(rv)\n    } else if rv.Type().ConvertibleTo(dv.Type()) {\n      dv.Set(rv.Convert(dv.Type()))\n    }\n  }\n  return true\n}()"
    );
    return (out, received);
}

/// Alias for `fetch_ok(self)`.
(T, bool) recv_ok<T>(std::channel<T> self) =>
    fetch_ok(self);

/// Blocking receive returning `Some(value)`, or `None` once the channel is
/// closed and drained.
std::Option<T> fetch<T>(std::channel<T> self) {
    auto (val, ok) = fetch_ok(self);
    if (ok) {
        return some(val);
    }
    return none<T>();
}

/// Alias for `fetch(self)`.
std::Option<T> recv<T>(std::channel<T> self) =>
    fetch(self);

/// Blocking receive returning the received value, or `fallback` if closed.
T fetch_or<T>(std::channel<T> self, T fallback) {
    auto (val, ok) = fetch_ok(self);
    if (ok) {
        return val;
    }
    return fallback;
}

/// Non-blocking receive returning `Some(value)` if an element is immediately
/// ready, or `None` if the channel is currently empty or closed.
std::Option<T> try_fetch<T>(std::channel<T> self) {
    T out;
    std::any dst = &out;
    bool received = std::low::asm<bool>(
        "func() bool {\n  ch, valid := self.raw.(chan any)\n  if !valid || ch == nil { return false }\n  select {\n  case v, open := <-ch:\n    if !open { return false }\n    if v != nil {\n      rv := reflect.ValueOf(v)\n      dv := reflect.ValueOf(dst).Elem()\n      if rv.Type().AssignableTo(dv.Type()) {\n        dv.Set(rv)\n      } else if rv.Type().ConvertibleTo(dv.Type()) {\n        dv.Set(rv.Convert(dv.Type()))\n      }\n    }\n    return true\n  default:\n    return false\n  }\n}()"
    );
    if (received) {
        return some(out);
    }
    return none<T>();
}

/// Alias for `try_fetch(self)`.
std::Option<T> try_recv<T>(std::channel<T> self) =>
    try_fetch(self);

/// Close the channel, signalling to receivers that no more values will be sent.
void close<T>(std::channel<T> self) {
    std::asm(
        "if ch, ok := self.raw.(chan any); ok && ch != nil {\n  close(ch)\n}"
    );
}

/// Return the number of elements currently queued in the channel buffer.
int length<T>(std::channel<T> self) =>
    std::low::asm<int>(
        "func() int32 {\n  ch, ok := self.raw.(chan any)\n  if !ok || ch == nil { return 0 }\n  return int32(len(ch))\n}()"
    );

/// Return the buffer capacity of the channel (0 for unbuffered channels).
int capacity<T>(std::channel<T> self) =>
    std::low::asm<int>(
        "func() int32 {\n  ch, ok := self.raw.(chan any)\n  if !ok || ch == nil { return 0 }\n  return int32(cap(ch))\n}()"
    );

/// Report whether the channel currently has zero buffered elements.
bool is_empty<T>(std::channel<T> self) =>
    length(self) == 0;

/// Report whether a buffered channel is currently full.
bool is_full<T>(std::channel<T> self) {
    int c = capacity(self);
    return c > 0 && length(self) >= c;
}

/// Non-blocking readiness check: if `self` is ready to read, fetches the value
/// and invokes `handler(value)`, returning `true`; otherwise returns `false`.
bool when_readable<T>(std::channel<T> self, void (*handler)(T)) {
    std::Option<T> item = try_fetch(self);
    if (is_some(item)) {
        handler(unwrap(item));
        return true;
    }
    return false;
}

/// Non-blocking readiness check: if `self` is ready to write, pushes `value`
/// and invokes `handler()`, returning `true`; otherwise returns `false`.
bool when_writable<T>(std::channel<T> self, T value, void (*handler)()) {
    if (try_push(self, value)) {
        handler();
        return true;
    }
    return false;
}

/// Continuously fetch values from `self` and invoke `handler(value)` until the
/// channel is closed and drained.
void for_each<T>(std::channel<T> self, void (*handler)(T)) {
    while (true) {
        auto (val, ok) = fetch_ok(self);
        if (!ok) {
            break;
        }
        handler(val);
    }
}
