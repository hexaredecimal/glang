import std.io.print;
import std.container.array;
import std.container.list;
import std.string.string;
import std.memory.rc;

struct Item {
    int x;
    int y;
}

List<int> make_list() {
    List<int> out = List<int>::new();
    out.push(7);
    out.push(14);
    out.push(21);
    return out;
}

int read_const_arr(const int[3] a, int i) => a[i];
int read_const_array_struct(const Array<int, 3> a, int i) => a[i];
int read_const_list(const List<int> l, int i) => l[i];
char read_const_str(const String s, int i) => s[i];

int main() {
    // 1. Static C arrays T[N] via std.index
    int[3] raw = [10, 20, 30];
    raw[1] += 5;
    int* rp = &raw[2];
    *rp = 35;
    if (raw[0] != 10 || raw[1] != 25 || raw[2] != 35) { return 1; }
    if (read_const_arr(raw, 1) != 25) { return 2; }

    // 2. Generic Array<T, N>
    Array<int, 3> ga = Array<int, 3>::filled(4);
    ga[0] = 100;
    ga[2] += 10;
    int* gap = &ga[1];
    *gap = 50;
    if (ga[0] != 100 || ga[1] != 50 || ga[2] != 14) { return 3; }
    if (read_const_array_struct(ga, 0) != 100) { return 4; }

    // 3. List<T>
    List<Item> items = List<Item>::new();
    items.push(Item{x: 1, y: 2});
    items.push(Item{x: 3, y: 4});
    items[0].x = 42;
    Item* ip = &items[1];
    ip.y += 10;
    if (items[0].x != 42 || items[1].y != 14) { return 5; }
    if (make_list()[1] != 14) { return 6; }

    List<int> nums = make_list();
    if (read_const_list(nums, 2) != 21) { return 7; }

    // 4. String (SSO and heap COW preservation on read vs detach on write)
    String sso = String::from("abc");
    if (sso[0] != 'a' || sso[2] != 'c') { return 8; }
    sso[1] = 'Z';
    sso[0] += (1 as char);
    if (sso[0] != 'b' || sso[1] != 'Z' || read_const_str(sso, 2) != 'c') { return 9; }

    String big1 = String::from("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ");
    String big2 = big1;
    long before_read = use_count(&big1.storage.buffer);
    char ch = big2[5];
    long after_read = use_count(&big1.storage.buffer);
    if (ch != '5' || before_read != 2 || after_read != 2) { return 10; }
    big2[5] = 'X';
    if (big1[5] != '5' || big2[5] != 'X' || use_count(&big1.storage.buffer) != 1) { return 11; }

    // 5. Raw pointers & const char*
    const char* lit = "hello";
    if (lit[1] != 'e' || lit[4] != 'o') { return 12; }
    int* p = &raw[0];
    if (p[1] != 25 || p[2] != 35) { return 13; }

    // 6. Slices T[]
    int[] sl = raw[1..3];
    sl[0] = 77;
    if (raw[1] != 77 || sl[1] != 35) { return 14; }

    println("PASS 100");
    return 0;
}
