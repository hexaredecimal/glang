import std.prelude;
import std.iter;
import std.panic;
import std.container.array;
import std.container.list;
import std.container.pair;
import std.container.set;
import std.container.stack;
import std.container.queue;

/// Namespace marker for the lazy sequence module.
struct std::sequence {}

/// A single-pass, pull-based lazy sequence. Values are produced only when a
/// terminal operation (`to_list`, `fold`, `count`, `for_each`, ...) or the
/// iterator protocol consumes them.
struct std::Lazy<T> {
    /// Supplies the next stage of the pipeline.
    bool (*)() more;
    /// Produces the next value after `more` returns `true`.
    T (*)() advance;
}

/// Iterator protocol: reports whether another value is available.
bool has_next<T>(const std::Lazy<T>* self) => self.more();

/// Iterator protocol: produces the next value.
T next<T>(std::Lazy<T>* self) => self.advance();

/// Wrap any iterable as a lazy sequence.
std::Lazy<T> lazy_from<T, I>(I iterable) {
    auto iterator = iterable.iter();
    bool (*)() has = { -> iterator.has_next(); };
    T (*)() nxt = { -> iterator.next(); };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Wrap an existing iterator as a lazy sequence.
std::Lazy<T> to_lazy<T>(std::Iterator<T> iterator) {
    bool (*)() has = { -> iterator.has_next(); };
    T (*)() nxt = { -> iterator.next(); };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Wrap an array literal, fixed array, or slice view as a lazy sequence.
std::Lazy<T> to_lazy<T>(T[] values) => lazy_from<T, T[]>(values);

/// Wrap a fixed array as a lazy sequence.
std::Lazy<T> to_lazy<T, const int N>(T[N] values) =>
    lazy_from<T, T[N]>(values);

/// Wrap a `std::Array` as a lazy sequence.
std::Lazy<T> to_lazy<T, const int N>(std::Array<T, N> values) =>
    lazy_from<T, std::Array<T, N>>(values);

/// Wrap a `std::List` as a lazy sequence.
std::Lazy<T> to_lazy<T>(std::List<T> values) =>
    lazy_from<T, std::List<T>>(values);

/// Wrap a `std::Set` as a lazy sequence.
std::Lazy<T> to_lazy<T>(std::Set<T> values) =>
    lazy_from<T, std::Set<T>>(values);

/// Wrap a `std::Stack` as a lazy sequence.
std::Lazy<T> to_lazy<T>(std::Stack<T> values) =>
    lazy_from<T, std::Stack<T>>(values);

/// Wrap a `std::Queue` as a lazy sequence.
std::Lazy<T> to_lazy<T>(std::Queue<T> values) =>
    lazy_from<T, std::Queue<T>>(values);

/// Iterate the Unicode code points of a string lazily.
std::Lazy<char> to_lazy(std::string value) =>
    lazy_from<char, std::string>(value);

/// A lazy sequence is already lazy.
std::Lazy<T> to_lazy<T>(std::Lazy<T> source) => source;

/// Wrap a half-open `std::range` as a lazy sequence of integers.
std::Lazy<int> to_lazy(std::range r) => range(r.start, r.end, 1);

/// Iterate the entries of a hashmap as `(key, value)` pairs.
std::Lazy<std::Pair<Key, Value>> to_lazy<Key, Value>(Value[Key] values) =>
    lazy_from<std::Pair<Key, Value>, Value[Key]>(values);

/// Lazily project the keys of a hashmap.
std::Lazy<Key> to_lazy_keys<Key, Value>(Value[Key] values) {
    auto entries = to_lazy<Key, Value>(values);
    bool (*)() has = { -> entries.has_next(); };
    Key (*)() nxt = {
        -> std::Pair<Key, Value> entry = entries.next();
        return entry.first;
    };
    return std::Lazy<Key>{more: has, advance: nxt};
}

/// Lazily project the values of a hashmap.
std::Lazy<Value> to_lazy_values<Key, Value>(Value[Key] values) {
    auto entries = to_lazy<Key, Value>(values);
    bool (*)() has = { -> entries.has_next(); };
    Value (*)() nxt = {
        -> std::Pair<Key, Value> entry = entries.next();
        return entry.second;
    };
    return std::Lazy<Value>{more: has, advance: nxt};
}

/// Half-open integer range: `range(end)` yields `0 .. end - 1`.
std::Lazy<int> range(int end) => range(0, end, 1);

/// Half-open integer range: `range(start, end)` yields `start .. end - 1`.
std::Lazy<int> range(int start, int end) => range(start, end, 1);

/// Half-open integer range with an explicit step.
std::Lazy<int> range(int start, int end, int step) {
    if (step == 0) {
        panic("range step must not be zero");
    }
    int current = start;
    bool (*)() has = {
        -> if (step > 0) {
            return current < end;
        }
        return current > end;
    };
    int (*)() nxt = {
        -> int value = current;
        current += step;
        return value;
    };
    return std::Lazy<int>{more: has, advance: nxt};
}

/// Repeat `value` exactly `count` times.
std::Lazy<T> repeat<T>(T value, int count) {
    int remaining = count;
    bool (*)() has = { -> remaining > 0; };
    T (*)() nxt = {
        -> remaining -= 1;
        return value;
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// A single-element lazy sequence.
std::Lazy<T> single<T>(T value) => repeat<T>(value, 1);
