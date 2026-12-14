import std.prelude;
import std.option;
import std.panic;
import std.container.list;
import std.algo.lazy.core;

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

/// Consume the sequence and report whether every element satisfies `predicate`.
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

/// Consume the sequence and report the index of the first element accepted by `predicate`, or -1.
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

/// Consume the sequence using its first element as the initial accumulator. Panics when empty.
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

/// Consume the sequence using its first element as the initial accumulator, or `None` when empty.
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

/// Consume the sequence and return its first element, or `fallback` when empty.
T first_or<T>(std::Lazy<T> source, T fallback) {
    if (source.has_next()) {
        return source.next();
    }
    return fallback;
}

/// Consume the sequence and return its last element, or `fallback` when empty.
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

/// Consume the sequence and multiply its elements. Only defined for numeric `T`.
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

/// Consume the sequence into a new `std::List`.
std::List<T> to_list<T>(std::Lazy<T> source) {
    std::List<T> values = std::List<T>::new();
    for (T value : source) {
        values.push_back(value);
    }
    return values;
}

/// Alias for `to_list`.
std::List<T> collect<T>(std::Lazy<T> source) => to_list<T>(source);

/// Consume the sequence into a slice view backed by a new `std::List`.
T[] to_array<T>(std::Lazy<T> source) => to_list<T>(source).items;
