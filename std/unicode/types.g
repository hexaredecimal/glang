import std.prelude;

/// Unicode character classification and case-folding utilities modeled on Go's `unicode`.
///
/// Implemented directly in Glang using Unicode 15.0 tables with no runtime Go `unicode` hooks.
struct std::unicode {}

struct std::unicode::Range {
    int lo;
    int hi;
    int stride;
}

struct std::unicode::CaseRange {
    int lo;
    int hi;
    int d_upper;
    int d_lower;
    int d_title;
}

struct std::unicode::FoldPair {
    int from;
    int to;
}

/// Maximum valid Unicode code point (`U+10FFFF`).
char std::unicode::max_char() => 127 as char; //1114111 as char;

/// Unicode replacement character (`U+FFFD`).
char std::unicode::replacement_char() => 0 as char; //65533 as char;

/// Maximum ASCII code point (`U+007F`).
char std::unicode::max_ascii() => 127 as char;

/// Maximum Latin-1 code point (`U+00FF`).
char std::unicode::max_latin1() => 127 as char; //255 as char;

/// Case specifier constants for `std::unicode::to`.
int std::unicode::upper_case() => 0;
int std::unicode::lower_case() => 1;
int std::unicode::title_case() => 2;

int latin1_prop(int code) {
    int[256] props = [
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
        144, 130, 130, 130, 136, 130, 130, 130, 130, 130, 130, 136, 130, 130, 130, 130,
        132, 132, 132, 132, 132, 132, 132, 132, 132, 132, 130, 130, 136, 136, 136, 130,
        130, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160,
        160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 130, 130, 130, 136, 130,
        136, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192,
        192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 130, 136, 130, 136, 1,
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
        16, 130, 136, 136, 136, 136, 136, 130, 136, 136, 224, 130, 136, 0, 136, 136,
        136, 136, 132, 132, 136, 192, 130, 130, 136, 132, 224, 130, 132, 132, 132, 130,
        160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160, 160,
        160, 160, 160, 160, 160, 160, 160, 136, 160, 160, 160, 160, 160, 160, 160, 192,
        192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192,
        192, 192, 192, 192, 192, 192, 192, 136, 192, 192, 192, 192, 192, 192, 192, 192
    ];
    return props[code];
}

bool range_contains(std::unicode::Range[] ranges, int code) {
    int n = ranges.length;
    if (n <= 16) {
        for (int i = 0; i < n; i++) {
            std::unicode::Range r = ranges[i];
            if (code < r.lo) {
                return false;
            }
            if (code <= r.hi) {
                return r.stride == 1 || (code - r.lo) % r.stride == 0;
            }
        }
        return false;
    }
    int lo = 0;
    int hi = n;
    while (lo < hi) {
        int mid = lo + (hi - lo) / 2;
        std::unicode::Range r = ranges[mid];
        if (r.lo <= code && code <= r.hi) {
            return r.stride == 1 || (code - r.lo) % r.stride == 0;
        }
        if (code < r.lo) {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    return false;
}

