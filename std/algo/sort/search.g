import std.prelude;
import std.option;
import std.container.list;
import std.string;

/// Return the first index `i` in `items` where `items[i] >= target`, or `items.length`.
int lower_bound<T>(T[] items, T target) {
    int lo = 0;
    int hi = items.length;
    while (lo < hi) {
        int mid = lo + (hi - lo) / 2;
        if (items[mid] < target) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return lo;
}

/// Return the first index `i` in `items` where `items[i] > target`, or `items.length`.
int upper_bound<T>(T[] items, T target) {
    int lo = 0;
    int hi = items.length;
    while (lo < hi) {
        int mid = lo + (hi - lo) / 2;
        if (!(target < items[mid])) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return lo;
}

/// Search sorted `items` for `target`, returning `Some(index)` or `None`.
std::Option<int> binary_search<T>(T[] items, T target) {
    int pos = lower_bound(items, target);
    if (pos < items.length && !(target < items[pos])) {
        return some(pos);
    }
    return none<int>();
}

/// Search sorted `items` using three-way comparator `cmp(elem, target) -> int`.
std::Option<int> binary_search_by<T>(T[] items, T target, int (*cmp)(T, T)) {
    int lo = 0;
    int hi = items.length;
    while (lo < hi) {
        int mid = lo + (hi - lo) / 2;
        int c = cmp(items[mid], target);
        if (c == 0) {
            return some(mid);
        }
        if (c < 0) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return none<int>();
}

int str_cmp(std::string a, std::string b) =>
    std::string::compare(a, b);

/// Search a sorted string slice for `target`, returning `Some(index)` or `None`.
std::Option<int> binary_search_strings(std::string[] items, std::string target) =>
    binary_search_by(items, target, str_cmp);

/// Return a copy of slice view `items`.
T[] clone<T>(T[] items) =>
    std::List<T>::from_slice(items).items;

/// Return the index of the first element in `items` equal to `target`, or `None`.
std::Option<int> index_of<T>(T[] items, T target) {
    for (int i = 0; i < items.length; i += 1) {
        if (__go_equal(items[i], target)) {
            return some(i);
        }
    }
    return none<int>();
}

/// Report whether `items` contains an element equal to `target`.
bool contains<T>(T[] items, T target) =>
    is_some(index_of(items, target));

/// Remove consecutive duplicate elements from `items`, returning a new slice.
T[] dedup<T>(T[] items) {
    std::List<T> out = std::List<T>::new();
    for (int i = 0; i < items.length; i += 1) {
        int n = length(&out);
        if (n == 0 || !__go_equal(out.items[n - 1], items[i])) {
            push(&out, items[i]);
        }
    }
    return as_slice(&out);
}

/// Return the minimum element of `items`, or `None` if `items` is empty.
std::Option<T> min_elem<T>(T[] items) {
    if (items.length == 0) {
        return none<T>();
    }
    T best = items[0];
    for (int i = 1; i < items.length; i += 1) {
        if (items[i] < best) {
            best = items[i];
        }
    }
    return some(best);
}

/// Return the maximum element of `items`, or `None` if `items` is empty.
std::Option<T> max_elem<T>(T[] items) {
    if (items.length == 0) {
        return none<T>();
    }
    T best = items[0];
    for (int i = 1; i < items.length; i += 1) {
        if (best < items[i]) {
            best = items[i];
        }
    }
    return some(best);
}
