import std.prelude;
import std.container.list;

struct std::set {} // Module namespace

/// An O(1) hash-indexed set backed by a `HashMap` slot index and a dense
/// `List<T>` (`Ref<T>`-managed). Preserves dense storage for O(1) `swap_remove`
/// and fast iteration (`iter`), while membership checks run in O(1) expected time.
struct Set<T> {
    int[T] slots;
    List<T> values;
}

Set<T> std::set::make_set<T>() {
    Set<T> result;
    result.slots = [:];
    result.values = List<T>{};
    return result;
}

Set<T> Set<T>::new() => std::set::make_set<T>();
Set<T> std::make_set<T>() => std::set::make_set<T>();
Set<T> make_set<T>() => std::set::make_set<T>();

/// Insert a value. Returns true when the value was not already present.
bool std::set::insert<T>(Set<T>* set, T value) {
    if (set == nullptr) {
        return false;
    }
    auto (idx, found) = set.slots[value];
    if (found && idx >= 0) {
        return false;
    }
    int nextIndex = set.values.length;
    set.values.push_back(value);
    set.slots[value] = nextIndex;
    return true;
}

bool insert<T>(Set<T>* set, T value) => std::set::insert(set, value);

/// Alias for insert.
bool std::set::add<T>(Set<T>* set, T value) => std::set::insert(set, value);
bool add<T>(Set<T>* set, T value) => std::set::add(set, value);

bool std::set::contains<T>(Set<T> set, T value) {
    auto (idx, found) = set.slots[value];
    return found && idx >= 0;
}

bool contains<T>(Set<T> set, T value) => std::set::contains(set, value);
bool has<T>(Set<T> set, T value) => std::set::contains(set, value);

/// Remove a value in O(1) expected time. Returns true when present.
bool std::set::remove<T>(Set<T>* set, T value) {
    if (set == nullptr) {
        return false;
    }
    auto (idx, found) = set.slots[value];
    if (!found || idx < 0) {
        return false;
    }
    int lastIdx = set.values.length - 1;
    if (idx != lastIdx) {
        T lastVal = set.values[lastIdx];
        set.values[idx] = lastVal;
        set.slots[lastVal] = idx;
    }
    set.values.pop();
    set.slots[value] = -1;
    if (set.values.length == 0) {
        set.slots = [:];
    }
    return true;
}

bool remove<T>(Set<T>* set, T value) => std::set::remove(set, value);
bool erase<T>(Set<T>* set, T value) => std::set::remove(set, value);

int std::set::len<T>(Set<T> set) => set.values.length;
int len<T>(Set<T> set) => std::set::len(set);
int size<T>(Set<T> set) => std::set::len(set);

bool std::set::is_empty<T>(Set<T> set) => set.values.length == 0;
bool is_empty<T>(Set<T> set) => std::set::is_empty(set);

void std::set::clear<T>(Set<T>* set) {
    if (set == nullptr) {
        return;
    }
    set.slots = [:];
    set.values = List<T>{};
}

void clear<T>(Set<T>* set) => std::set::clear(set);

/// Return a newly owned `List<T>` containing every element in the set.
List<T> std::set::to_list<T>(Set<T> set) => set.values.clone();
List<T> to_list<T>(Set<T> set) => std::set::to_list(set);

/// Deep-copy the set.
Set<T> std::set::clone<T>(Set<T> set) {
    Set<T> copy = std::set::make_set<T>();
    for (int i = 0; i < set.values.length; i = i + 1) {
        std::set::insert(&copy, set.values[i]);
    }
    return copy;
}
Set<T> clone<T>(Set<T> set) => std::set::clone(set);

/// Return a new set containing elements present in either `left` or `right`.
Set<T> std::set::union_with<T>(Set<T> left, Set<T> right) {
    Set<T> result = std::set::clone(left);
    for (int i = 0; i < right.values.length; i = i + 1) {
        std::set::insert(&result, right.values[i]);
    }
    return result;
}
Set<T> union_with<T>(Set<T> left, Set<T> right) => std::set::union_with(left, right);

/// Return a new set containing elements present in both `left` and `right`.
Set<T> std::set::intersect<T>(Set<T> left, Set<T> right) {
    Set<T> result = std::set::make_set<T>();
    for (int i = 0; i < left.values.length; i = i + 1) {
        T item = left.values[i];
        if (std::set::contains(right, item)) {
            std::set::insert(&result, item);
        }
    }
    return result;
}
Set<T> intersect<T>(Set<T> left, Set<T> right) => std::set::intersect(left, right);

/// Return a new set containing elements in `left` that are not in `right`.
Set<T> std::set::difference<T>(Set<T> left, Set<T> right) {
    Set<T> result = std::set::make_set<T>();
    for (int i = 0; i < left.values.length; i = i + 1) {
        T item = left.values[i];
        if (!std::set::contains(right, item)) {
            std::set::insert(&result, item);
        }
    }
    return result;
}
Set<T> difference<T>(Set<T> left, Set<T> right) => std::set::difference(left, right);

/// True when every element of `left` is present in `right`.
bool std::set::is_subset<T>(Set<T> left, Set<T> right) {
    if (left.values.length > right.values.length) {
        return false;
    }
    for (int i = 0; i < left.values.length; i = i + 1) {
        if (!std::set::contains(right, left.values[i])) {
            return false;
        }
    }
    return true;
}
bool is_subset<T>(Set<T> left, Set<T> right) => std::set::is_subset(left, right);

Iterator<T> iter<T>(Set<T>* set) {
    if (set == nullptr) {
        return Iterator<T>::new(nullptr, 0);
    }
    return set.values.iter();
}

Iterator<T> iter<T>(Set<T> set) => set.values.iter();
