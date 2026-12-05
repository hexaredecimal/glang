import std.container.array;

struct FixedBuf<T, const N: int> {
    T[N] items;
}

int sum_static<const N: int>(int[N] arr) {
    int total = 0;
    for (int i = 0; i < N; i += 1) {
        total += arr[i];
    }
    return total;
}

int get_const<const N: int>() => N;
bool get_flag<const B: bool>() => B;
char get_ch<const C: char>() => C;

int main() {
    // 1. Direct static array const generic deduction
    int[4] raw = [10, 20, 30, 40];
    int total = sum_static(raw);
    if (total != 100) { return 1; }

    // 2. Explicit const generic calls (int, negative int, bool, char)
    if (get_const<42>() != 42) { return 2; }
    if (get_const<-7>() != -7) { return 3; }
    if (!get_flag<true>()) { return 4; }
    if (get_flag<false>()) { return 5; }
    if (get_ch<'Z'>() != 'Z') { return 6; }

    // 3. Generic struct with const int parameter
    FixedBuf<int, 3> fb;
    fb.items[0] = 5;
    fb.items[1] = 6;
    fb.items[2] = 7;
    if (fb.items[0] + fb.items[1] + fb.items[2] != 18) { return 7; }

    // 4. std.container.array Array<T, const N: ulong>
    Array<int, 5> arr = Array<int, 5>::filled(9);
    if (arr.len() != (5 as ulong)) { return 8; }
    arr.set(2 as ulong, 99);
    if (arr.get(0 as ulong) != 9 || arr.get(2 as ulong) != 99) { return 9; }

    int iter_sum = 0;
    for (int v in &arr) {
        iter_sum += v;
    }
    if (iter_sum != 9 * 4 + 99) { return 10; }

    // 5. Ensure comparison operators '<' in expressions still parse normally
    int a = 3;
    int b = 5;
    if (a < 4 && b > 1) {
        return 0;
    }
    return 11;
}
