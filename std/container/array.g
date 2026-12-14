import std.prelude;
import std.index;
import std.panic;
import std.option;
import std.result;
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

/// Return the element at `index`, or `None` when out of bounds.
std::Option<T> get_opt<T, const int N>(const std::Array<T, N>* self, int index) {
    if (index < 0 || index >= length(self)) {
        return none<T>();
    }
    return some(self.items[index]);
}

/// Return the element at `index`, or `Err` when out of bounds.
std::Result<T> try_get<T, const int N>(const std::Array<T, N>* self, int index) {
    if (index < 0 || index >= length(self)) {
        return err<T>("Array index out of bounds");
    }
    return ok(self.items[index]);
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

/// Store `value` at `index`, returning `Err` when out of bounds.
std::Result<bool> try_set<T, const int N>(std::Array<T, N>* self, int index, T value) {
    if (index < 0 || index >= length(self)) {
        return err<bool>("Array index out of bounds");
    }
    self.items[index] = value;
    return ok(true);
}

/// Return the first element, or `None` when `N == 0`.
std::Option<T> first<T, const int N>(const std::Array<T, N>* self) {
    if (length(self) == 0) {
        return none<T>();
    }
    return some(self.items[0]);
}

/// Return the last element, or `None` when `N == 0`.
std::Option<T> last<T, const int N>(const std::Array<T, N>* self) {
    int n = length(self);
    if (n == 0) {
        return none<T>();
    }
    return some(self.items[n - 1]);
}

/// Fill every slot in the array with `value`.
void fill<T, const int N>(std::Array<T, N>* self, T value) {
    for (int i = 0; i < length(self); i += 1) {
        self.items[i] = value;
    }
}

/// Return the index of the first element equal to `target`, or `None`.
std::Option<int> index_of<T, const int N>(const std::Array<T, N>* self, T target) {
    for (int i = 0; i < length(self); i += 1) {
        if (__go_equal(self.items[i], target)) {
            return some(i);
        }
    }
    return none<int>();
}

/// Report whether the array contains an element equal to `target`.
bool contains<T, const int N>(const std::Array<T, N>* self, T target) =>
    is_some(index_of(self, target));

/// Return a slice view over all elements of the array.
T[] as_slice<T, const int N>(const std::Array<T, N>* self) =>
    self.items[0..];
