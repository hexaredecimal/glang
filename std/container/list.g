import std.prelude;
import std.index;
import std.option;
import std.iter;

struct std::List<T> {
    T[] items;
}

std::List<T> std::List<T>::new() => std::List<T>{};

std::Iterator<T> iter(const std::List<T>* self) =>
    iter(self.items);

int length(const std::List<T>* self) =>
    __go_slice_len(self.items);

int size(const std::List<T>* self) =>
    length(self);

bool is_empty(const std::List<T>* self) =>
    length(self) == 0;

void push_back(std::List<T>* self, T value) {
    self.items = __go_append(self.items, value);
}

T get(const std::List<T>* self, int index) {
    if (index < 0 || index >= length(self)) {
        panic("List index out of bounds");
    }
    return self.items[index];
}

std::Option<T> pop(std::List<T>* self) {
    int count = length(self);
    if (count == 0) {
        return none<T>();
    }
    T value = self.items[count - 1];
    self.items = self.items[0..(count - 1)];
    return some(value);
}

void clear(std::List<T>* self) {
    self.items = [];
}
