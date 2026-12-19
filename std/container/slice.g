import std.prelude;
import std.container.list;

struct std::slice {}

std::List<T> to_list(T[] slice) {
    auto res = std::List<T>::new();
    for (auto s: slice) {
        res.push_back(s);
    }
    return res;
}

