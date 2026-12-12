import std.prelude;
import std.container.list;
import std.panic;
import std.iter;

struct std::Set<T> {
    std::List<T> items;
}

std::Set<T> std::Set<T>::new() => std::Set<T>{};

std::Iterator<T> iter(const std::Set<T>* self) =>
    iter(&self.items);

int length(const std::Set<T>* self) =>
    size(&self.items);

int size(const std::Set<T>* self) =>
    length(self);

bool contains(const std::Set<T>* self, T value) {
    int count = size(&self.items);
    for (int i = 0; i < count; i += 1) {
        if (__go_equal(get(&self.items, i), value)) {
            return true;
        }
    }
    return false;
}

void add(std::Set<T>* self, T value) {
    if (!contains(self, value)) {
        push(&self.items, value);
    }
}
