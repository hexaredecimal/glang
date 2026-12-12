import std.assert;
import std.any;
import std.string;
import std.iter;
import std.container.map;

struct Point {
    int x;
    int y;
}

struct Meters {
    double value;
}

struct Empty {}
union Choice { Empty, Point };
enum State { Waiting, Running, Finished }
type Count = int;

[[infix_operator]]
Point `+`(Point left, Point right) =>
    Point{left.x + right.x, left.y + right.y};

[[user_literal]]
Meters m(double value) => Meters{value: value};

T identity<T>(T value) => value;

int twice(int value) => value * 2;

void increment(int* value) {
    *value += 1;
}

void deferred_increment(int* value) {
    defer increment(value);
}

int sum_values(int initial, int ... values) {
    int total = initial;
    for (int value : values) {
        total += value;
    }
    return total;
}

int count_values(int initial, std::any ... values) =>
    initial + values.length;

ulong size_of<T>(T value) => sizeof(T);

int main() {
    int separated_decimal = 1_000;
    double decimal_fraction = 1.25;
    assert(separated_decimal == 1_000 && decimal_fraction == 1.25,
           "decimal literals and digit separators");
    Count alias_value = 10;
    char newline = '\n';
    Meters distance = 12.5m;
    assert(alias_value == 10 && newline == '\n' && distance.value == 12.5,
           "type alias, escaped character, and user-defined literal");
    assert(sizeof(int) == 4 && sizeof(char) == 4 && sizeof(bool) == 1,
           "sizeof primitive types");
    assert(sizeof(Point) >= 8 && sizeof(int[2]) == 8,
           "sizeof structs and fixed arrays");
    assert(sizeof(int*) > 0 && sizeof(int[]) > 0 &&
               sizeof((int, bool)) > 0 && size_of(42) == sizeof(int),
           "sizeof pointers, slices, tuples, and generic parameters");
    assert(sizeof(Choice) > 0 && sizeof(State) > 0 &&
               sizeof(int[std::string]) > 0 && sizeof(std::any) > 0 &&
               sizeof(std::string) > 0 && sizeof(int (*)(int)) > 0 &&
               sizeof(Count) == sizeof(int),
           "sizeof unions, enums, maps, any, and function pointers");

    int deferred_value = 0;
    deferred_increment(&deferred_value);
    assert(deferred_value == 1, "defer executes on scope exit");

    State state = State::Running;
    int state_code = switch (state) {
        case State::Waiting -> 0
        case State::Running -> 1
        case State::Finished -> 2
    };
    assert(state_code == 1, "enum switch expression");

    Point origin = Point{x: 1, y: 2};
    Point offset = Point{3, 4};
    Point translated = origin + offset;
    assert(translated.x == 4 && translated.y == 6,
           "custom infix operator and named fields");

    (int, bool) pair = (identity(42), true);
    assert(pair.0 == 42 && pair.1, "tuple values and numeric fields");

    int mutable_value = 5;
    int* mutable_pointer = &mutable_value;
    *mutable_pointer = 9;
    assert(mutable_value == 9, "pointer address and dereference");
    int* null_pointer = nullptr;
    assert(null_pointer == nullptr, "nullptr pointer comparison");

    int[4] fixed = [1, 2, 3, 4];
    int[] middle = fixed[1..3];
    assert(middle.length == 2 && middle[0] == 2 && middle[1] == 3,
           "fixed arrays, slices, and range slicing");

    int sum = 0;
    for (int value : fixed) {
        sum += value;
    }
    assert(sum == 10, "range-for iteration");

    int for_count = 0;
    for (int index = 0; index < 5; index += 1) {
        if (index == 1) {
            continue;
        }
        if (index == 4) {
            break;
        }
        for_count += 1;
    }
    assert(for_count == 3, "C-style for, break, and continue");

    int while_count = 0;
    while (while_count < 2) {
        while_count += 1;
    }
    int do_count = 0;
    do {
        do_count += 1;
    } while (do_count < 2);
    assert(while_count == 2 && do_count == 2, "while and do-while loops");

    int absolute = if (mutable_value < 0) {
        yield -mutable_value;
    } else {
        yield mutable_value;
    };
    assert(absolute == 9, "if expression");

    Choice choice = Point{7, 8};
    int choice_value = switch (choice) {
        case Empty{} -> 0
        case Point point -> point.x + point.y
    };
    assert(choice_value == 15, "tagged union pattern matching");

    int (*callback)(int) = twice;
    int (*variadic_callback)(int, ...) = count_values;
    assert(callback(6) == 12, "C-style function pointer");
    assert(sum_values(1, 2, 3, 4) == 10, "homogeneous variadic slice");
    assert(variadic_callback(5) == 5, "empty heterogeneous variadic slice");
    assert(variadic_callback(5, "text", true) == 7,
           "heterogeneous variadic slice");

    int bias = 4;
    auto add_bias = { int value -> value + bias; };
    assert(add_bias(3) == 7, "capturing lambda");

    int[std::string] scores = ["glang": 8];
    auto score_lookup = scores["glang"];
    assert(score_lookup.1 && score_lookup.0 == 8,
           "hashmap literal and (value, found) indexing");
    return 0;
}
