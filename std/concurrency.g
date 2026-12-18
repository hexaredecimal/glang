import std.prelude;
import std.low;
import std.any;
import std.time.duration;
import std.concurrency.channel;
import std.concurrency.select;

/// Spawn a concurrent coroutine executing `task` in the background.
///
/// Compiler hook lowered directly to Go's `go expr()` statement.
/// Accepts either a zero-argument callable/closure (e.g. `() -> { ... }`)
/// or a direct function call expression (e.g. `worker(ch, id)`).
void std::spawn(void (*task)());

/// Alias of `std::spawn` under the `std::concurrency` namespace.
void std::concurrency::spawn(void (*task)());

/// Pause the current coroutine for `duration`.
void std::concurrency::sleep(std::time::Duration duration) {
    long nanos = duration.nanos;
    std::asm("time.Sleep(time.Duration(nanos))");
}

/// Pause the current coroutine for `ms` milliseconds.
void std::concurrency::sleep_ms(int ms) {
    std::concurrency::sleep(std::time::Duration::from_millis(ms as long));
}

/// Return a channel that receives `true` once after `duration` elapses.
std::channel<bool> std::concurrency::after(std::time::Duration duration) {
    std::channel<bool> timer_ch = std::channel<bool>::buffered(1);
    long nanos = duration.nanos;
    std::spawn(() -> {
        std::asm("time.Sleep(time.Duration(nanos))");
        timer_ch.push(true);
    });
    return timer_ch;
}

/// Return a channel that receives `true` once after `ms` milliseconds.
std::channel<bool> std::concurrency::after_ms(int ms) =>
    std::concurrency::after(std::time::Duration::from_millis(ms as long));

/// Synchronization barrier for waiting on a group of spawned coroutines,
/// backed by Go's `sync.WaitGroup`.
struct std::concurrency::WaitGroup {
    std::any raw;
}

/// Create a new `WaitGroup`.
std::concurrency::WaitGroup std::concurrency::WaitGroup::new() =>
    std::concurrency::WaitGroup{
        raw: std::low::asm<std::any>("&sync.WaitGroup{}")
    };

/// Add `delta` to the `WaitGroup` counter.
void add(std::concurrency::WaitGroup self, int delta) {
    std::asm("if wg, ok := self.raw.(*sync.WaitGroup); ok && wg != nil { wg.Add(int(delta)) }");
}

/// Decrement the `WaitGroup` counter by one.
void done(std::concurrency::WaitGroup self) {
    std::asm("if wg, ok := self.raw.(*sync.WaitGroup); ok && wg != nil { wg.Done() }");
}

/// Block until the `WaitGroup` counter reaches zero.
void wait(std::concurrency::WaitGroup self) {
    std::asm("if wg, ok := self.raw.(*sync.WaitGroup); ok && wg != nil { wg.Wait() }");
}

/// Mutual exclusion lock backed by Go's `sync.Mutex`.
struct std::concurrency::Mutex {
    std::any raw;
}

/// Create a new unlocked `Mutex`.
std::concurrency::Mutex std::concurrency::Mutex::new() =>
    std::concurrency::Mutex{
        raw: std::low::asm<std::any>("&sync.Mutex{}")
    };

/// Acquire the lock, blocking until it is available.
void lock(std::concurrency::Mutex self) {
    std::asm("if m, ok := self.raw.(*sync.Mutex); ok && m != nil { m.Lock() }");
}

/// Release the lock.
void unlock(std::concurrency::Mutex self) {
    std::asm("if m, ok := self.raw.(*sync.Mutex); ok && m != nil { m.Unlock() }");
}

/// Try to acquire the lock without blocking, returning `true` on success.
bool try_lock(std::concurrency::Mutex self) =>
    std::low::asm<bool>("func() bool { m, ok := self.raw.(*sync.Mutex); if !ok || m == nil { return false }; return m.TryLock() }()");
