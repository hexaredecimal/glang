import std.index;

struct std::slice {}

/// Non-owning contiguous slice view over `length` elements starting at `data`.
struct Slice<T> {
    T* data;
    int length;
}

/// Construct a `Slice<T>` from a pointer and element count.
Slice<T> Slice<T>::new(T* pointer, int count) {
    if (pointer == nullptr || count <= 0) {
        return Slice<T>{data: nullptr, length: 0};
    }
    return Slice<T>{data: pointer, length: count};
}

/// Build a non-owning `T[]` view over `count` values starting at `pointer`.
Slice<T> std::slice::from_ptr<T>(T* pointer, int count) =>
    Slice<T>::new(pointer, count);

/// The raw pointer at the start of a slice.
T* std::slice::to_pointer<T>(Slice<T> arr) => arr.data;

Slice<T> from_ptr<T>(T* pointer, int count) => std::slice::from_ptr(pointer, count);
T* to_pointer<T>(Slice<T> arr) => std::slice::to_pointer(arr);

[[index_operator]] T* `&[]`<T>(Slice<T> slice, int index) => slice.data + index;
[[index_operator]] T* `&[]`<T>(Slice<T> slice, uint index) => slice.data + index;
[[index_operator]] T* `&[]`<T>(Slice<T> slice, long index) => slice.data + index;
[[index_operator]] T* `&[]`<T>(Slice<T> slice, ulong index) => slice.data + index;
[[index_operator]] T* `&[]`<T>(Slice<T> slice, size_t index) => slice.data + index;

[[infix_operator]]
bool `==`<T>(Slice<T> left, Slice<T> right) {
    if (left.length != right.length) {
        return false;
    }
    for (int i = 0; i < left.length; i = i + 1) {
        if (*(left.data + i) != *(right.data + i)) {
            return false;
        }
    }
    return true;
}

[[infix_operator]]
bool `!=`<T>(Slice<T> left, Slice<T> right) => !(left == right);
