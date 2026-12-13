import std.prelude;
import std.iter;
import std.option;
import std.panic;
import std.container.array;
import std.container.list;
import std.container.pair;
import std.container.set;
import std.container.stack;
import std.container.queue;

/// Namespace marker for the lazy sequence module.
struct std::sequence {} // Module struct

/// A single-pass, pull-based lazy sequence. Values are produced only when a
/// terminal operation (`to_list`, `fold`, `count`, `for_each`, ...) or the
/// iterator protocol consumes them.
///
/// Copies of a `std::Lazy<T>` share progression state: the callback fields point at
/// the same underlying state, so consuming one copy advances all of them.
struct std::Lazy<T> {
    /// Supplies the next stage of the pipeline. `true` means `advance` holds a
    /// value; `false` means the sequence is exhausted.
    bool (*)() more;
    /// Produces the next value. Callers should only invoke this after `more`
    /// returned `true`.
    T (*)() advance;
}

/// Iterator protocol: reports whether another value is available.
bool has_next<T>(const std::Lazy<T>* self) => self.more();

/// Iterator protocol: produces the next value.
T next<T>(std::Lazy<T>* self) => self.advance();

/// Wrap any iterable - a type that defines `iter()` and whose iterator defines
/// `has_next()`/`next()` - as a lazy sequence.
///
/// `T` is the element type and `I` is the iterable type:
/// `lazy_from<int, MyIterable>(value)`.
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

/// Wrap an array literal, fixed array, or slice as a lazy sequence.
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

/// Lazily transform every element.
///
/// `values.map({ int value -> value * 2; })`
std::Lazy<U> map<T, U>(std::Lazy<T> source, U (*fn)(T)) {
    bool (*)() has = { -> source.has_next(); };
    U (*)() nxt = { -> fn(source.next()); };
    return std::Lazy<U>{more: has, advance: nxt};
}

/// Lazily transform every element using its index.
std::Lazy<U> map_indexed<T, U>(std::Lazy<T> source, U (*fn)(int, T)) {
    int index = 0;
    bool (*)() has = { -> source.has_next(); };
    U (*)() nxt = {
        -> int current = index;
        index += 1;
        return fn(current, source.next());
    };
    return std::Lazy<U>{more: has, advance: nxt};
}

