import std.prelude;
import std.index;
import std.option;
import std.iter;

/// A growable, indexed sequence.
///
/// `List<T>` wraps a slice and supports appending, indexed access, and
/// removing the last element. Use `new()` to create an empty list.
struct std::List<T> {
    /// Backing storage for the list elements.
    T[] items;
}

/// Create an empty list.
std::List<T> std::List<T>::new() => std::List<T>{};

/// Create a forward iterator over the list elements.
std::Iterator<T> iter(const std::List<T>* self) =>
    iter(self.items);

/// Return the number of elements in the list.
int length(const std::List<T>* self) =>
    __go_slice_len(self.items);

/// Return the number of elements in the list.
int size(const std::List<T>* self) =>
    length(self);

/// Report whether the list has zero elements.
bool is_empty(const std::List<T>* self) =>
    length(self) == 0;

/// Append `value` to the end of the list.
///
/// Alias for `push_back`.
void push(std::List<T>* self, T value) {
    push_back(self, value);
}

/// Append `value` to the end of the list.
void push_back(std::List<T>* self, T value) {
    self.items = __go_append(self.items, value);
}

/// Return the element at `index`.
///
/// Panics when `index` is outside `[0, length)`.
T get(const std::List<T>* self, int index) {
    if (index < 0 || index >= length(self)) {
        panic("List index out of bounds");
    }
    return self.items[index];
}

/// Remove and return the last element, if any.
///
/// Returns `None` when the list is empty.
std::Option<T> pop(std::List<T>* self) {
    int count = length(self);
    if (count == 0) {
        return none<T>();
    }
    T value = self.items[count - 1];
    self.items = self.items[0..(count - 1)];
    return some(value);
}

/// Remove all elements from the list.
void clear(std::List<T>* self) {
    self.items = [];
}
