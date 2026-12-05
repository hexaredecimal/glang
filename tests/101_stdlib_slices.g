import std.prelude;
import std.container.list;
import std.io.print;

int sum_slice(int[] s) {
    int total = 0;
    for (int x : s) {
        total += x;
    }
    return total;
}

int sum_const_slice(const int[] s) {
    int total = 0;
    for (int i = 0; i < s.length; i = i + 1) {
        total += s[i];
    }
    return total;
}

T sum_generic<T>(T[] s) {
    T acc = 0 as T;
    for (int i = 0; i < s.length; i = i + 1) {
        acc += s[i];
    }
    return acc;
}

void scale_slice(int[] s, int factor) {
    for (int i = 0; i < s.length; i = i + 1) {
        s[i] *= factor;
    }
}

int[] make_heap_slice() {
    return [4, 5, 6];
}

int match_slice(int[] s) {
    return switch (s) {
        case [10, 20] -> 1;
        case [4, 5, 6] -> 2;
        default -> 0;
    };
}

int main() {
    int[5] arr = [10, 20, 30, 40, 50];

    // Slicing fixed array with all range forms
    int[] s1 = arr[1..4];
    int[] s2 = arr[..3];
    int[] s3 = arr[2..];
    int[] s4 = arr[..];
    if (s1.length != 3 || s1[0] != 20 || s1[2] != 40) { return 1; }
    if (s2.length != 3 || s2[0] != 10 || s2[2] != 30) { return 2; }
    if (s3.length != 3 || s3[0] != 30 || s3[2] != 50) { return 3; }
    if (s4.length != 5 || sum_slice(s4) != 150) { return 4; }

    // Sub-slicing a Slice<T>
    int[] sub1 = s4[1..3];
    int[] sub2 = s1[1..];
    int[] sub3 = s1[..2];
    if (sub1.length != 2 || sub1[0] != 20 || sub1[1] != 30) { return 5; }
    if (sub2.length != 2 || sub2[0] != 30 || sub2[1] != 40) { return 6; }
    if (sub3.length != 2 || sub3[0] != 20 || sub3[1] != 30) { return 7; }

    // Mutating through a slice updates underlying array
    sub1[0] = 200;
    sub1[1] += 5;
    if (arr[1] != 200 || arr[2] != 35) { return 8; }
    arr[1] = 20;
    arr[2] = 30;

    // Fixed array -> Slice<T> conversion and in-place mutation
    int[4] mut_arr = [1, 2, 3, 4];
    scale_slice(mut_arr, 10);
    if (mut_arr[0] != 10 || mut_arr[3] != 40) { return 9; }

    int[] decayed = mut_arr;
    if (decayed.length != 4 || decayed[2] != 30) { return 10; }

    // Slice<T> -> pointer decay & casts & std.slice constructors
    int* p1 = decayed;
    int* p2 = decayed as int*;
    int* p3 = to_pointer(decayed);
    if (p1[1] != 20 || p2[2] != 30 || p3[3] != 40) { return 11; }

    Slice<int> manual = from_ptr(p1 + 1, 2);
    if (manual.length != 2 || manual[0] != 20 || manual[1] != 30) { return 12; }
    Slice<int> empty_slice = Slice<int>::new(nullptr, 0);
    if (empty_slice.length != 0 || empty_slice.data != nullptr) { return 13; }

    // Array literals as slices (local, arg, return, empty)
    int[] lit = [7, 8, 9];
    if (lit.length != 3 || sum_generic<int>(lit) != 24) { return 14; }
    int[] empty_lit = [];
    if (empty_lit.length != 0 || sum_slice(empty_lit) != 0) { return 15; }
    int[] ret_slice = make_heap_slice();
    if (ret_slice.length != 3 || ret_slice[1] != 5) { return 16; }

    // Slice equality ([[infix_operator]] == / !=) and switch
    int[] eq_a = [10, 20];
    int[] eq_b = arr[..2];
    int[] eq_c = [10, 99];
    if (!(eq_a == eq_b) || eq_a != eq_b) { return 17; }
    if (eq_a == eq_c || !(eq_a != eq_c)) { return 18; }
    if (match_slice(eq_a) != 1 || match_slice(ret_slice) != 2 || match_slice(eq_c) != 0) {
        return 19;
    }

    // Const element slice reads & Slice<int> -> Slice<const int>
    const int[] cs1 = [1, 2, 3];
    const int[] cs2 = arr[1..3];
    if (sum_const_slice(cs1) != 6 || sum_const_slice(arr) != 150 || cs2[0] != 20) {
        return 20;
    }

    // Structural binding on slice
    auto (b0, b1) = eq_a;
    if (b0 != 10 || b1 != 20) { return 21; }

    // Bool runtime-sized slice and array literal
    int n = 3;
    bool[n] dyn_bools;
    dyn_bools[1] = true;
    bool[] bool_lit = [true, false, true];
    if (dyn_bools[0] || !dyn_bools[1] || !bool_lit[2]) { return 22; }

    // List::as_slice integration
    List<int> list = List<int>::new();
    list.push(11);
    list.push(22);
    list.push(33);
    int[] list_view = list.as_slice();
    if (sum_slice(list_view) != 66 || list_view[1] != 22) { return 23; }

    // HashMap with Slice<int> key
    int[int[]] map = [:];
    map[eq_a] = 123;
    auto (found_val, ok) = map[arr[..2]];
    if (!ok || found_val != 123) { return 24; }

    println("PASS 101");
    return 0;
}
