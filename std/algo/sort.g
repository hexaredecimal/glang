import std.prelude;
import std.option;
import std.string;

/// Pure Glang sorting, binary search, and slice algorithms modeled on Go's `slices` and `sort`.
struct std::algo::sort {}

void swap_at<T>(T[] items, int i, int j) {
    T tmp = items[i];
    items[i] = items[j];
    items[j] = tmp;
}

int max_depth(int n) {
    int depth = 0;
    int m = n;
    while (m > 0) {
        depth += 1;
        m = m >> 1;
    }
    return depth * 2;
}

void insertion_sort<T>(T[] items, int lo, int hi) {
    for (int i = lo + 1; i < hi; i += 1) {
        int j = i;
        while (j > lo && items[j] < items[j - 1]) {
            swap_at(items, j, j - 1);
            j -= 1;
        }
    }
}

void sift_down<T>(T[] items, int lo, int hi, int first) {
    int root = lo;
    while (true) {
        int child = 2 * root + 1;
        if (child >= hi) {
            break;
        }
        if (child + 1 < hi && items[first + child] < items[first + child + 1]) {
            child += 1;
        }
        if (!(items[first + root] < items[first + child])) {
            return;
        }
        swap_at(items, first + root, first + child);
        root = child;
    }
}

void heap_sort<T>(T[] items, int lo, int hi) {
    int first = lo;
    int count = hi - lo;
    int i = (count - 1) / 2;
    while (i >= 0) {
        sift_down(items, i, count, first);
        i -= 1;
    }
    int end = count - 1;
    while (end > 0) {
        swap_at(items, first, first + end);
        sift_down(items, 0, end, first);
        end -= 1;
    }
}

void median_of_three<T>(T[] items, int a, int b, int c) {
    if (items[b] < items[a]) {
        swap_at(items, b, a);
    }
    if (items[c] < items[b]) {
        swap_at(items, c, b);
        if (items[b] < items[a]) {
            swap_at(items, b, a);
        }
    }
}

int partition<T>(T[] items, int lo, int hi) {
    int mid = lo + (hi - lo) / 2;
    median_of_three(items, lo, mid, hi - 1);
    T pivot = items[mid];
    swap_at(items, mid, hi - 1);
    int store = lo;
    for (int i = lo; i < hi - 1; i += 1) {
        if (items[i] < pivot) {
            swap_at(items, store, i);
            store += 1;
        }
    }
    swap_at(items, store, hi - 1);
    return store;
}

void intro_sort<T>(T[] items, int lo, int hi, int limit) {
    int a = lo;
    int b = hi;
    int depth = limit;
    while (b - a > 16) {
        if (depth == 0) {
            heap_sort(items, a, b);
            return;
        }
        depth -= 1;
        int p = partition(items, a, b);
        if (p - a < b - (p + 1)) {
            intro_sort(items, a, p, depth);
            a = p + 1;
        } else {
            intro_sort(items, p + 1, b, depth);
            b = p;
        }
    }
    insertion_sort(items, a, b);
}

/// Sort `items` in ascending order using IntroSort (O(n log n) worst-case).
void sort<T>(T[] items) {
    if (items.length <= 1) {
        return;
    }
    intro_sort(items, 0, items.length, max_depth(items.length));
}

/// Sort `items` in descending order.
void sort_desc<T>(T[] items) {
    sort(items);
    reverse(items);
}

/// Report whether `items` is sorted in non-decreasing order.
bool is_sorted<T>(T[] items) {
    for (int i = 1; i < items.length; i += 1) {
        if (items[i] < items[i - 1]) {
            return false;
        }
    }
    return true;
}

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

void insertion_sort_by<T>(T[] items, int lo, int hi, bool (*less)(T, T)) {
    for (int i = lo + 1; i < hi; i += 1) {
        int j = i;
        while (j > lo && less(items[j], items[j - 1])) {
            swap_at(items, j, j - 1);
            j -= 1;
        }
    }
}

void sift_down_by<T>(T[] items, int lo, int hi, int first, bool (*less)(T, T)) {
    int root = lo;
    while (true) {
        int child = 2 * root + 1;
        if (child >= hi) {
            break;
        }
        if (child + 1 < hi && less(items[first + child], items[first + child + 1])) {
            child += 1;
        }
        if (!less(items[first + root], items[first + child])) {
            return;
        }
        swap_at(items, first + root, first + child);
        root = child;
    }
}

void heap_sort_by<T>(T[] items, int lo, int hi, bool (*less)(T, T)) {
    int first = lo;
    int count = hi - lo;
    int i = (count - 1) / 2;
    while (i >= 0) {
        sift_down_by(items, i, count, first, less);
        i -= 1;
    }
    int end = count - 1;
    while (end > 0) {
        swap_at(items, first, first + end);
        sift_down_by(items, 0, end, first, less);
        end -= 1;
    }
}