/// Lazily keep the elements accepted by `keep`.
std::Lazy<T> filter<T>(std::Lazy<T> source, bool (*keep)(T)) {
    bool buffered = false;
    T held;
    bool (*)() has = {
        -> if (buffered) {
            return true;
        }
        while (source.has_next()) {
            T value = source.next();
            if (keep(value)) {
                held = value;
                buffered = true;
                return true;
            }
        }
        return false;
    };
    T (*)() nxt = {
        -> if (!buffered && !has()) {
            panic("next called on an exhausted lazy sequence");
        }
        buffered = false;
        return held;
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily keep the first `count` elements.
std::Lazy<T> take<T>(std::Lazy<T> source, int count) {
    int remaining = count;
    bool (*)() has = { -> remaining > 0 && source.has_next(); };
    T (*)() nxt = {
        -> remaining -= 1;
        return source.next();
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily keep the first `count` elements and alias for `take`.
std::Lazy<T> limit<T>(std::Lazy<T> source, int count) => take<T>(source, count);

/// Lazily discard the first `count` elements.
std::Lazy<T> skip<T>(std::Lazy<T> source, int count) {
    bool prepared = false;
    bool (*)() has = {
        -> if (!prepared) {
            prepared = true;
            int remaining = count;
            while (remaining > 0 && source.has_next()) {
                source.next();
                remaining -= 1;
            }
        }
        return source.has_next();
    };
    T (*)() nxt = {
        -> if (!prepared) {
            has();
        }
        return source.next();
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily discard the first `count` elements and alias for `skip`.
std::Lazy<T> drop<T>(std::Lazy<T> source, int count) => skip<T>(source, count);

/// Lazily keep elements while `predicate` is true.
std::Lazy<T> take_while<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    bool buffered = false;
    bool finished = false;
    T held;
    bool (*)() has = {
        -> if (finished) {
            return false;
        }
        if (buffered) {
            return true;
        }
        if (!source.has_next()) {
            finished = true;
            return false;
        }
        T value = source.next();
        if (!predicate(value)) {
            finished = true;
            return false;
        }
        held = value;
        buffered = true;
        return true;
    };
    T (*)() nxt = {
        -> if (!buffered && !has()) {
            panic("next called on an exhausted lazy sequence");
        }
        buffered = false;
        return held;
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily discard elements while `predicate` is true, then keep the rest.
std::Lazy<T> skip_while<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    bool skipping = true;
    bool buffered = false;
    T held;
    bool (*)() has = {
        -> if (!skipping) {
            return source.has_next();
        }
        if (buffered) {
            return true;
        }
        while (source.has_next()) {
            T value = source.next();
            if (!predicate(value)) {
                held = value;
                buffered = true;
                skipping = false;
                return true;
            }
        }
        skipping = false;
        return false;
    };
    T (*)() nxt = {
        -> if (!buffered && !has()) {
            panic("next called on an exhausted lazy sequence");
        }
        if (buffered) {
            buffered = false;
            return held;
        }
        return source.next();
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily discard elements while `predicate` is true and alias for `skip_while`.
std::Lazy<T> drop_while<T>(std::Lazy<T> source, bool (*predicate)(T)) =>
    skip_while<T>(source, predicate);

/// Lazily take every `step`th element, starting with the first one.
std::Lazy<T> step_by<T>(std::Lazy<T> source, int step) {
    if (step < 1) {
        panic("step_by requires a positive step");
    }
    bool started = false;
    bool ready = false;
    bool (*)() has = {
        -> if (!started) {
            ready = source.has_next();
            return ready;
        }
        if (ready) {
            return true;
        }
        int remaining = step - 1;
        while (remaining > 0 && source.has_next()) {
            source.next();
            remaining -= 1;
        }
        ready = source.has_next();
        return ready;
    };
    T (*)() nxt = {
        -> if (!ready && !has()) {
            panic("next called on an exhausted lazy sequence");
        }
        started = true;
        ready = false;
        return source.next();
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily take every `step`th element and alias for `step_by`.
std::Lazy<T> stride<T>(std::Lazy<T> source, int step) => step_by<T>(source, step);

/// Lazily call `fn` for each consumed value and yield the value unchanged.
std::Lazy<T> inspect<T>(std::Lazy<T> source, void (*fn)(T)) {
    bool (*)() has = { -> source.has_next(); };
    T (*)() nxt = {
        -> T value = source.next();
        fn(value);
        return value;
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily map each element to a lazy sequence and yield their concatenation.
std::Lazy<U> flat_map<T, U>(std::Lazy<T> source, std::Lazy<U> (*fn)(T)) {
    std::Lazy<U> current;
    bool active = false;
    bool (*)() has = {
        -> while (!active || !current.has_next()) {
            if (!source.has_next()) {
                active = false;
                return false;
            }
            current = fn(source.next());
            active = true;
        }
        return true;
    };
    U (*)() nxt = {
        -> if (!has()) {
            panic("next called on an exhausted lazy sequence");
        }
        return current.next();
    };
    return std::Lazy<U>{more: has, advance: nxt};
}

/// Lazily concatenate two lazy sequences.
std::Lazy<T> chain<T>(std::Lazy<T> first, std::Lazy<T> second) {
    bool first_active = true;
    bool (*)() has = {
        -> if (first_active) {
            if (first.has_next()) {
                return true;
            }
            first_active = false;
        }
        return second.has_next();
    };
    T (*)() nxt = {
        -> if (!first_active) {
            return second.next();
        }
        if (first.has_next()) {
            return first.next();
        }
        first_active = false;
        return second.next();
    };
    return std::Lazy<T>{more: has, advance: nxt};
}

/// Lazily concatenate two lazy sequences and alias for `chain`.
std::Lazy<T> concat<T>(std::Lazy<T> first, std::Lazy<T> second) => chain<T>(first, second);

/// Lazily pair each element with a zero-based index.
std::Lazy<std::Pair<int, T>> enumerate<T>(std::Lazy<T> source) {
    int index = 0;
    bool (*)() has = { -> source.has_next(); };
    std::Pair<int, T> (*)() nxt = {
        -> T value = source.next();
        int current = index;
        index += 1;
        return std::Pair<int, T>{first: current, second: value};
    };
    return std::Lazy<std::Pair<int, T>>{more: has, advance: nxt};
}

/// Lazily combine two sequences into pairs. Iteration stops at the shorter
/// sequence.
std::Lazy<std::Pair<A, B>> zip<A, B>(std::Lazy<A> left, std::Lazy<B> right) {
    bool (*)() has = { -> left.has_next() && right.has_next(); };
    std::Pair<A, B> (*)() nxt = {
        -> A a = left.next();
        B b = right.next();
        return std::Pair<A, B>{first: a, second: b};
    };
    return std::Lazy<std::Pair<A, B>>{more: has, advance: nxt};
}

/// Lazily combine two sequences with a function. Iteration stops at the
/// shorter sequence.
std::Lazy<U> zip_with<A, B, U>(std::Lazy<A> left, std::Lazy<B> right,
                          U (*fn)(A, B)) {
    bool (*)() has = { -> left.has_next() && right.has_next(); };
    U (*)() nxt = {
        -> A a = left.next();
        B b = right.next();
        return fn(a, b);
    };
    return std::Lazy<U>{more: has, advance: nxt};
}

/// Lazily accumulate values, yielding each intermediate accumulator.
std::Lazy<U> scan<T, U>(std::Lazy<T> source, U initial, U (*fn)(U, T)) {
    U accumulator = initial;
    bool (*)() has = { -> source.has_next(); };
    U (*)() nxt = {
        -> accumulator = fn(accumulator, source.next());
        return accumulator;
    };
    return std::Lazy<U>{more: has, advance: nxt};
}

/// Consume the sequence and call `fn` for every element.
void for_each<T>(std::Lazy<T> source, void (*fn)(T)) {
    for (T value : source) {
        fn(value);
    }
}

/// Consume the sequence and return its element count.
int count<T>(std::Lazy<T> source) {
    int total = 0;
    for (T value : source) {
        total += 1;
    }
    return total;
}

/// Consume the sequence and count the elements accepted by `predicate`.
int count_if<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    int total = 0;
    for (T value : source) {
        if (predicate(value)) {
            total += 1;
        }
    }
    return total;
}

/// Consume the sequence until `predicate` is true.
bool any<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    for (T value : source) {
        if (predicate(value)) {
            return true;
        }
    }
    return false;
}

/// Consume the sequence and report whether every element satisfies
/// `predicate`.
bool all<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    for (T value : source) {
        if (!predicate(value)) {
            return false;
        }
    }
    return true;
}

/// Consume the sequence and report whether no element satisfies `predicate`.
bool none<T>(std::Lazy<T> source, bool (*predicate)(T)) =>
    !any<T>(source, predicate);

/// Consume the sequence and report whether it contains `value`.
bool contains<T>(std::Lazy<T> source, T value) {
    for (T element : source) {
        if (element == value) {
            return true;
        }
    }
    return false;
}

/// Consume the sequence and find the first element accepted by `predicate`.
std::Option<T> find<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    for (T value : source) {
        if (predicate(value)) {
            return some(value);
        }
    }
    return none<T>();
}

/// Consume the sequence and report the index of the first element accepted by
/// `predicate`, or -1 when no element matches.
int position<T>(std::Lazy<T> source, bool (*predicate)(T)) {
    int index = 0;
    for (T value : source) {
        if (predicate(value)) {
            return index;
        }
        index += 1;
    }
    return -1;
}

/// Consume the sequence with an initial accumulator.
U fold<T, U>(std::Lazy<T> source, U initial, U (*fn)(U, T)) {
    U result = initial;
    for (T value : source) {
        result = fn(result, value);
    }
    return result;
}

/// Consume the sequence using its first element as the initial accumulator.
/// Panics when the sequence is empty.
T reduce<T>(std::Lazy<T> source, T (*fn)(T, T)) {
    if (!source.has_next()) {
        panic("reduce called on an empty lazy sequence");
    }
    T result = source.next();
    for (T value : source) {
        result = fn(result, value);
    }
    return result;
}

/// Consume the sequence using its first element as the initial accumulator and
/// return `none<T>()` when the sequence is empty.
std::Option<T> try_reduce<T>(std::Lazy<T> source, T (*fn)(T, T)) {
    if (!source.has_next()) {
        return none<T>();
    }
    T result = source.next();
    for (T value : source) {
        result = fn(result, value);
    }
    return some(result);
}

/// Consume the sequence and return the first element, if any.
std::Option<T> first<T>(std::Lazy<T> source) {
    if (source.has_next()) {
        return some(source.next());
    }
    return none<T>();
}

/// Consume the sequence and return the last element, if any.
std::Option<T> last<T>(std::Lazy<T> source) {
    if (!source.has_next()) {
        return none<T>();
    }
    T value = source.next();
    while (source.has_next()) {
        value = source.next();
    }
    return some(value);
}

/// Consume the sequence and return the element at `index`, if any.
std::Option<T> nth<T>(std::Lazy<T> source, int index) {
    if (index < 0) {
        return none<T>();
    }
    int remaining = index;
    while (remaining > 0 && source.has_next()) {
        source.next();
        remaining -= 1;
    }
    if (source.has_next()) {
        return some(source.next());
    }
    return none<T>();
}

/// Consume the sequence and return its first element, or `fallback` when it is
/// empty.
T first_or<T>(std::Lazy<T> source, T fallback) {
    if (source.has_next()) {
        return source.next();
    }
    return fallback;
}

/// Consume the sequence and return its last element, or `fallback` when it is
/// empty.
T last_or<T>(std::Lazy<T> source, T fallback) {
    if (!source.has_next()) {
        return fallback;
    }
    T value = source.next();
    while (source.has_next()) {
        value = source.next();
    }
    return value;
}

/// Consume the sequence and return the element at `index`, or `fallback`.
T nth_or<T>(std::Lazy<T> source, int index, T fallback) {
    std::Option<T> value = nth<T>(source, index);
    return unwrap_or(value, fallback);
}

/// Consume the sequence and sum its elements. Only defined for numeric `T`.
T sum<T>(std::Lazy<T> source) {
    T total = 0;
    for (T value : source) {
        total += value;
    }
    return total;
}

/// Consume the sequence and sum its elements starting from `initial`.
T sum<T>(std::Lazy<T> source, T initial) {
    T total = initial;
    for (T value : source) {
        total += value;
    }
    return total;
}

/// Consume the sequence and multiply its elements. Only defined for numeric
/// `T`.
T product<T>(std::Lazy<T> source) {
    T total = 1;
    for (T value : source) {
        total *= value;
    }
    return total;
}

/// Consume the sequence and return its smallest element. Panics when empty.
T min<T>(std::Lazy<T> source) {
    if (!source.has_next()) {
        panic("min called on an empty lazy sequence");
    }
    T result = source.next();
    for (T value : source) {
        if (value < result) {
            result = value;
        }
    }
    return result;
}

/// Consume the sequence and return its largest element. Panics when empty.
T max<T>(std::Lazy<T> source) {
    if (!source.has_next()) {
        panic("max called on an empty lazy sequence");
    }
    T result = source.next();
    for (T value : source) {
        if (value > result) {
            result = value;
        }
    }
    return result;
}

/// Consume the sequence into a newly allocated slice.
T[] to_array<T>(std::Lazy<T> source) {
    T[] values = [];
    for (T value : source) {
        values = __go_append(values, value);
    }
    return values;
}

/// Consume the sequence into a new `std::List`.
std::List<T> to_list<T>(std::Lazy<T> source) {
    std::List<T> values = std::List<T>::new();
    for (T value : source) {
        values.push_back(value);
    }
    return values;
}

/// Consume the sequence into a new `std::List` and alias for `to_list`.
std::List<T> collect<T>(std::Lazy<T> source) => to_list<T>(source);
