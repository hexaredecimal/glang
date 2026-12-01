import std.algo.prelude;
import std.math.ord;
import std.container.list;

type SortCallback<T> = bool (*fn)(T, T);

void insertion_sort_range<T>(T* data, int left, int right, SortCallback<T> fn) {
    for (int i = left + 1; i <= right; i = i + 1) {
        T key = data[i];
        int j = i - 1;
        while (j >= left && fn(key, data[j])) {
            data[j + 1] = data[j];
            j = j - 1;
        }
        data[j + 1] = key;
    }
}

void quicksort_range<T>(T* data, int left, int right, SortCallback<T> fn) {
    int low = left;
    int high = right;
    while (high - low > 16) {
        int mid = low + (high - low) / 2;
        if (fn(data[mid], data[low])) {
            T tmp = data[low];
            data[low] = data[mid];
            data[mid] = tmp;
        }
        if (fn(data[high], data[low])) {
            T tmp = data[low];
            data[low] = data[high];
            data[high] = tmp;
        }
        if (fn(data[mid], data[high])) {
            T tmp = data[mid];
            data[mid] = data[high];
            data[high] = tmp;
        }
        T pivot = data[high];
        int i = low - 1;
        for (int j = low; j < high; j = j + 1) {
            if (fn(data[j], pivot)) {
                i = i + 1;
                T tmp = data[i];
                data[i] = data[j];
                data[j] = tmp;
            }
        }
        int p = i + 1;
        T tmp = data[p];
        data[p] = data[high];
        data[high] = tmp;

        // Tail-call recurse on the smaller partition first to bound stack depth to O(log N).
        if (p - low < high - p) {
            if (low < p - 1) {
                quicksort_range(data, low, p - 1, fn);
            }
            low = p + 1;
        } else {
            if (p + 1 < high) {
                quicksort_range(data, p + 1, high, fn);
            }
            high = p - 1;
        }
    }
    if (high > low) {
        insertion_sort_range(data, low, high, fn);
    }
}

void std::algorithm::to_sorted<T>(T[] elements, SortCallback<T> fn) {
    if (elements.length <= 1) {
        return;
    }
    quicksort_range(&elements[0], 0, elements.length - 1, fn);
}

void std::algorithm::to_sorted<T>(T[] elements) =>
    elements.to_sorted() { T a, T b -> return a < b; }

void std::algorithm::to_sorted<T>(T[] elements, Ordering ord) {
    auto callback = switch (ord) {
        case Ordering::Lessthan -> { T a, T b -> return a < b; }
        case Ordering::Greaterthan -> { T a, T b -> return a > b; }
        case Ordering::Equal -> { T a, T b -> return a == b; }
    };
    std::algorithm::to_sorted(elements, callback);
}

/// Sort a `List<T>` in place using O(N log N) quicksort.
void std::algorithm::sort<T>(List<T>* elements, SortCallback<T> fn) {
    if (elements == nullptr || elements.length <= 1) {
        return;
    }
    quicksort_range(elements.data(), 0, elements.length - 1, fn);
}

void std::algorithm::sort<T>(List<T>* elements) {
    std::algorithm::sort(elements, { T a, T b -> return a < b; });
}

void std::algorithm::sort<T>(List<T>* elements, Ordering ord) {
    auto callback = switch (ord) {
        case Ordering::Lessthan -> { T a, T b -> return a < b; }
        case Ordering::Greaterthan -> { T a, T b -> return a > b; }
        case Ordering::Equal -> { T a, T b -> return a == b; }
    };
    std::algorithm::sort(elements, callback);
}

List<T> std::algorithm::to_sorted<T>(List<T> elements, SortCallback<T> fn) {
    auto result = elements.clone();
    std::algorithm::sort(&result, fn);
    return result;
}

List<T> std::algorithm::to_sorted<T>(List<T> elements) =>
    elements.to_sorted() { T a, T b -> return a < b; }

List<T> std::algorithm::to_sorted<T>(List<T> elements, Ordering ord) {
    auto callback = switch (ord) {
        case Ordering::Lessthan -> { T a, T b -> return a < b; }
        case Ordering::Greaterthan -> { T a, T b -> return a > b; }
        case Ordering::Equal -> { T a, T b -> return a == b; }
    };
    return std::algorithm::to_sorted(elements, callback);
}

bool std::algorithm::is_sorted<T>(T[] elements) {
    for (int i = 1; i < elements.length; i = i + 1) {
        if (elements[i] < elements[i - 1]) {
            return false;
        }
    }
    return true;
}

bool std::algorithm::is_sorted<T>(List<T> elements) {
    for (int i = 1; i < elements.length; i = i + 1) {
        if (elements[i] < elements[i - 1]) {
            return false;
        }
    }
    return true;
}

void sort<T>(List<T>* elements, SortCallback<T> fn) => std::algorithm::sort(elements, fn);
void sort<T>(List<T>* elements) => std::algorithm::sort(elements);
void sort<T>(List<T>* elements, Ordering ord) => std::algorithm::sort(elements, ord);
bool is_sorted<T>(T[] elements) => std::algorithm::is_sorted(elements);
bool is_sorted<T>(List<T> elements) => std::algorithm::is_sorted(elements);

List<T> to_sorted<T>(List<T> elements, SortCallback<T> fn) => std::algorithm::to_sorted<T>(elements, fn);
List<T> to_sorted<T>(List<T> elements) => std::algorithm::to_sorted<T>(elements);
List<T> to_sorted<T>(List<T> elements, Ordering ord) => std::algorithm::to_sorted<T>(elements, ord);
