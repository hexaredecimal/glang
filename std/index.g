[[extern]]
T __go_slice_get<T>(T[] values, int index);
[[extern]]
void __go_slice_set<T>(T[] values, int index, T value);

[[index_operator]]
T `[]`(T[] values, int index) =>
    __go_slice_get(values, index);

[[index_operator]]
void `[]=`(T[] values, int index, T value) =>
    __go_slice_set(values, index, value);
