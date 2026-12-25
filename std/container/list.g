import std.prelude;
import std.low;
import std.index;
import std.panic;
import std.option;
import std.result;
import std.iter;
/// A growable, indexed sequence.
///
/// `List<T>` owns dynamic storage and supports appending, indexed access, and
/// removing elements safely via `Option<T>` and `Result<T>`.
/// Use `as_slice` to borrow a read/write slice view into its elements.
struct std::List<T> {
    /// Backing storage for the list elements.
    T[] items;
}

/// Create an empty list.
std::List<T> std::List<T>::new() => std::List<T>{};

/// Create a list copied from slice view `values`.
std::List<T> std::List<T>::from_slice(T[] values) {
    std::List<T> copied = std::List<T>::new();
    extend(&copied, values);
    return copied;
}

/// Return a slice view into the list's elements.
T[] as_slice(const std::List<T>* self) => self.items;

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
    std::asm("self.items = append(self.items, value)");
}

/// Append all elements from slice view `values` to the end of the list.
void extend(std::List<T>* self, T[] values) {
    std::asm("self.items = append(self.items, values...)");
}

/// Append all elements from `other` to the end of the list.
void extend_list(std::List<T>* self, const std::List<T>* other) {
    extend(self, other.items);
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

/// Return the element at `index`, or `None` when out of bounds.
std::Option<T> get_opt(const std::List<T>* self, int index) {
    if (index < 0 || index >= length(self)) {
        return none<T>();
    }
    return some(self.items[index]);
}

/// Return the element at `index`, or `Err` when out of bounds.
std::Result<T> try_get(const std::List<T>* self, int index) {
    if (index < 0 || index >= length(self)) {
        return err<T>("List index out of bounds");
    }
    return ok(self.items[index]);
}

/// Replace the element at `index` with `value`.
///
/// Panics when `index` is outside `[0, length)`.
void set(std::List<T>* self, int index, T value) {
    if (index < 0 || index >= length(self)) {
        panic("List index out of bounds");
    }
    self.items[index] = value;
}

/// Replace the element at `index` with `value`, returning `Err` when out of bounds.
std::Result<bool> try_set(std::List<T>* self, int index, T value) {
    if (index < 0 || index >= length(self)) {
        return err<bool>("List index out of bounds");
    }
    self.items[index] = value;
    return ok(true);
}

/// Return the first element, or `None` when empty.
std::Option<T> first(const std::List<T>* self) {
    if (is_empty(self)) {
        return none<T>();
    }
    return some(self.items[0]);
}

/// Return the last element, or `None` when empty.
std::Option<T> last(const std::List<T>* self) {
    int n = length(self);
    if (n == 0) {
        return none<T>();
    }
    return some(self.items[n - 1]);
}

/// Insert `value` at `index`, shifting subsequent elements right.
std::Result<bool> insert(std::List<T>* self, int index, T value) {
    int n = length(self);
    if (index < 0 || index > n) {
        return err<bool>("List insert index out of bounds");
    }
    std::List<T> updated = std::List<T>::new();
    for (int i = 0; i < index; i += 1) {
        push_back(&updated, self.items[i]);
    }
    push_back(&updated, value);
    for (int i = index; i < n; i += 1) {
        push_back(&updated, self.items[i]);
    }
    self.items = updated.items;
    return ok(true);
}

/// Remove and return the element at `index`, shifting subsequent elements left.
std::Result<T> remove_at(std::List<T>* self, int index) {
    int n = length(self);
    if (index < 0 || index >= n) {
        return err<T>("List remove_at index out of bounds");
    }
    T removed = self.items[index];
    std::List<T> updated = std::List<T>::new();
    for (int i = 0; i < n; i += 1) {
        if (i != index) {
            push_back(&updated, self.items[i]);
        }
    }
    self.items = updated.items;
    return ok(removed);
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

/// Return the index of the first element equal to `target`, or `None`.
std::Option<int> index_of(const std::List<T>* self, T target) {
    int n = length(self);
    for (int i = 0; i < n; i += 1) {
        if (__go_equal(self.items[i], target)) {
            return some(i);
        }
    }
    return none<int>();
}

/// Report whether the list contains an element equal to `target`.
bool contains(const std::List<T>* self, T target) =>
    is_some(index_of(self, target));

/// Reverse the elements of the list in place.
void reverse(std::List<T>* self) {
    int left = 0;
    int right = length(self) - 1;
    while (left < right) {
        T tmp = self.items[left];
        self.items[left] = self.items[right];
        self.items[right] = tmp;
        left += 1;
        right -= 1;
    }
}

/// Return a shallow clone of this list.
std::List<T> clone(const std::List<T>* self) =>
    std::List<T>::from_slice(self.items);

/// Return a copy of the list elements as a slice.
T[] to_slice(const std::List<T>* self) =>
    std::List<T>::from_slice(self.items).items;

/// Shorten the list to at most `n` elements.
void truncate(std::List<T>* self, int n) {
    if (n <= 0) {
        self.items = [];
        return;
    }
    if (n < length(self)) {
        self.items = self.items[0..n];
    }
}

/// Remove all elements from the list.
void clear(std::List<T>* self) {
    self.items = [];
}

/// Read a List element with `values[index]`.
[[index_operator]]
T `[]`<T>(const std::List<T> values, int index) => values.get(index);

/// Read a List element with `values[index]` from a pointer.
[[index_operator]]
T `[]`<T>(const std::List<T>* values, int index) => values.get(index);

/// Assign a List element with `values[index] = value`.
[[index_operator]]
void `[]=`<T>(std::List<T>* values, int index, T value) => values.set(index, value);
