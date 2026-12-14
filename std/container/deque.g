import std.prelude;
import std.option;
import std.result;
import std.iter;

/// A double-ended queue (`Deque<T>`) implemented as a growable circular ring buffer.
struct std::Deque<T> {
    T[] buf;
    int head;
    int count;
}

/// Create an empty deque.
std::Deque<T> std::Deque<T>::new() =>
    std::Deque<T>{buf: [], head: 0, count: 0};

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
    int old_cap = self.buf.length;
    int new_cap = 8;
    if (old_cap > 0) {
        new_cap = old_cap * 2;
    }
    T[] next_buf = [];
    for (int i = 0; i < self.count; i += 1) {
        int idx = (self.head + i) % old_cap;
        next_buf = __go_append(next_buf, self.buf[idx]);
    }
    T zero;
    for (int i = self.count; i < new_cap; i += 1) {
        next_buf = __go_append(next_buf, zero);
    }
    self.buf = next_buf;
    self.head = 0;
}

/// Append `value` to the back of the deque.
void push_back<T>(std::Deque<T>* self, T value) {
    if (self.count == self.buf.length) {
        grow_deque(self);
    }
    int tail = (self.head + self.count) % self.buf.length;
    self.buf[tail] = value;
    self.count += 1;
}

/// Prepend `value` to the front of the deque.
void push_front<T>(std::Deque<T>* self, T value) {
    if (self.count == self.buf.length) {
        grow_deque(self);
    }
    int cap = self.buf.length;
    self.head = (self.head - 1 + cap) % cap;
    self.buf[self.head] = value;
    self.count += 1;
}

/// Remove and return the front element, or `None` when empty.
std::Option<T> pop_front<T>(std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    T val = self.buf[self.head];
    T zero;
    self.buf[self.head] = zero;
    self.head = (self.head + 1) % self.buf.length;
    self.count -= 1;
    return some(val);
}

/// Remove and return the back element, or `None` when empty.
std::Option<T> pop_back<T>(std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    int tail = (self.head + self.count - 1) % self.buf.length;
    T val = self.buf[tail];
    T zero;
    self.buf[tail] = zero;
    self.count -= 1;
    return some(val);
}

/// Return the front element without removing it, or `None` when empty.
std::Option<T> front<T>(const std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    return some(self.buf[self.head]);
}

/// Return the back element without removing it, or `None` when empty.
std::Option<T> back<T>(const std::Deque<T>* self) {
    if (self.count == 0) {
        return none<T>();
    }
    int tail = (self.head + self.count - 1) % self.buf.length;
    return some(self.buf[tail]);
}

/// Return the element at logical `index`, or `None` when out of bounds.
std::Option<T> get_opt<T>(const std::Deque<T>* self, int index) {
    if (index < 0 || index >= self.count) {
        return none<T>();
    }
    return some(self.buf[(self.head + index) % self.buf.length]);
}

/// Return the element at logical `index`, or `Err` when out of bounds.
std::Result<T> try_get<T>(const std::Deque<T>* self, int index) {
    if (index < 0 || index >= self.count) {
        return err<T>("Deque index out of bounds");
    }
    return ok(self.buf[(self.head + index) % self.buf.length]);
}

/// Return a slice copy of the elements from front to back.
T[] to_slice<T>(const std::Deque<T>* self) {
    T[] out = [];
    if (self.count == 0) {
        return out;
    }
    int cap = self.buf.length;
    for (int i = 0; i < self.count; i += 1) {
        out = __go_append(out, self.buf[(self.head + i) % cap]);
    }
    return out;
}

/// Create a forward iterator over the deque from front to back.
std::Iterator<T> iter<T>(const std::Deque<T>* self) =>
    iter(to_slice(self));

/// Remove all elements from the deque.
void clear<T>(std::Deque<T>* self) {
    self.buf = [];
    self.head = 0;
    self.count = 0;
}
