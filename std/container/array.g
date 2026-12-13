import std.prelude;
import std.index;
import std.panic;
import std.iter;

/// A fixed-size, indexed container.
///
/// `Array<T, N>` stores exactly `N` elements in a fixed-size backing array.
/// Use `new()` to create a zero-initialized array, then `set` and `get` to
/// write and read elements.
struct std::Array<T, const int N> {
    /// Backing storage for the array.
    T[N] items;
}

/// Create a zero-initialized array with `N` elements.
std::Array<T, N> std::Array<T, N>::new() => std::Array<T, N>{};

/// Create an iterator over the array elements.
std::Iterator<T> iter<T, const int N>(const std::Array<T, N>* self) =>
    std::Iterator<T>{values: self.items[0..], index: 0};

/// Return the number of elements in the array.
int length<T, const int N>(const std::Array<T, N>* self) =>
    self.items.length;

/// Return the number of elements in the array.
int size<T, const int N>(const std::Array<T, N>* self) =>
    length(self);

/// Report whether the array has zero elements.
bool is_empty<T, const int N>(const std::Array<T, N>* self) =>
    length(self) == 0;

/// Return the element at `index`.
///
/// Panics when `index` is outside `[0, length)`.
T get<T, const int N>(const std::Array<T, N>* self, int index) {
    if (index < 0 || index >= length(self)) {
        panic("Array index out of bounds");
    }
    return self.items[index];
}

/// Store `value` at `index`.
///
/// Panics when `index` is outside `[0, length)`.
void set<T, const int N>(std::Array<T, N>* self, int index, T value) {
    if (index < 0 || index >= length(self)) {
        panic("Array index out of bounds");
    }
    self.items[index] = value;
}
