import std.prelude;
import std.container.list;
import std.option;
import std.string.string;

struct std::args {}

[[private, extern]]
(int, char**) __args_get();

/// Return the raw `(argc, argv)` command-line argument tuple captured at program entry.
(int, char**) std::args::get() => __args_get();

/// Return the process command-line arguments as a `List<const char*>`.
List<const char*> std::args::as_list() {
    auto (argc, argv) = std::args::get();
    List<const char*> result = List<const char*>::new();
    if (argc <= 0 || argv == nullptr) {
        return result;
    }
    result.reserve(argc);
    for (int i = 0; i < argc; i = i + 1) {
        result.push(argv[i] as const char*);
    }
    return result;
}

/// Return the number of command-line arguments (`argc`).
int std::args::count() {
    auto (argc, argv) = std::args::get();
    if (argc < 0 || argv == nullptr) {
        return 0;
    }
    return argc;
}

/// Return the argument at `index`, or `std::none()` if out of bounds.
std::Option<const char*> std::args::at(int index) {
    auto (argc, argv) = std::args::get();
    if (argv == nullptr || index < 0 || index >= argc) {
        return std::none();
    }
    return std::some(argv[index] as const char*);
}

/// Return the argument list as owned `String` values.
List<String> std::args::as_strings() {
    auto raw = std::args::as_list();
    List<String> result = List<String>::with_capacity(raw.length);
    for (int i = 0; i < raw.length; i = i + 1) {
        result.push(String::from(raw[i]));
    }
    return result;
}
