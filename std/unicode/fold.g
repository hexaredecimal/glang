import std.prelude;
import std.unicode.types;
import std.unicode.casing;

/// Iterate over Unicode code points equivalent to `r` under simple case folding.
char std::unicode::simple_fold(char r) {
    int code = r as int;
    if (code < 0 || code > 1114111) {
        return r;
    }
    if (code < 128) {
        int[128] ascii_fold = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
            16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
            32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47,
            48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63,
            64, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111,
            112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 91, 92, 93, 94, 95,
            96, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 8490, 76, 77, 78, 79,
            80, 81, 82, 383, 84, 85, 86, 87, 88, 89, 90, 123, 124, 125, 126, 127
        ];
        return ascii_fold[code] as char;
    }
    std::unicode::FoldPair[] orbit = [
        std::unicode::FoldPair{from: 75, to: 107},
        std::unicode::FoldPair{from: 83, to: 115},
        std::unicode::FoldPair{from: 107, to: 8490},
        std::unicode::FoldPair{from: 115, to: 383},
        std::unicode::FoldPair{from: 181, to: 924},
        std::unicode::FoldPair{from: 197, to: 229},
        std::unicode::FoldPair{from: 223, to: 7838},
        std::unicode::FoldPair{from: 229, to: 8491},
        std::unicode::FoldPair{from: 304, to: 304},
        std::unicode::FoldPair{from: 305, to: 305},
        std::unicode::FoldPair{from: 383, to: 83},
        std::unicode::FoldPair{from: 452, to: 453},
        std::unicode::FoldPair{from: 453, to: 454},
        std::unicode::FoldPair{from: 454, to: 452},
        std::unicode::FoldPair{from: 455, to: 456},
        std::unicode::FoldPair{from: 456, to: 457},
        std::unicode::FoldPair{from: 457, to: 455},
        std::unicode::FoldPair{from: 458, to: 459},
        std::unicode::FoldPair{from: 459, to: 460},
        std::unicode::FoldPair{from: 460, to: 458},
        std::unicode::FoldPair{from: 497, to: 498},
        std::unicode::FoldPair{from: 498, to: 499},
        std::unicode::FoldPair{from: 499, to: 497},
        std::unicode::FoldPair{from: 837, to: 921},
        std::unicode::FoldPair{from: 914, to: 946},
        std::unicode::FoldPair{from: 917, to: 949},
        std::unicode::FoldPair{from: 920, to: 952},
        std::unicode::FoldPair{from: 921, to: 953},
        std::unicode::FoldPair{from: 922, to: 954},
        std::unicode::FoldPair{from: 924, to: 956},
        std::unicode::FoldPair{from: 928, to: 960},
        std::unicode::FoldPair{from: 929, to: 961},
        std::unicode::FoldPair{from: 931, to: 962},
        std::unicode::FoldPair{from: 934, to: 966},
        std::unicode::FoldPair{from: 937, to: 969},
        std::unicode::FoldPair{from: 946, to: 976},
        std::unicode::FoldPair{from: 949, to: 1013},
        std::unicode::FoldPair{from: 952, to: 977},
        std::unicode::FoldPair{from: 953, to: 8126},
        std::unicode::FoldPair{from: 954, to: 1008},
        std::unicode::FoldPair{from: 956, to: 181},
        std::unicode::FoldPair{from: 960, to: 982},
        std::unicode::FoldPair{from: 961, to: 1009},
        std::unicode::FoldPair{from: 962, to: 963},
        std::unicode::FoldPair{from: 963, to: 931},
        std::unicode::FoldPair{from: 966, to: 981},
        std::unicode::FoldPair{from: 969, to: 8486},
        std::unicode::FoldPair{from: 976, to: 914},
        std::unicode::FoldPair{from: 977, to: 1012},
        std::unicode::FoldPair{from: 981, to: 934},
        std::unicode::FoldPair{from: 982, to: 928},
        std::unicode::FoldPair{from: 1008, to: 922},
        std::unicode::FoldPair{from: 1009, to: 929},
        std::unicode::FoldPair{from: 1012, to: 920},
        std::unicode::FoldPair{from: 1013, to: 917},
        std::unicode::FoldPair{from: 1042, to: 1074},
        std::unicode::FoldPair{from: 1044, to: 1076},
        std::unicode::FoldPair{from: 1054, to: 1086},
        std::unicode::FoldPair{from: 1057, to: 1089},
        std::unicode::FoldPair{from: 1058, to: 1090},
        std::unicode::FoldPair{from: 1066, to: 1098},
        std::unicode::FoldPair{from: 1074, to: 7296},
        std::unicode::FoldPair{from: 1076, to: 7297},
        std::unicode::FoldPair{from: 1086, to: 7298},
        std::unicode::FoldPair{from: 1089, to: 7299},
        std::unicode::FoldPair{from: 1090, to: 7300},
        std::unicode::FoldPair{from: 1098, to: 7302},
        std::unicode::FoldPair{from: 1122, to: 1123},
        std::unicode::FoldPair{from: 1123, to: 7303},
        std::unicode::FoldPair{from: 7296, to: 1042},
        std::unicode::FoldPair{from: 7297, to: 1044},
        std::unicode::FoldPair{from: 7298, to: 1054},
        std::unicode::FoldPair{from: 7299, to: 1057},
        std::unicode::FoldPair{from: 7300, to: 7301},
        std::unicode::FoldPair{from: 7301, to: 1058},
        std::unicode::FoldPair{from: 7302, to: 1066},
        std::unicode::FoldPair{from: 7303, to: 1122},
        std::unicode::FoldPair{from: 7304, to: 42570},
        std::unicode::FoldPair{from: 7776, to: 7777},
        std::unicode::FoldPair{from: 7777, to: 7835},
        std::unicode::FoldPair{from: 7835, to: 7776},
        std::unicode::FoldPair{from: 7838, to: 223},
        std::unicode::FoldPair{from: 8126, to: 837},
        std::unicode::FoldPair{from: 8486, to: 937},
        std::unicode::FoldPair{from: 8490, to: 75},
        std::unicode::FoldPair{from: 8491, to: 197},
        std::unicode::FoldPair{from: 42570, to: 42571},
        std::unicode::FoldPair{from: 42571, to: 7304}
    ];
    int lo = 0;
    int hi = orbit.length;
    while (lo < hi) {
        int mid = lo + (hi - lo) / 2;
        if (orbit[mid].from < code) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    if (lo < orbit.length && orbit[lo].from == code) {
        return orbit[lo].to as char;
    }
    char lower = std::unicode::to_lower(r);
    if (lower != r) {
        return lower;
    }
    return std::unicode::to_upper(r);
}

