import std.container.list;
import std.option;
import std.iter;

struct std::Queue<T> {
    std::List<T> items;
}

std::Queue<T> std::Queue<T>::new() => std::Queue<T>{};

std::Iterator<T> iter(const std::Queue<T>* self) =>
    iter(&self.items);

int size(const std::Queue<T>* self) =>
    size(&self.items);

bool is_empty(const std::Queue<T>* self) =>
    is_empty(&self.items);

void enqueue(std::Queue<T>* self, T value) {
    push(&self.items, value);
}

std::Option<T> dequeue(std::Queue<T>* self) {
    if (is_empty(&self.items)) {
        return none<T>();
    }
    T value = get(&self.items, 0);
    self.items.items = self.items.items[1..];
    return some(value);
}

std::Option<T> front(const std::Queue<T>* self) {
    if (is_empty(&self.items)) {
        return none<T>();
    }
    return some(get(&self.items, 0));
}

void clear(std::Queue<T>* self) {
    clear(&self.items);
}
