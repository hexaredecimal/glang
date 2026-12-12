import std.prelude;
import std.iter;
import std.container.pair;

[[extern]]
int __go_map_len<Key, Value>(Value[Key] values);
[[extern]]
void __go_map_delete<Key, Value>(Value[Key]* values, Key key);
[[extern]]
Key[] __go_map_keys<Key, Value>(Value[Key] values);

int size<Key, Value>(Value[Key] values) =>
    __go_map_len(values);

void set<Key, Value>(Value[Key]* values, Key key, Value value) {
    (*values)[key] = value;
}

Value get<Key, Value>(Value[Key] values, Key key) =>
    values[key].0;

bool contains<Key, Value>(Value[Key] values, Key key) =>
    values[key].1;

void remove<Key, Value>(Value[Key]* values, Key key) {
    if (contains(*values, key)) {
        __go_map_delete(values, key);
    }

}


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
