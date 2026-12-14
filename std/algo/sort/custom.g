import std.prelude;
import std.container.list;
import std.string;
import std.algo.sort.order;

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
    std::List<T> scratch_list = std::List<T>::from_slice(items);
    T[] scratch = as_slice(&scratch_list);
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

bool str_less(std::string a, std::string b) =>
    std::string::compare(a, b) < 0;

/// Sort a slice of strings in ascending lexicographical byte order.
void sort_strings(std::string[] items) {
    sort_by(items, str_less);
}

/// Report whether a slice of strings is sorted in ascending order.
bool is_sorted_strings(std::string[] items) =>
    is_sorted_by(items, str_less);
