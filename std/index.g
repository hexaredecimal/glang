// Built-in value/addressable indexing for raw pointers and fixed-size arrays
// implemented via standard library index_operator overloads.

[[index_operator]] T* `&[]`<T>(T* ptr, int index) => ptr + index;
[[index_operator]] T* `&[]`<T>(T* ptr, uint index) => ptr + index;
[[index_operator]] T* `&[]`<T>(T* ptr, long index) => ptr + index;
[[index_operator]] T* `&[]`<T>(T* ptr, ulong index) => ptr + index;
[[index_operator]] T* `&[]`<T>(T* ptr, size_t index) => ptr + index;

[[index_operator]] T* `&[]`<T, const N: ulong>(T[N] arr, int index) => (arr as T*) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(T[N] arr, uint index) => (arr as T*) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(T[N] arr, long index) => (arr as T*) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(T[N] arr, ulong index) => (arr as T*) + index;
[[index_operator]] T* `&[]`<T, const N: ulong>(T[N] arr, size_t index) => (arr as T*) + index;
