import std.prelude;
import std.io.print;
import std.container.list;
import std.string.string;

void test_variadic_auto<T...>(T... args) {
    for (auto n: args) {
        println("arg: {}", n);
    }
}

void test_variadic_typed<T...>(T... args) {
    for (int i: args) {
        println("int arg: {}", i);
    }
}

void test_list() {
    List<int> list = List<int>::new();
    list.push_back(10);
    list.push_back(20);
    list.push_back(30);

    for (auto n: list) {
        println("list item: {}", n);
    }

    for (int i: list) {
        println("typed list item: {}", i);
    }

    for (auto x: list.iter()) {
        println("iterator direct: {}", x);
    }
}

void test_string() {
    String s = String::from("Glang");
    for (auto c: s) {
        println("char: {}", c);
    }

    for (char c: s) {
        println("typed char: {}", c);
    }
}

void test_slice() {
    int[4] arr = [1, 2, 3, 4];
    for (auto x: arr) {
        println("arr item: {}", x);
    }
}

void main() {
    test_variadic_auto(1, "hello", 3.14, true);
    test_variadic_typed(100, 200, 300);
    test_list();
    test_string();
    test_slice();
    println("All range-for tests passed!");
}
