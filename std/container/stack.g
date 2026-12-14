import std.container.list;
import std.option;
import std.iter;

/// A last-in, first-out (LIFO) stack.
///
/// Elements are pushed onto the top and popped from the top. Use `new()` to
/// create an empty stack.
struct std::Stack<T> {
    /// Backing storage for the stack elements.
    std::List<T> items;
}

/// Create an empty stack.
std::Stack<T> std::Stack<T>::new() => std::Stack<T>{};

/// Create a forward iterator over the stack from bottom to top.
std::Iterator<T> iter(const std::Stack<T>* self) =>
    iter(&self.items);

/// Return the number of elements in the stack.
int size(const std::Stack<T>* self) =>
    size(&self.items);

/// Return the number of elements in the stack.
int length(const std::Stack<T>* self) =>
    size(&self.items);

/// Report whether the stack has zero elements.
bool is_empty(const std::Stack<T>* self) =>
    is_empty(&self.items);

/// Push `value` onto the top of the stack.
void push(std::Stack<T>* self, T value) {
    push(&self.items, value);
}

/// Remove and return the top element, if any.
///
/// Returns `None` when the stack is empty.
std::Option<T> pop(std::Stack<T>* self) =>
    pop(&self.items);

/// Return the top element without removing it, if any.
///
/// Returns `None` when the stack is empty.
std::Option<T> top(const std::Stack<T>* self) {
    if (is_empty(&self.items)) {
        return none<T>();
    }
    return some(get(&self.items, size(&self.items) - 1));
}

/// Alias for `top`.
std::Option<T> peek(const std::Stack<T>* self) =>
    top(self);

/// Return a copy of the stack contents from bottom to top.
T[] to_slice(const std::Stack<T>* self) =>
    to_slice(&self.items);

/// Remove all elements from the stack.
void clear(std::Stack<T>* self) {
    clear(&self.items);
}
