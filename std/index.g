/// Read the element at `index` from a slice.
///
/// This compiler intrinsic implements the slice index operator.
[[extern]]
T __go_slice_get<T>(T[] values, int index);

/// Store `value` at `index` in a slice.
///
/// This compiler intrinsic implements the slice index-assignment operator.
[[extern]]
void __go_slice_set<T>(T[] values, int index, T value);

/// Read a slice element with `values[index]`.
[[index_operator]]
T `[]`(T[] values, int index) =>
    __go_slice_get(values, index);

/// Assign a slice element with `values[index] = value`.
[[index_operator]]
void `[]=`(T[] values, int index, T value) =>
    __go_slice_set(values, index, value);
