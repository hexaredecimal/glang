import std.prelude;
import std.container.list;

/// Heap module namespace.
struct std::heap {}

/// A binary min-heap backed by `List<T>` (`Ref<T>`-managed storage).
/// Values must support `<`. Stale popped slots are reused by later pushes.
struct Heap<T> {
    List<T> items;
    int count;
}

Heap<T> Heap<T>::new() => Heap<T>{List<T>{}, 0};

Heap<T> Heap<T>::with_capacity(int capacity) =>
    Heap<T>{List<T>::with_capacity(capacity), 0};

Heap<T> make_heap<T>() => Heap<T>::new();
Heap<T> std::heap::make_heap<T>() => Heap<T>::new();

int size<T>(Heap<T>* heap) {
    if (heap == nullptr) {
        return 0;
    }
    return heap.count;
}

int heap_size<T>(Heap<T>* heap) => size(heap);
int len<T>(Heap<T>* heap) => size(heap);

bool is_empty<T>(Heap<T>* heap) => size(heap) == 0;
bool heap_is_empty<T>(Heap<T>* heap) => size(heap) == 0;

void clear<T>(Heap<T>* heap) {
    if (heap == nullptr) {
        return;
    }
    heap.items = List<T>{};
    heap.count = 0;
}

void heap_clear<T>(Heap<T>* heap) => clear(heap);

void swap<T>(Heap<T>* heap, int left, int right) {
    T temporary = heap.items[left];
    heap.items[left] = heap.items[right];
    heap.items[right] = temporary;
}

void sift_up<T>(Heap<T>* heap, int index) {
    int current = index;
    while (current > 0) {
        int parent = (current - 1) / 2;
        if (!(heap.items[current] < heap.items[parent])) {
            break;
        }
        swap(heap, current, parent);
        current = parent;
    }
}

void sift_down<T>(Heap<T>* heap, int index) {
    int current = index;
    while (true) {
        int left = current * 2 + 1;
        if (left >= heap.count) {
            break;
        }
        int smallest = left;
        int right = left + 1;
        if (right < heap.count && heap.items[right] < heap.items[left]) {
            smallest = right;
        }
        if (!(heap.items[smallest] < heap.items[current])) {
            break;
        }
        swap(heap, current, smallest);
        current = smallest;
    }
}

/// Insert a value.
void push<T>(Heap<T>* heap, T value) {
    if (heap == nullptr) {
        return;
    }
    if (heap.count < heap.items.length) {
        heap.items[heap.count] = value;
    } else {
        heap.items.push_back(value);
    }
    heap.count = heap.count + 1;
    sift_up(heap, heap.count - 1);
}

void heap_push<T>(Heap<T>* heap, T value) => push(heap, value);

/// Remove and return the smallest value. The flag is false when empty.
(T, bool) pop<T>(Heap<T>* heap) {
    if (heap == nullptr || heap.count == 0) {
        T empty;
        return (empty, false);
    }
    T result = heap.items[0];
    heap.count = heap.count - 1;
    if (heap.count > 0) {
        heap.items[0] = heap.items[heap.count];
        sift_down(heap, 0);
    }
    T empty;
    heap.items[heap.count] = empty;
    return (result, true);
}

(T, bool) heap_pop<T>(Heap<T>* heap) => pop(heap);

/// Read the smallest value without removing it. The flag is false when empty.
(T, bool) peek<T>(Heap<T>* heap) {
    if (heap == nullptr || heap.count == 0) {
        T empty;
        return (empty, false);
    }
    return (heap.items[0], true);
}

(T, bool) heap_peek<T>(Heap<T>* heap) => peek(heap);

/// Insert every element of an array or slice.
void push_all<T>(Heap<T>* heap, T[] values) {
    for (int index = 0; index < values.length; index = index + 1) {
        push(heap, values[index]);
    }
}

void push_all<T>(Heap<T>* heap, List<T> values) {
    for (int index = 0; index < values.length; index = index + 1) {
        push(heap, values[index]);
    }
}

void heap_push_all<T>(Heap<T>* heap, T[] values) => push_all(heap, values);
void heap_push_all<T>(Heap<T>* heap, List<T> values) => push_all(heap, values);

/// Build a heap from an array or slice in O(N) heapify order.
Heap<T> from<T>(T[] values) {
    Heap<T> result = Heap<T>::with_capacity(values.length);
    for (int i = 0; i < values.length; i = i + 1) {
        result.items.push_back(values[i]);
    }
    result.count = values.length;
    for (int i = result.count / 2 - 1; i >= 0; i = i - 1) {
        sift_down(&result, i);
    }
    return result;
}

Heap<T> heap_from<T>(T[] values) => from(values);
