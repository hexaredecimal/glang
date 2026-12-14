import std.prelude;
import std.option;
import std.container.list;

/// A binary min-heap for ordered numeric types.
struct std::MinHeap<T> {
    std::List<T> items;
}

/// Create an empty `MinHeap`.
std::MinHeap<T> std::MinHeap<T>::new() =>
    std::MinHeap<T>{items: std::List<T>::new()};

/// Return the number of elements in the heap.
int size<T>(const std::MinHeap<T>* self) =>
    self.items.items.length;

/// Return the number of elements in the heap.
int length<T>(const std::MinHeap<T>* self) =>
    self.items.items.length;

/// Report whether the heap is empty.
bool is_empty<T>(const std::MinHeap<T>* self) =>
    self.items.items.length == 0;

/// Return the smallest element without removing it, or `None` when empty.
std::Option<T> peek<T>(const std::MinHeap<T>* self) {
    if (self.items.items.length == 0) {
        return none<T>();
    }
    return some(self.items.items[0]);
}

/// Insert `value` into the min-heap.
void push<T>(std::MinHeap<T>* self, T value) {
    push_back(&self.items, value);
    int i = self.items.items.length - 1;
    while (i > 0) {
        int parent = (i - 1) / 2;
        if (!(self.items.items[i] < self.items.items[parent])) {
            break;
        }
        T tmp = self.items.items[i];
        self.items.items[i] = self.items.items[parent];
        self.items.items[parent] = tmp;
        i = parent;
    }
}

/// Remove and return the smallest element, or `None` when empty.
std::Option<T> pop<T>(std::MinHeap<T>* self) {
    int n = self.items.items.length;
    if (n == 0) {
        return none<T>();
    }
    T top_val = self.items.items[0];
    if (n == 1) {
        clear(&self.items);
        return some(top_val);
    }
    self.items.items[0] = self.items.items[n - 1];
    truncate(&self.items, n - 1);
    int m = self.items.items.length;
    int i = 0;
    while (true) {
        int left = 2 * i + 1;
        if (left >= m) {
            break;
        }
        int smallest = left;
        int right = left + 1;
        if (right < m && self.items.items[right] < self.items.items[left]) {
            smallest = right;
        }
        if (!(self.items.items[smallest] < self.items.items[i])) {
            break;
        }
        T tmp = self.items.items[i];
        self.items.items[i] = self.items.items[smallest];
        self.items.items[smallest] = tmp;
        i = smallest;
    }
    return some(top_val);
}

/// Remove all elements from the heap.
void clear<T>(std::MinHeap<T>* self) {
    clear(&self.items);
}

/// A generic priority queue ordered by a custom `less(a, b)` comparator.
struct std::PriorityQueue<T> {
    std::List<T> items;
    bool (*less)(T, T);
}

/// Create an empty `PriorityQueue` with comparator `less(a, b)`.
std::PriorityQueue<T> std::PriorityQueue<T>::new(bool (*less)(T, T)) =>
    std::PriorityQueue<T>{items: std::List<T>::new(), less: less};

/// Return the number of elements in the priority queue.
int size<T>(const std::PriorityQueue<T>* self) =>
    self.items.items.length;

/// Report whether the priority queue is empty.
bool is_empty<T>(const std::PriorityQueue<T>* self) =>
    self.items.items.length == 0;

/// Return the highest-priority element without removing it, or `None`.
std::Option<T> peek<T>(const std::PriorityQueue<T>* self) {
    if (self.items.items.length == 0) {
        return none<T>();
    }
    return some(self.items.items[0]);
}

/// Insert `value` into the priority queue.
void push<T>(std::PriorityQueue<T>* self, T value) {
    push_back(&self.items, value);
    int i = self.items.items.length - 1;
    while (i > 0) {
        int parent = (i - 1) / 2;
        if (!self.less(self.items.items[i], self.items.items[parent])) {
            break;
        }
        T tmp = self.items.items[i];
        self.items.items[i] = self.items.items[parent];
        self.items.items[parent] = tmp;
        i = parent;
    }
}

/// Remove and return the highest-priority element, or `None` when empty.
std::Option<T> pop<T>(std::PriorityQueue<T>* self) {
    int n = self.items.items.length;
    if (n == 0) {
        return none<T>();
    }
    T top_val = self.items.items[0];
    if (n == 1) {
        clear(&self.items);
        return some(top_val);
    }
    self.items.items[0] = self.items.items[n - 1];
    truncate(&self.items, n - 1);
    int m = self.items.items.length;
    int i = 0;
    while (true) {
        int left = 2 * i + 1;
        if (left >= m) {
            break;
        }
        int best = left;
        int right = left + 1;
        if (right < m && self.less(self.items.items[right], self.items.items[left])) {
            best = right;
        }
        if (!self.less(self.items.items[best], self.items.items[i])) {
            break;
        }
        T tmp = self.items.items[i];
        self.items.items[i] = self.items.items[best];
        self.items.items[best] = tmp;
        i = best;
    }
    return some(top_val);
}

/// Remove all elements from the priority queue.
void clear<T>(std::PriorityQueue<T>* self) {
    clear(&self.items);
}