int partition_by<T>(T[] items, int lo, int hi, bool (*less)(T, T)) {
    int mid = lo + (hi - lo) / 2;
    if (less(items[mid], items[lo])) { swap_at(items, mid, lo); }
    if (less(items[hi - 1], items[mid])) {
        swap_at(items, hi - 1, mid);
        if (less(items[mid], items[lo])) { swap_at(items, mid, lo); }
    }
    T pivot = items[mid];
    swap_at(items, mid, hi - 1);
    int store = lo;
    for (int i = lo; i < hi - 1; i += 1) {
        if (less(items[i], pivot)) {
            swap_at(items, store, i);
            store += 1;
        }
    }
    swap_at(items, store, hi - 1);
    return store;
}

void intro_sort_by<T>(T[] items, int lo, int hi, int limit, bool (*less)(T, T)) {
    int a = lo;
    int b = hi;
    int depth = limit;
    while (b - a > 16) {
        if (depth == 0) {
            heap_sort_by(items, a, b, less);
            return;
        }
        depth -= 1;
        int p = partition_by(items, a, b, less);
        if (p - a < b - (p + 1)) {
            intro_sort_by(items, a, p, depth, less);
            a = p + 1;
        } else {
            intro_sort_by(items, p + 1, b, depth, less);
            b = p;
        }
    }
    insertion_sort_by(items, a, b, less);
}

/// Sort `items` in place using custom comparator `less(a, b)`.
void sort_by<T>(T[] items, bool (*less)(T, T)) {
    if (items.length <= 1) {
        return;
    }
    intro_sort_by(items, 0, items.length, max_depth(items.length), less);
}

/// Report whether `items` is sorted according to `less(a, b)`.
bool is_sorted_by<T>(T[] items, bool (*less)(T, T)) {
    for (int i = 1; i < items.length; i += 1) {
        if (less(items[i], items[i - 1])) {
            return false;
        }
    }
    return true;
}

/// Stable merge sort using comparator `less(a, b)`.
void sort_stable_by<T>(T[] items, bool (*less)(T, T)) {
    int n = items.length;
    if (n <= 1) {
        return;
    }
    if (n <= 16) {
        insertion_sort_by(items, 0, n, less);
        return;
    }
    T[] scratch = [];
    for (int i = 0; i < n; i += 1) {
        scratch = __go_append(scratch, items[i]);
    }
    int width = 16;
    for (int start = 0; start < n; start += width) {
        int end = start + width;
        if (end > n) {
            end = n;
        }
        insertion_sort_by(items, start, end, less);
    }
    while (width < n) {
        int left = 0;
        while (left < n) {
            int mid = left + width;
            if (mid > n) {
                mid = n;
            }
            int right = left + 2 * width;
            if (right > n) {
                right = n;
            }
            int i = left;
            int j = mid;
            int k = left;
            while (i < mid && j < right) {
                if (less(items[j], items[i])) {
                    scratch[k] = items[j];
                    j += 1;
                } else {
                    scratch[k] = items[i];
                    i += 1;
                }
                k += 1;
            }
            while (i < mid) {
                scratch[k] = items[i];
                i += 1;
                k += 1;
            }
            while (j < right) {
                scratch[k] = items[j];
                j += 1;
                k += 1;
            }
            for (int m = left; m < right; m += 1) {
                items[m] = scratch[m];
            }
            left += 2 * width;
        }
        width = width * 2;
    }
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

bool str_less(std::string a, std::string b) =>
    std::string::compare(a, b) < 0;

int str_cmp(std::string a, std::string b) =>
    std::string::compare(a, b);

/// Sort a slice of strings in ascending lexicographical byte order.
void sort_strings(std::string[] items) {
    sort_by(items, str_less);
}

/// Report whether a slice of strings is sorted in ascending order.
bool is_sorted_strings(std::string[] items) =>
    is_sorted_by(items, str_less);

/// Search a sorted string slice for `target`, returning `Some(index)` or `None`.
std::Option<int> binary_search_strings(std::string[] items, std::string target) =>
    binary_search_by(items, target, str_cmp);

/// Reverse the elements of `items` in place.
void reverse<T>(T[] items) {
    int left = 0;
    int right = items.length - 1;
    while (left < right) {
        swap_at(items, left, right);
        left += 1;
        right -= 1;
    }
}

/// Return a copy of slice `items`.
T[] clone<T>(T[] items) {
    T[] out = [];
    for (int i = 0; i < items.length; i += 1) {
        out = __go_append(out, items[i]);
    }
    return out;
}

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
    T[] out = [];
    for (int i = 0; i < items.length; i += 1) {
        if (out.length == 0 || !__go_equal(out[out.length - 1], items[i])) {
            out = __go_append(out, items[i]);
        }
    }
    return out;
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
