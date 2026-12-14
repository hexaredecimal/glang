import std.prelude;
import std.option;
import std.result;
import std.iter;
import std.container.list;

/// A double-ended queue (`Deque<T>`) implemented as a growable circular ring buffer.
struct std::Deque<T> {
    std::List<T> buf;
    int head;
    int count;
}

/// Create an empty deque.
std::Deque<T> std::Deque<T>::new() =>
    std::Deque<T>{buf: std::List<T>::new(), head: 0, count: 0};

/// Return the number of elements in the deque.
int size<T>(const std::Deque<T>* self) =>
    self.count;

/// Return the number of elements in the deque.
int length<T>(const std::Deque<T>* self) =>
    self.count;

/// Report whether the deque contains zero elements.
bool is_empty<T>(const std::Deque<T>* self) =>
    self.count == 0;

void grow_deque<T>(std::Deque<T>* self) {
    int old_cap = self.buf.items.length;
    int new_cap = 8;
    if (old_cap > 0) {
        new_cap = old_cap * 2;
    }
    std::List<T> next_buf = std::List<T>::new();
    for (int i = 0; i < self.count; i += 1) {
        int idx = (self.head + i) % old_cap;
        push_back(&next_buf, self.buf.items[idx]);
    }
    T zero;
    for (int i = self.count; i < new_cap; i += 1) {
        push_back(&next_buf, zero);
    }
    self.buf = next_buf;
    self.head = 0;
}

/// Append `value` to the back of the deque.
void push_back<T>(std::Deque<T>* self, T value) {
    if (self.count == self.buf.items.length) {
        grow_deque(self);
    }
    int tail = (self.head + self.count) % self.buf.items.length;
    self.buf.items[tail] = value;
    self.count += 1;
}

/// Prepend `value` to the front of the deque.
void push_front<T>(std::Deque<T>* self, T value) {
    if (self.count == self.buf.items.length) {
        grow_deque(self);
    }
    int cap = self.buf.items.length;
    self.head = (self.head - 1 + cap) % cap;
    self.buf.items[self.head] = value;
    self.count += 1;
}

/// Remove and return the front element, or `None` when empty.
std::Option<T> pop_front<T>(std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    T val = self.buf.items[self.head];
    T zero;
    self.buf.items[self.head] = zero;
    self.head = (self.head + 1) % self.buf.items.length;
    self.count -= 1;
    return some(val);
}

/// Remove and return the back element, or `None` when empty.
std::Option<T> pop_back<T>(std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    int tail = (self.head + self.count - 1) % self.buf.items.length;
    T val = self.buf.items[tail];
    T zero;
    self.buf.items[tail] = zero;
    self.count -= 1;
    return some(val);
}

/// Return the front element without removing it, or `None` when empty.
std::Option<T> front<T>(const std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    return some(self.buf.items[self.head]);
}

/// Return the back element without removing it, or `None` when empty.
std::Option<T> back<T>(const std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    int tail = (self.head + self.count - 1) % self.buf.items.length;
    return some(self.buf.items[tail]);
}

/// Return the element at logical `index`, or `None` when out of bounds.
std::Option<T> get_opt<T>(const std::Deque<T>* self, int index) {
    if (index < 0 || index >= self.count) {
        return none<T>();
    }
    return some(self.buf.items[(self.head + index) % self.buf.items.length]);
}

/// Return the element at logical `index`, or `Err` when out of bounds.
std::Result<T> try_get<T>(const std::Deque<T>* self, int index) {
    if (index < 0 || index >= self.count) {
        return err<T>("Deque index out of bounds");
    }
    return ok(self.buf.items[(self.head + index) % self.buf.items.length]);
}

/// Return a slice copy of the elements from front to back.
T[] to_slice<T>(const std::Deque<T>* self) {
    std::List<T> out = std::List<T>::new();
    if (self.count == 0) {
        return as_slice(&out);
    }
    int cap = self.buf.items.length;
    for (int i = 0; i < self.count; i += 1) {
        push_back(&out, self.buf.items[(self.head + i) % cap]);
    }
    return as_slice(&out);
}

/// Create a forward iterator over the deque from front to back.
std::Iterator<T> iter<T>(const std::Deque<T>* self) =>
    iter(to_slice(self));

/// Remove all elements from the deque.
void clear<T>(std::Deque<T>* self) {
    clear(&self.buf);
    self.head = 0;
    self.count = 0;
}
