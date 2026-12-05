import std.prelude;
import std.panic;
import std.result;
import std.option;
import std.memory.rc;
import std.memory.c.alloc;
import std.memory.c.mem;
import std.container.slice;

struct std::list {} // Module struct kept for std.container.list compatibility

/// A growable, contiguous dynamic array.
///
/// The backing block is held by `Ref<T>` (`std::memory::rc`), so the memory is
/// returned to the allocator automatically when the last reference to the
/// block is dropped. Copying a `List<T>` copies the handle and shares the
/// elements; use `clone` for a deep copy.
struct List<T> {
    Ref<T> storage;
    int length;
    int capacity;
}

/// Create an empty list.
List<T> List<T>::new() => List<T>{};

/// Create an empty list with room for `capacity` elements.
List<T> List<T>::with_capacity(int capacity) {
    List<T> result;
    if (capacity <= 0) {
        return result;
    }
    result.storage = Ref<T>::array(capacity as ulong);
    result.capacity = capacity;
    return result;
}

/// Adopt a raw buffer produced by `std::memory::allocate` or an intrinsic.
/// The list releases the buffer with `free` when the last copy is dropped.
List<T> List<T>::from_buffer(T* buffer, int count) {
    List<T> result;
    if (buffer == nullptr || count <= 0) {
        std::memory::free_raw(buffer);
        return result;
    }
    result.storage = Ref<T>::adopt(buffer, free);
    result.length = count;
    result.capacity = count;
    return result;
}

/// The first element of the backing block. Null when the list is empty.
T* std::list::data<T>(List<T>* self) {
    if (self == nullptr || self.storage == nullptr) {
        return nullptr;
    }
    return &(*self.storage);
}

/// Ensure the list can hold at least `capacity` elements without reallocating.
/// Existing elements are preserved.
void std::list::reserve<T>(List<T>* self, int capacity) {
    if (self == nullptr || capacity <= self.capacity) {
        return;
    }
    int next = self.capacity;
    if (next < 8) {
        next = 8;
    }
    while (next < capacity) {
        if (next > 1073741824) {
            next = capacity;
            break;
        }
        next = next * 2;
    }
    Ref<T> nextStorage = Ref<T>::array(next as ulong);
    T* source = std::list::data(self);
    T* destination = &(*nextStorage);
    for (int index = 0; index < self.length; index = index + 1) {
        destination[index] = source[index];
    }
    self.storage = nextStorage;
    self.capacity = next;
}

/// Append `value`. The list grows as needed.
void std::list::push<T>(List<T>* self, T value) {
    if (self == nullptr) {
        return;
    }
    if (self.length == self.capacity) {
        int next = 8;
        if (self.capacity > 0) {
            next = self.capacity * 2;
        }
        std::list::reserve(self, next);
    }
    T* buffer = std::list::data(self);
    buffer[self.length] = value;
    self.length = self.length + 1;
}

/// Append `value`. Alias for `push`.
void std::list::push_back<T>(List<T>* self, T value) => std::list::push(self, value);

/// Remove and return the last element. The flag is false when empty.
(T, bool) std::list::pop<T>(List<T>* self) {
    if (self == nullptr || self.length == 0) {
        T empty;
        return (empty, false);
    }
    self.length = self.length - 1;
    T* buffer = std::list::data(self);
    T value = buffer[self.length];
    T empty;
    buffer[self.length] = empty;
    return (value, true);
}

/// Pointer to the element at `index`. Panics when the index is out of range.
T* std::list::at<T>(List<T>* self, int index) {
    if (self == nullptr || index < 0 || index >= self.length) {
        std::panic("std::list::at: Index out of range");
    }
    T* buffer = std::list::data(self);
    return &buffer[index];
}

/// Safe bounds-checked read. Returns `std::none()` when out of range.
std::Option<T> std::list::get<T>(List<T>* self, int index) {
    if (self == nullptr || index < 0 || index >= self.length) {
        return std::none();
    }
    T* buffer = std::list::data(self);
    return std::some(buffer[index]);
}

/// Safe bounds-checked element assignment.
bool std::list::set<T>(List<T>* self, int index, T value) {
    if (self == nullptr || index < 0 || index >= self.length) {
        return false;
    }
    T* buffer = std::list::data(self);
    buffer[index] = value;
    return true;
}

/// Insert `value` at `index`, shifting subsequent elements right.
bool std::list::insert<T>(List<T>* self, int index, T value) {
    if (self == nullptr || index < 0 || index > self.length) {
        return false;
    }
    if (self.length == self.capacity) {
        int next = 8;
        if (self.capacity > 0) {
            next = self.capacity * 2;
        }
        std::list::reserve(self, next);
    }
    T* buffer = std::list::data(self);
    for (int i = self.length; i > index; i = i - 1) {
        buffer[i] = buffer[i - 1];
    }
    buffer[index] = value;
    self.length = self.length + 1;
    return true;
}

