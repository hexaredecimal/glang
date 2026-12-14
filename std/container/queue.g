import std.container.list;
import std.option;
import std.iter;

/// A first-in, first-out (FIFO) queue.
///
/// Elements are enqueued at the back and dequeued from the front. Use
/// `new()` to create an empty queue.
struct std::Queue<T> {
    /// Backing storage for the queue elements.
    std::List<T> items;
}

/// Create an empty queue.
std::Queue<T> std::Queue<T>::new() => std::Queue<T>{};

/// Create a forward iterator over the queue from front to back.
std::Iterator<T> iter(const std::Queue<T>* self) =>
    iter(&self.items);

/// Return the number of elements in the queue.
int size(const std::Queue<T>* self) =>
    size(&self.items);

/// Return the number of elements in the queue.
int length(const std::Queue<T>* self) =>
    size(&self.items);

/// Report whether the queue has zero elements.
bool is_empty(const std::Queue<T>* self) =>
    is_empty(&self.items);

/// Add `value` to the back of the queue.
void enqueue(std::Queue<T>* self, T value) {
    push(&self.items, value);
}

/// Remove and return the front element, if any.
///
/// Returns `None` when the queue is empty.
std::Option<T> dequeue(std::Queue<T>* self) {
    if (is_empty(&self.items)) {
        return none<T>();
    }
    T value = get(&self.items, 0);
    self.items.items = self.items.items[1..];
    return some(value);
}

/// Return the front element without removing it, if any.
///
/// Returns `None` when the queue is empty.
std::Option<T> front(const std::Queue<T>* self) {
    if (is_empty(&self.items)) {
        return none<T>();
    }
    return some(get(&self.items, 0));
}

/// Alias for `front`.
std::Option<T> peek(const std::Queue<T>* self) =>
    front(self);

/// Return the back element without removing it, if any.
std::Option<T> back(const std::Queue<T>* self) =>
    last(&self.items);

/// Return a copy of the queue contents from front to back.
T[] to_slice(const std::Queue<T>* self) =>
    to_slice(&self.items);

/// Remove all elements from the queue.
void clear(std::Queue<T>* self) {
    clear(&self.items);
}
