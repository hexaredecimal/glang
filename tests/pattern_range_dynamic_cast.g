import std.any;
import std.assert;
import std.fmt;
import std.print;
import std.algo.lazy;

struct Foo {
    int id;
}

struct FooBar {
    int a;
    int b;
}

struct Nested {
    FooBar inner;
    std::string tag;
}

union Shape {
    Foo,
    FooBar,
    int,
    std::string
}

enum Color {
    Red,
    Green,
    Blue
}

int get_sum(int start, int end) => (start .. end).to_lazy().sum();

std::string classify_any(std::any expr) => switch (expr) {
    case Foo -> "Its a foo"
    case FooBar{int a, int b} -> std::format("A FooBar with {} and {}", a, b)
    case [] -> "Empty"
    case [1, 2, 3, a, 5] -> std::format("Not Empty, 4th element {}", a)
    case [head, ...rest] -> std::format("Head {} len {}", head, rest.length)
    case (10, y) -> std::format("Tuple with 10 and {}", y)
    case 100..200 -> "In range 100..200"
    case "hello" -> "Greeting"
    case int n -> std::format("Other int {}", n)
    default -> "Unknown"
};

std::string classify_slice(int[] xs) => switch (xs) {
    case [] -> "Empty"
    case [1, 2, 3, a, 5] -> std::format("Not Empty, 4th element {}", a)
    case [first, ...rest] -> std::format("First {} rest {}", first, rest.length)
    default -> "Other"
};

std::string classify_union(Shape s) => switch (s) {
    case Foo -> "Union Foo"
    case FooBar{int a, int b} -> std::format("Union FooBar({},{})", a, b)
    case 1..10 -> "Union small int"
    case int x -> std::format("Union int {}", x)
    case std::string text -> std::format("Union string {}", text)
    default -> "Union other"
};