/// Remove the element at `index`, preserving the order of remaining items.
(T, bool) std::list::remove_at<T>(List<T>* self, int index) {
    if (self == nullptr || index < 0 || index >= self.length) {
        T empty;
        return (empty, false);
    }
    T* buffer = std::list::data(self);
    T removed = buffer[index];
    for (int i = index; i < self.length - 1; i = i + 1) {
        buffer[i] = buffer[i + 1];
    }
    self.length = self.length - 1;
    T empty;
    buffer[self.length] = empty;
    return (removed, true);
}

/// Remove the element at `index` in O(1) time by moving the last item into its slot.
(T, bool) std::list::swap_remove<T>(List<T>* self, int index) {
    if (self == nullptr || index < 0 || index >= self.length) {
        T empty;
        return (empty, false);
    }
    T* buffer = std::list::data(self);
    T removed = buffer[index];
    int lastIdx = self.length - 1;
    if (index != lastIdx) {
        buffer[index] = buffer[lastIdx];
    }
    self.length = lastIdx;
    T empty;
    buffer[lastIdx] = empty;
    return (removed, true);
}

/// Append all elements from `other` into this list.
void std::list::extend<T>(List<T>* self, List<T> other) {
    if (self == nullptr || other.length == 0) {
        return;
    }
    std::list::reserve(self, self.length + other.length);
    T* dst = std::list::data(self);
    T* src = std::list::data(&other);
    for (int i = 0; i < other.length; i = i + 1) {
        dst[self.length + i] = src[i];
    }
    self.length = self.length + other.length;
}

void std::list::extend<T>(List<T>* self, T[] other) {
    if (self == nullptr || other.length == 0) {
        return;
    }
    std::list::reserve(self, self.length + other.length);
    for (int i = 0; i < other.length; i = i + 1) {
        std::list::push(self, other[i]);
    }
}

/// Reverse the elements of this list in place.
void std::list::reverse<T>(List<T>* self) {
    if (self == nullptr || self.length <= 1) {
        return;
    }
    T* buffer = std::list::data(self);
    int left = 0;
    int right = self.length - 1;
    while (left < right) {
        T tmp = buffer[left];
        buffer[left] = buffer[right];
        buffer[right] = tmp;
        left = left + 1;
        right = right - 1;
    }
}

std::Option<T> std::list::first<T>(List<T>* self) => std::list::get(self, 0);

std::Option<T> std::list::last<T>(List<T>* self) {
    if (self == nullptr || self.length == 0) {
        return std::none();
    }
    return std::list::get(self, self.length - 1);
}

/// Copy a sub-range [start, end) into a new independent `List<T>`.
List<T> std::list::slice<T>(List<T>* self, int start, int end) {
    if (self == nullptr || self.length == 0) {
        return List<T>::new();
    }
    int s = start;
    if (s < 0) {
        s = 0;
    }
    int e = end;
    if (e > self.length) {
        e = self.length;
    }
    if (s >= e) {
        return List<T>::new();
    }
    int count = e - s;
    List<T> result = List<T>::with_capacity(count);
    T* src = std::list::data(self);
    T* dst = std::list::data(&result);
    for (int i = 0; i < count; i = i + 1) {
        dst[i] = src[s + i];
    }
    result.length = count;
    return result;
}

/// Remove every element while keeping the allocated capacity.
void std::list::clear<T>(List<T>* self) {
    if (self == nullptr) {
        return;
    }
    T* buffer = std::list::data(self);
    for (int index = 0; index < self.length; index = index + 1) {
        T empty;
        buffer[index] = empty;
    }
    self.length = 0;
}

/// Drop this list's reference to the backing block and reset the list.
/// The block is freed automatically when the last reference is dropped.
void std::list::release<T>(List<T>* self) {
    if (self == nullptr) {
        return;
    }
    self.storage = nullptr;
    self.length = 0;
    self.capacity = 0;
}

/// Number of elements in the list.
int std::list::size<T>(List<T>* self) => self.length;
int std::list::len<T>(List<T>* self) => self.length;

/// True when the list contains no elements.
bool std::list::is_empty<T>(List<T>* self) => self.length == 0;

/// The elements as a non-owning view. The view is invalidated by growth,
/// release, or any operation that reallocates the backing block.
T[] std::list::as_slice<T>(List<T>* self) =>
    std::slice::from_ptr(std::list::data(self), self.length);

/// Deep-copy the list into a freshly allocated block.
List<T> std::list::clone<T>(List<T> source) {
    List<T> result = List<T>::with_capacity(source.length);
    T* destination = std::list::data(&result);
    T* origin = std::list::data(&source);
    for (int index = 0; index < source.length; index = index + 1) {
        destination[index] = origin[index];
    }
    result.length = source.length;
    return result;
}

List<T> std::to_list<T>(T[] elements) => to_list(elements);

