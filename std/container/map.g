import std.prelude;
import std.iter;
import std.container.pair;

/// Return the number of entries in a hashmap.
///
/// This compiler intrinsic backs hashmap size queries.
[[extern]]
int __go_map_len<Key, Value>(Value[Key] values);

/// Delete `key` from a hashmap if it is present.
///
/// This compiler intrinsic backs hashmap removal.
[[extern]]
void __go_map_delete<Key, Value>(Value[Key]* values, Key key);

/// Return the keys of a hashmap.
///
/// This compiler intrinsic backs hashmap iteration. Key order is not
/// specified.
[[extern]]
Key[] __go_map_keys<Key, Value>(Value[Key] values);

/// Return the number of entries in a hashmap.
int size<Key, Value>(Value[Key] values) =>
    __go_map_len(values);

/// Insert or update the entry for `key`.
void set<Key, Value>(Value[Key]* values, Key key, Value value) {
    (*values)[key] = value;
}

/// Return the value associated with `key`.
///
/// Returns the value type's zero value when the key is absent. Use
/// `contains` first when absence matters.
Value get<Key, Value>(Value[Key] values, Key key) =>
    values[key].0;

/// Report whether the hashmap contains `key`.
bool contains<Key, Value>(Value[Key] values, Key key) =>
    values[key].1;

/// Remove `key` from the hashmap when present.
void remove<Key, Value>(Value[Key]* values, Key key) {
    if (contains(*values, key)) {
        __go_map_delete(values, key);
    }

}

/// Create an iterator over the hashmap entries as key/value pairs.
///
/// The iteration order is not specified.
std::Iterator<std::Pair<Key, Value>> iter<Key, Value>(Value[Key] values) {
    Key[] keys = __go_map_keys(values);
    std::Pair<Key, Value>[] items = [];
    for (int i = 0; i < keys.length; i += 1) {
        items = __go_append(
            items,
            std::Pair<Key, Value>{
                first: keys[i],
                second: values[keys[i]].0
            }
        );
    }
    return iter(items);
}