int main() {
    // 1. Universal pattern matching on std::any, structs, arrays, slices, tuples, ranges, enums, unions
    std::any a_foo = Foo{id: 7};
    std::any a_fb = FooBar{a: 10, b: 20};
    std::any a_empty = [];
    int[5] fixed5 = [1, 2, 3, 42, 5];
    std::any a_match5 = fixed5;
    int[3] fixed3 = [9, 8, 7];
    std::any a_rest = fixed3;
    std::any a_tup = (10, 99);
    std::any a_rng = 150;
    std::any a_str = "hello";
    std::any a_int = 777;
    std::any a_dbl = 3.14;

    assert(classify_any(a_foo) == "Its a foo", "any type-only Foo");
    assert(classify_any(a_fb) == "A FooBar with 10 and 20", "any struct destructuring FooBar");
    assert(classify_any(a_empty) == "Empty", "any empty array pattern");
    assert(classify_any(a_match5) == "Not Empty, 4th element 42", "any 5-element array pattern");
    assert(classify_any(a_rest) == "Head 9 len 2", "any array rest pattern");
    assert(classify_any(a_tup) == "Tuple with 10 and 99", "any tuple pattern");
    assert(classify_any(a_rng) == "In range 100..200", "any range pattern");
    assert(classify_any(a_str) == "Greeting", "any string value pattern");
    assert(classify_any(a_int) == "Other int 777", "any typed int binding");
    assert(classify_any(a_dbl) == "Unknown", "any default fallback");

    // 2. Looping over an array of std::any and switching on elements
    std::any[] items = [
        Foo{id: 1},
        FooBar{a: 3, b: 4},
        [],
        [1, 2, 3, 404, 5],
        "hello",
        125
    ];
    std::string[6] expected = [
        "Its a foo",
        "A FooBar with 3 and 4",
        "Empty",
        "Not Empty, 4th element 404",
        "Greeting",
        "In range 100..200"
    ];
    int idx = 0;
    for (auto item : items) {
        std::string got = switch (item) {
            case Foo -> "Its a foo"
            case FooBar{int a, int b} -> std::format("A FooBar with {} and {}", a, b)
            case [] -> "Empty"
            case [1, 2, 3, a, 5] -> std::format("Not Empty, 4th element {}", a)
            case "hello" -> "Greeting"
            case 100..200 -> "In range 100..200"
            default -> "Unknown"
        };
        assert(got == expected[idx], std::format("loop any[{}] mismatch: {}", idx, got));
        idx += 1;
    }
    assert(idx == 6, "iterated all 6 any items");

    // 3. Direct slice and fixed-array pattern matching
    int[] empty_slice = [];
    int[] match_slice = [1, 2, 3, 88, 5];
    int[] other_slice = [7, 8, 9];
    assert(classify_slice(empty_slice) == "Empty", "slice empty");
    assert(classify_slice(match_slice) == "Not Empty, 4th element 88", "slice 5-elem match");
    assert(classify_slice(other_slice) == "First 7 rest 2", "slice head+rest");

    std::string fixed_res = switch (fixed5) {
        case [] -> "Empty"
        case [1, 2, 3, a, 5] -> std::format("Fixed 4th {}", a)
        default -> "No"
    };
    assert(fixed_res == "Fixed 4th 42", "fixed array switch");

    // 4. Direct struct, named field, nested struct, tuple, enum, and union pattern matching
    FooBar direct_fb = FooBar{a: 5, b: 9};
    std::string direct_fb_res = switch (direct_fb) {
        case FooBar{a: 5, b: val} -> std::format("Matched a=5 b={}", val)
        case FooBar{int a, int b} -> std::format("Other {},{}", a, b)
        default -> "none"
    };
    assert(direct_fb_res == "Matched a=5 b=9", "named field struct pattern");

    Nested nested = Nested{inner: FooBar{a: 11, b: 22}, tag: "ok"};
    int nested_sum = switch (nested) {
        case Nested{FooBar{int x, int y}, "ok"} -> x + y
        default -> -1
    };
    assert(nested_sum == 33, "nested struct destructuring");

    auto pair = (4, 6);
    int pair_res = switch (pair) {
        case (4, b) -> b * 10
        default -> 0
    };
    assert(pair_res == 60, "tuple pattern matching");

    Color c = Color::Green;
    std::string color_name = switch (c) {
        default -> "other"
        case Color::Red -> "red"
        case Color::Green -> "green"
    };
    assert(color_name == "green", "enum switch with default first");

    Shape u1 = Foo{id: 1};
    Shape u2 = FooBar{a: 6, b: 7};
    Shape u3 = 5;
    Shape u4 = 99;
    Shape u5 = "hi";
    assert(classify_union(u1) == "Union Foo", "union Foo");
    assert(classify_union(u2) == "Union FooBar(6,7)", "union FooBar destructure");
    assert(classify_union(u3) == "Union small int", "union int range");
    assert(classify_union(u4) == "Union int 99", "union int binding");
    assert(classify_union(u5) == "Union string hi", "union string binding");

    // 5. Infix range operator (..) -> std::range, range slicing, lazy sequences, and iteration
    auto r = 1..5;
    assert(r.start == 1 && r.end == 5, "std::range fields");

    auto arr = [1, 2, 3, 4, 5];
    auto slice = arr[1..5];
    assert(slice.length == 4, "arr[1..5] length");
    assert(slice[0] == 2 && slice[1] == 3 && slice[2] == 4 && slice[3] == 5, "arr[1..5] elements");

    auto slice_from_var = arr[r];
    assert(slice_from_var.length == 4 && slice_from_var[0] == 2 && slice_from_var[3] == 5, "arr[r] slicing");

    auto open_tail = arr[2..];
    auto open_head = arr[..3];
    assert(open_tail.length == 3 && open_tail[0] == 3, "arr[2..] open tail");
    assert(open_head.length == 3 && open_head[2] == 3, "arr[..3] open head");

    std::string word = "hello world";
    assert(word[0..5] == "hello", "string range slicing");
    assert(word[6..11] == "world", "string range slicing tail");

    // Lazy sequence sum via (start .. end).to_lazy().sum()
    assert(get_sum(1, 6) == 15, "lazy range sum 1..6 == 15");
    assert(get_sum(0, 10) == 45, "lazy range sum 0..10 == 45");
    assert((1..5).to_lazy().map({ int x -> x * x }).sum() == 30, "lazy range map + sum");

    int loop_sum = 0;
    for (int i : 1..5) {
        loop_sum += i;
    }
    assert(loop_sum == 10, "for-each over std::range");

    // 6. std::dynamic_cast<T> + if-declarations
    bool matched_foo_bare = false;
    if (std::dynamic_cast<Foo>(a_foo)) {
        matched_foo_bare = true;
    }
    assert(matched_foo_bare, "if (std::dynamic_cast<Foo>(a_foo)) true");

    bool matched_wrong_bare = false;
    if (std::dynamic_cast<FooBar>(a_foo)) {
        matched_wrong_bare = true;
    }
    assert(!matched_wrong_bare, "if (std::dynamic_cast<FooBar>(a_foo)) false");

    int extracted_id = 0;
    if (auto foo = std::dynamic_cast<Foo>(a_foo)) {
        extracted_id = foo.id;
    }
    assert(extracted_id == 7, "if (auto foo = std::dynamic_cast<Foo>(a_foo))");

    // Verify if-declaration scoping allows reusing same name in subsequent if
    int extracted_fb = 0;
    if (auto foo = std::dynamic_cast<FooBar>(a_fb)) {
        extracted_fb = foo.a + foo.b;
    }
    assert(extracted_fb == 30, "if (auto foo = std::dynamic_cast<FooBar>(a_fb))");

    // dynamic_cast returning nullptr on mismatch
    auto bad_cast = std::dynamic_cast<FooBar>(a_foo);
    assert(bad_cast == nullptr, "failed dynamic_cast returns nullptr");

    // dynamic_cast on tagged union
    int union_fb_sum = 0;
    if (auto fb = std::dynamic_cast<FooBar>(u2)) {
        union_fb_sum = fb.a * fb.b;
    }
    assert(union_fb_sum == 42, "dynamic_cast on tagged union");

    // dynamic_cast on pointer (preserves identity and handles nullptr)
    Foo orig = Foo{id: 55};
    Foo* orig_ptr = &orig;
    std::any boxed_ptr = orig_ptr;
    if (auto p = std::dynamic_cast<Foo>(boxed_ptr)) {
        p.id = 99;
    }
    assert(orig.id == 99, "dynamic_cast on boxed pointer preserves pointer identity");

    Foo* null_foo = nullptr;
    assert(std::dynamic_cast<Foo>(null_foo) == nullptr, "dynamic_cast on typed nullptr returns nullptr");

    // Value-returning if-declaration expression
    int val_if = if (auto fb = std::dynamic_cast<FooBar>(a_fb)) {
        yield fb.a + fb.b;
    } else {
        yield -1;
    };
    assert(val_if == 30, "value-returning if-declaration");

    std::println("All pattern matching, std::range, and dynamic_cast tests passed!");
    return 0;
}