/// Copy an array or slice into a new list.
List<T> to_list<T>(T[] elements) {
    auto result = List<T>::with_capacity(elements.length);
    for (int i = 0; i < elements.length; ++i) {
        result.push_back(elements[i]);
    }
    return result;
}

/// Deep-copy a list.
List<T> to_list<T>(List<T> elements) => elements.clone();

void for_each<T>(List<T> list, void (*fn)(T)) {
    for (int i = 0; i < list.length; ++i) {
        fn(list[i]);
    }
}

bool contains<T>(List<T> list, T item) {
    for (int i = 0; i < list.length; ++i) {
        if (list[i] == item) {
            return true;
        }
    }
    return false;
}

int index_of<T>(List<T> list, T item) {
    for (int i = 0; i < list.length; ++i) {
        if (list[i] == item) {
            return i;
        }
    }
    return -1;
}

T* front<T>(List<T> list) {
    if (list.length == 0) {
        std::panic("Attempt to access front of an empty list");
    }
    T* buffer = std::list::data(&list);
    return &buffer[0];
}

T* back<T>(List<T> list) {
    if (list.length == 0) {
        std::panic("Attempt to access back of an empty list");
    }
    T* buffer = std::list::data(&list);
    return &buffer[list.length - 1];
}

// Free-function forms keep every operation usable through UFCS.

void reserve<T>(List<T>* self, int capacity) => std::list::reserve(self, capacity);
T* data<T>(List<T>* self) => std::list::data(self);
void push<T>(List<T>* self, T value) => std::list::push(self, value);
void push_back<T>(List<T>* self, T value) => std::list::push_back(self, value);
(T, bool) pop<T>(List<T>* self) => std::list::pop(self);
T* at<T>(List<T>* self, int index) => std::list::at(self, index);
std::Option<T> get<T>(List<T>* self, int index) => std::list::get(self, index);
bool set<T>(List<T>* self, int index, T value) => std::list::set(self, index, value);
bool insert<T>(List<T>* self, int index, T value) => std::list::insert(self, index, value);
(T, bool) remove_at<T>(List<T>* self, int index) => std::list::remove_at(self, index);
(T, bool) swap_remove<T>(List<T>* self, int index) => std::list::swap_remove(self, index);
void extend<T>(List<T>* self, List<T> other) => std::list::extend(self, other);
void extend<T>(List<T>* self, T[] other) => std::list::extend(self, other);
void reverse<T>(List<T>* self) => std::list::reverse(self);
std::Option<T> first<T>(List<T>* self) => std::list::first(self);
std::Option<T> last<T>(List<T>* self) => std::list::last(self);
List<T> slice<T>(List<T>* self, int start, int end) => std::list::slice(self, start, end);
void clear<T>(List<T>* self) => std::list::clear(self);
void release<T>(List<T>* self) => std::list::release(self);
int size<T>(List<T>* self) => std::list::size(self);
int len<T>(List<T>* self) => std::list::len(self);
bool is_empty<T>(List<T>* self) => std::list::is_empty(self);
T[] as_slice<T>(List<T>* self) => std::list::as_slice(self);
List<T> clone<T>(List<T> source) => std::list::clone(source);

type ListIterator<T> = Iterator<T>;

Iterator<T> std::list::iter<T>(List<T>* self) {
    return Iterator<T>::new(std::list::data(self), self.length);
}

Iterator<T> iter<T>(List<T>* self) => std::list::iter(self);
Iterator<T> iter<T>(List<T> self) => std::list::iter(&self);

const T* std::list::cat<T>(const List<T>* self, int index) {
    if (self == nullptr || index < 0 || index >= self.length) {
        std::panic("std::list::at: Index out of range");
    }
    if (self.storage == nullptr) {
        return nullptr;
    }
    const T* buffer = (&(*self.storage)) as const T*;
    return &buffer[index];
}

[[index_operator]] T* `&[]`<T>(List<T>* self, int index) => std::list::at(self, index);
[[index_operator]] T* `&[]`<T>(List<T>* self, uint index) => std::list::at(self, index as int);
[[index_operator]] T* `&[]`<T>(List<T>* self, long index) => std::list::at(self, index as int);
[[index_operator]] T* `&[]`<T>(List<T>* self, ulong index) => std::list::at(self, index as int);
[[index_operator]] T* `&[]`<T>(List<T>* self, size_t index) => std::list::at(self, index as int);

[[index_operator]] const T* `&[]`<T>(const List<T>* self, int index) => std::list::cat(self, index);
[[index_operator]] const T* `&[]`<T>(const List<T>* self, uint index) => std::list::cat(self, index as int);
[[index_operator]] const T* `&[]`<T>(const List<T>* self, long index) => std::list::cat(self, index as int);
[[index_operator]] const T* `&[]`<T>(const List<T>* self, ulong index) => std::list::cat(self, index as int);
[[index_operator]] const T* `&[]`<T>(const List<T>* self, size_t index) => std::list::cat(self, index as int);
