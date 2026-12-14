import std.prelude;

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
