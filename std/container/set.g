import std.prelude;
import std.container.list;
import std.panic;
import std.iter;

/// A collection of unique values.
///
/// `Set<T>` keeps insertion order internally but exposes only membership and
/// iteration. Adding an existing value leaves the set unchanged.
struct std::Set<T> {
    /// Backing storage for the set elements.
    std::List<T> items;
}

/// Create an empty set.
std::Set<T> std::Set<T>::new() => std::Set<T>{};

/// Create a forward iterator over the set elements in insertion order.
std::Iterator<T> iter(const std::Set<T>* self) =>
    iter(&self.items);

/// Return the number of elements in the set.
int length(const std::Set<T>* self) =>
    size(&self.items);

/// Return the number of elements in the set.
int size(const std::Set<T>* self) =>
    length(self);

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
