import std.prelude;
import std.iter;
import std.option;
import std.result;
import std.container.list;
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

/// Return the number of entries in a hashmap.
int length<Key, Value>(Value[Key] values) =>
    __go_map_len(values);

/// Report whether the hashmap has zero entries.
bool is_empty<Key, Value>(Value[Key] values) =>
    __go_map_len(values) == 0;

/// Insert or update the entry for `key`.
void set<Key, Value>(Value[Key]* values, Key key, Value value) {
    (*values)[key] = value;
}

/// Return the value associated with `key`.
///
/// Returns the value type's zero value when the key is absent. Use
/// `contains` or `get_opt` when absence matters.
Value get<Key, Value>(Value[Key] values, Key key) =>
    values[key].0;

/// Return `Some(value)` if `key` exists in the hashmap, or `None`.
std::Option<Value> get_opt<Key, Value>(Value[Key] values, Key key) {
    auto entry = values[key];
    if (!entry.1) {
        return none<Value>();
    }
    return some(entry.0);
}

/// Return `Ok(value)` if `key` exists in the hashmap, or `Err` when absent.
std::Result<Value> try_get<Key, Value>(Value[Key] values, Key key) {
    auto entry = values[key];
    if (!entry.1) {
        return err<Value>("Map key not found");
    }
    return ok(entry.0);
}

/// Return the value associated with `key`, or `fallback` when absent.
Value get_or<Key, Value>(Value[Key] values, Key key, Value fallback) {
    auto entry = values[key];
    if (!entry.1) {
        return fallback;
    }
    return entry.0;
}

/// Report whether the hashmap contains `key`.
bool contains<Key, Value>(Value[Key] values, Key key) =>
    values[key].1;

/// Remove `key` from the hashmap when present.
void remove<Key, Value>(Value[Key]* values, Key key) {
    if (contains(*values, key)) {
        __go_map_delete(values, key);
    }
}

/// Remove `key` and return `Some(value)` if present, or `None`.
std::Option<Value> take<Key, Value>(Value[Key]* values, Key key) {
    auto entry = (*values)[key];
    if (!entry.1) {
        return none<Value>();
    }
    __go_map_delete(values, key);
    return some(entry.0);
}

/// Remove all entries from the hashmap.
void clear<Key, Value>(Value[Key]* values) {
    Key[] ks = __go_map_keys(*values);
    for (int i = 0; i < ks.length; i += 1) {
        __go_map_delete(values, ks[i]);
    }
}

/// Return a slice containing all keys in the hashmap.
Key[] keys<Key, Value>(Value[Key] values) =>
    __go_map_keys(values);

/// Return a slice containing all values in the hashmap.
Value[] values_slice<Key, Value>(Value[Key] values) {
    Key[] ks = __go_map_keys(values);
    std::List<Value> out = std::List<Value>::new();
    for (int i = 0; i < ks.length; i += 1) {
        push_back(&out, values[ks[i]].0);
    }
    return as_slice(&out);
}

/// Create an iterator over the hashmap entries as key/value pairs.
///
/// The iteration order is not specified.
std::Iterator<std::Pair<Key, Value>> iter<Key, Value>(Value[Key] values) {
    Key[] ks = __go_map_keys(values);
    std::List<std::Pair<Key, Value>> items = std::List<std::Pair<Key, Value>>::new();
    for (int i = 0; i < ks.length; i += 1) {
        push_back(
            &items,
            std::Pair<Key, Value>{
                first: ks[i],
                second: values[ks[i]].0
            }
        );
    }
    return iter(as_slice(&items));
}
