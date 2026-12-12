import std.prelude;
import std.index;
import std.panic;
import std.iter;

struct std::Array<T, const int N> {
    T[N] items;
}

std::Array<T, N> std::Array<T, N>::new() => std::Array<T, N>{};

std::Iterator<T> iter<T, const int N>(const std::Array<T, N>* self) =>
    std::Iterator<T>{values: self.items[0..], index: 0};

int length<T, const int N>(const std::Array<T, N>* self) =>
    self.items.length;

int size<T, const int N>(const std::Array<T, N>* self) =>
    length(self);

bool is_empty<T, const int N>(const std::Array<T, N>* self) =>
    length(self) == 0;

T get<T, const int N>(const std::Array<T, N>* self, int index) {
    if (index < 0 || index >= length(self)) {
        panic("Array index out of bounds");
    }
    return self.items[index];
}

void set<T, const int N>(std::Array<T, N>* self, int index, T value) {
    if (index < 0 || index >= length(self)) {
        panic("Array index out of bounds");
    }
    self.items[index] = value;
}
