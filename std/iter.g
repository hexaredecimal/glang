import std.prelude;

/// A forward iterator over a fixed slice of values.
///
/// The iterator stores a const view of the values and a current index.
/// `has_next()` reports whether another value is available, and `next()`
/// returns the current value and advances the index.
struct std::Iterator<T> {
    /// Values being iterated. The iterator holds a const view, not a copy.
    const T[] values;

    /// Index of the next value to return.
    int index;
}

/// Create an iterator over a slice.
///
/// The iterator starts at index 0.
std::Iterator<T> iter<T>(T[] values) =>
    std::Iterator<T>{values: values};

/// Create an iterator over a fixed-size array.
///
/// The array is viewed as a slice from its first element.
std::Iterator<T> iter<T, const int N>(T[N] values) =>
    iter(values[0..]);

/// Report whether the iterator has another value.
bool has_next(const std::Iterator<T>* self) =>
    self.index < self.values.length;

/// Return the next value and advance the iterator.
///
/// Callers should check `has_next()` first; when the iterator is exhausted,
/// this indexes past the end of the slice.
T next(std::Iterator<T>* self) {
    T value = self.values[self.index];
    self.index += 1;
    return value;
}

/// A forward iterator over a `std::range`.
struct std::RangeIterator {
    int current;
    int end;
}

/// Create an iterator over a half-open `std::range`.
std::RangeIterator iter(std::range r) =>
    std::RangeIterator{current: r.start, end: r.end};

/// Report whether the range iterator has another integer.
bool has_next(const std::RangeIterator* self) =>
    self.current < self.end;

/// Return the next integer in the range and advance.
int next(std::RangeIterator* self) {
    int value = self.current;
    self.current += 1;
    return value;
}
