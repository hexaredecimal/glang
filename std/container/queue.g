import std.prelude;
import std.container.list;

struct std::queue {} // Module struct

/// FIFO queue backed by the managed `List<T>` container (`Ref<T>` storage).
/// The queue automatically compacts consumed prefix slots once `head` reaches
/// half the backing length (and clears storage when empty), so steady-state
/// enqueue/dequeue loops stay bounded in memory.
struct Queue<T> {
    List<T> items;
    int head;
    int count;
}

Queue<T> Queue<T>::new() => Queue<T>{List<T>{}, 0, 0};

Queue<T> Queue<T>::with_capacity(int capacity) =>
    Queue<T>{List<T>::with_capacity(capacity), 0, 0};

Queue<T> std::queue::make_queue<T>() => Queue<T>{List<T>{}, 0, 0};
Queue<T> std::make_queue<T>() => std::queue::make_queue<T>();
Queue<T> make_queue<T>() => std::make_queue<T>();

void std::queue::reserve<T>(Queue<T>* queue, int capacity) {
    if (queue == nullptr) {
        return;
    }
    queue.items.reserve(capacity);
}

void std::queue::enqueue<T>(Queue<T>* queue, T value) {
    if (queue == nullptr) {
        return;
    }
    queue.items.push_back(value);
    queue.count = queue.count + 1;
}

/// Remove the front value. The flag is false when the queue is empty.
(T, bool) std::queue::dequeue<T>(Queue<T>* queue) {
    if (queue == nullptr || queue.count == 0) {
        T empty;
        return (empty, false);
    }
    T value = queue.items[queue.head];
    T cleared;
    queue.items[queue.head] = cleared;
    queue.head = queue.head + 1;
    queue.count = queue.count - 1;
    if (queue.count == 0) {
        queue.items = List<T>{};
        queue.head = 0;
    } else if (queue.head >= 64 && queue.head * 2 >= queue.items.length) {
        T* buffer = queue.items.data();
        for (int i = 0; i < queue.count; i = i + 1) {
            buffer[i] = buffer[queue.head + i];
            buffer[queue.head + i] = cleared;
        }
        queue.items.length = queue.count;
        queue.head = 0;
    }
    return (value, true);
}

/// Read the front value without removing it.
(T, bool) std::queue::front<T>(Queue<T> queue) {
    if (queue.count == 0) {
        T empty;
        return (empty, false);
    }
    T value = queue.items[queue.head];
    return (value, true);
}

int std::queue::len<T>(Queue<T> queue) => queue.count;

bool std::queue::is_empty<T>(Queue<T> queue) => queue.count == 0;

void std::queue::clear<T>(Queue<T>* queue) {
    if (queue == nullptr) {
        return;
    }
    queue.items = List<T>{};
    queue.head = 0;
    queue.count = 0;
}

List<T> std::queue::to_list<T>(Queue<T> queue) =>
    queue.items.slice(queue.head, queue.head + queue.count);

void enqueue<T>(Queue<T>* queue, T value) => std::queue::enqueue(queue, value);
(T, bool) dequeue<T>(Queue<T>* queue) => std::queue::dequeue(queue);
(T, bool) front<T>(Queue<T> queue) => std::queue::front(queue);
int len<T>(Queue<T> queue) => std::queue::len(queue);
bool is_empty<T>(Queue<T> queue) => std::queue::is_empty(queue);
void clear<T>(Queue<T>* queue) => std::queue::clear(queue);
void reserve<T>(Queue<T>* queue, int capacity) => std::queue::reserve(queue, capacity);
List<T> to_list<T>(Queue<T> queue) => std::queue::to_list(queue);
