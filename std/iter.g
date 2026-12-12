import std.prelude;

struct std::Iterator<T> {
    const T[] values;
    int index;
}

std::Iterator<T> iter<T>(T[] values) =>
    std::Iterator<T>{values: values};

std::Iterator<T> iter<T, const int N>(T[N] values) =>
    iter(values[0..]);

bool has_next(const std::Iterator<T>* self) =>
    self.index < self.values.length;

T next(std::Iterator<T>* self) {
    T value = self.values[self.index];
    self.index += 1;
    return value;
}
