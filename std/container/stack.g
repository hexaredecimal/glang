import std.container.list;
import std.option;
import std.iter;

struct std::Stack<T> {
    std::List<T> items;
}

std::Stack<T> std::Stack<T>::new() => std::Stack<T>{};

std::Iterator<T> iter(const std::Stack<T>* self) =>
    iter(&self.items);

int size(const std::Stack<T>* self) =>
    size(&self.items);

bool is_empty(const std::Stack<T>* self) =>
    is_empty(&self.items);

void push(std::Stack<T>* self, T value) {
    push(&self.items, value);
}

std::Option<T> pop(std::Stack<T>* self) =>
    pop(&self.items);

std::Option<T> top(const std::Stack<T>* self) {
    if (is_empty(&self.items)) {
        return none<T>();
    }
    return some(get(&self.items, size(&self.items) - 1));
}

void clear(std::Stack<T>* self) {
    clear(&self.items);
}
