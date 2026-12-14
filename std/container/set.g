import std.prelude;
import std.container.list;
import std.panic;
import std.iter;

/// A collection of unique values.
///
/// `Set<T>` keeps insertion order internally and provides membership, set
/// algebra, and iteration helpers. Adding an existing value leaves the set
/// unchanged.
struct std::Set<T> {
    /// Backing storage for the set elements.
    std::List<T> items;
}

/// Create an empty set.
std::Set<T> std::Set<T>::new() => std::Set<T>{};

/// Create a set initialized from `values` (deduplicated).
std::Set<T> std::Set<T>::from_slice(T[] values) {
    std::Set<T> s = std::Set<T>::new();
    for (int i = 0; i < values.length; i += 1) {
        add(&s, values[i]);
    }
    return s;
}

/// Create a forward iterator over the set elements in insertion order.
std::Iterator<T> iter(const std::Set<T>* self) =>
    iter(&self.items);

/// Return the number of elements in the set.
int length(const std::Set<T>* self) =>
    size(&self.items);

/// Return the number of elements in the set.
int size(const std::Set<T>* self) =>
    length(self);

/// Report whether the set contains zero elements.
bool is_empty(const std::Set<T>* self) =>
    length(self) == 0;

/// Report whether `value` is in the set.
bool contains(const std::Set<T>* self, T value) {
    int count = size(&self.items);
    for (int i = 0; i < count; i += 1) {
        if (__go_equal(get(&self.items, i), value)) {
            return true;
        }
    }
    return false;
}

/// Insert `value` when it is not already present.
void add(std::Set<T>* self, T value) {
    if (!contains(self, value)) {
        push(&self.items, value);
    }
}

/// Remove `value` from the set if present, returning `true` when removed.
bool remove(std::Set<T>* self, T value) {
    int count = size(&self.items);
    for (int i = 0; i < count; i += 1) {
        if (__go_equal(get(&self.items, i), value)) {
            remove_at(&self.items, i);
            return true;
        }
    }
    return false;
}

/// Remove all elements from the set.
void clear(std::Set<T>* self) {
    clear(&self.items);
}

/// Return a slice containing the set elements in insertion order.
T[] to_slice(const std::Set<T>* self) =>
    to_slice(&self.items);

/// Return a new set containing elements present in either `self` or `other`.
std::Set<T> union_with(const std::Set<T>* self, const std::Set<T>* other) {
    std::Set<T> out = std::Set<T>::from_slice(self.items.items);
    for (int i = 0; i < size(other); i += 1) {
        add(&out, get(&other.items, i));
    }
    return out;
}

/// Return a new set containing elements present in both `self` and `other`.
std::Set<T> intersection_with(const std::Set<T>* self, const std::Set<T>* other) {
    std::Set<T> out = std::Set<T>::new();
    for (int i = 0; i < size(self); i += 1) {
        T val = get(&self.items, i);
        if (contains(other, val)) {
            add(&out, val);
        }
    }
    return out;
}

/// Return a new set containing elements in `self` that are not in `other`.
std::Set<T> difference_with(const std::Set<T>* self, const std::Set<T>* other) {
    std::Set<T> out = std::Set<T>::new();
    for (int i = 0; i < size(self); i += 1) {
        T val = get(&self.items, i);
        if (!contains(other, val)) {
            add(&out, val);
        }
    }
    return out;
}

/// Report whether every element of `self` is also in `other`.
bool is_subset(const std::Set<T>* self, const std::Set<T>* other) {
    for (int i = 0; i < size(self); i += 1) {
        if (!contains(other, get(&self.items, i))) {
            return false;
        }
    }
    return true;
}
