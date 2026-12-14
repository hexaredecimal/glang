import std.prelude;
import std.panic;
import std.container.pair;
import std.algo.lazy.core;

/// Lazily transform every element.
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

/// Alias for `take`.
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

/// Alias for `skip`.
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

/// Alias for `skip_while`.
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

/// Alias for `step_by`.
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

/// Alias for `chain`.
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

/// Lazily combine two sequences into pairs. Iteration stops at the shorter sequence.
std::Lazy<std::Pair<A, B>> zip<A, B>(std::Lazy<A> left, std::Lazy<B> right) {
    bool (*)() has = { -> left.has_next() && right.has_next(); };
    std::Pair<A, B> (*)() nxt = {
        -> A a = left.next();
        B b = right.next();
        return std::Pair<A, B>{first: a, second: b};
    };
    return std::Lazy<std::Pair<A, B>>{more: has, advance: nxt};
}

/// Lazily combine two sequences with a function. Iteration stops at the shorter sequence.
std::Lazy<U> zip_with<A, B, U>(std::Lazy<A> left, std::Lazy<B> right, U (*fn)(A, B)) {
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
