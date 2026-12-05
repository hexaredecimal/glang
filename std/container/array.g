import std.prelude;
import std.iter;

struct std::array {}

/// A fixed-size stack-allocated generic array wrapper of `N` elements of type `T`.
struct Array<T, const N: ulong> {
    T[N] data;
}

/// Create a zero-initialized `Array<T, N>`.
Array<T, N> Array<T, const N: ulong>::new() => Array<T, N>{};

/// Create an `Array<T, N>` filled with `value`.
Array<T, N> Array<T, const N: ulong>::filled(T value) {
    Array<T, N> arr;
    for (ulong i = 0 as ulong; i < N; i += (1 as ulong)) {
        arr.data[i] = value;
    }
    return arr;
}

/// Number of elements in the array (`N`).
ulong std::array::len<T, const N: ulong>(Array<T, N>* self) => N;

/// Pointer to the first element of the array.
T* std::array::data<T, const N: ulong>(Array<T, N>* self) => &self.data[0];
T[N] std::array::to_static<T, const N: ulong>(Array<T, N>* self) => self.data;



/// Fill every element in the array with `value`.
void std::array::fill<T, const N: ulong>(Array<T, N>* self, T value) {
    for (ulong i = 0 as ulong; i < N; i += (1 as ulong)) {
        self.data[i] = value;
    }
}

/// Read element at `index`.
T std::array::get<T, const N: ulong>(Array<T, N>* self, ulong index) => self.data[index];

/// Write `value` at `index`.
void std::array::set<T, const N: ulong>(Array<T, N>* self, ulong index, T value) {
    self.data[index] = value;
}

/// Iterator over elements of an `Array<T, N>`.
Iterator<T> iter<T, const N: ulong>(Array<T, N>* self) {
    return Iterator<T>::new(&self.data[0], N as int);
}

// Free-function forms keep every operation usable through UFCS.
ulong len<T, const N: ulong>(Array<T, N>* self) => std::array::len(self);
T* data<T, const N: ulong>(Array<T, N>* self) => std::array::data(self);
T[N] to_static<T, const N: ulong>(Array<T, N>* self) => std::array::to_static(self);
void fill<T, const N: ulong>(Array<T, N>* self, T value) => std::array::fill(self, value);
T get<T, const N: ulong>(Array<T, N>* self, ulong index) => std::array::get(self, index);
void set<T, const N: ulong>(Array<T, N>* self, ulong index, T value) => std::array::set(self, index, value);

[[index_operator]] T* `&[]`<T, const N: ulong>(Array<T, N>* self, int index) => (&self.data[0]) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(Array<T, N>* self, uint index) => (&self.data[0]) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(Array<T, N>* self, long index) => (&self.data[0]) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(Array<T, N>* self, ulong index) => (&self.data[0]) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(Array<T, N>* self, size_t index) => (&self.data[0]) + index;

[[index_operator]] const T* `&[]`<T, const N: ulong>(const Array<T, N>* self, int index) => (&self.data[0]) + index;
[[index_operator]] const T* `&[]`<T, const N: ulong>(const Array<T, N>* self, uint index) => (&self.data[0]) + index;
[[index_operator]] const T* `&[]`<T, const N: ulong>(const Array<T, N>* self, long index) => (&self.data[0]) + index;
[[index_operator]] const T* `&[]`<T, const N: ulong>(const Array<T, N>* self, ulong index) => (&self.data[0]) + index;
[[index_operator]] const T* `&[]`<T, const N: ulong>(const Array<T, N>* self, size_t index) => (&self.data[0]) + index;
