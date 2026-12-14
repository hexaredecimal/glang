import std.prelude;
import std.option;
import std.unicode.utf8;
import std.binary.core;

/// Return the index of the first occurrence of byte `b` in `s`, or `None`.
std::Option<int> std::binary::index_byte(uchar[] s, uchar b) {
    for (int i = 0; i < s.length; i += 1) {
        if (s[i] == b) {
            return some(i);
        }
    }
    return none<int>();
}

/// Return the index of the last occurrence of byte `b` in `s`, or `None`.
std::Option<int> std::binary::last_index_byte(uchar[] s, uchar b) {
    int i = s.length - 1;
    while (i >= 0) {
        if (s[i] == b) {
            return some(i);
        }
        i -= 1;
    }
    return none<int>();
}

/// Return the index of the first instance of `sep` in `s`, or `None`.
std::Option<int> std::binary::index(uchar[] s, uchar[] sep) {
    int n = sep.length;
    if (n == 0) {
        return some(0);
    }
    if (n == 1) {
        return std::binary::index_byte(s, sep[0]);
    }
    if (n > s.length) {
        return none<int>();
    }
    uchar first = sep[0];
    int limit = s.length - n;
    for (int i = 0; i <= limit; i += 1) {
        if (s[i] == first && std::binary::equal(s[i..i + n], sep)) {
            return some(i);
        }
    }
    return none<int>();
}

/// Return the index of the last instance of `sep` in `s`, or `None`.
std::Option<int> std::binary::last_index(uchar[] s, uchar[] sep) {
    int n = sep.length;
    if (n == 0) {
        return some(s.length);
    }
    if (n == 1) {
        return std::binary::last_index_byte(s, sep[0]);
    }
    if (n > s.length) {
        return none<int>();
    }
    uchar first = sep[0];
    int i = s.length - n;
    while (i >= 0) {
        if (s[i] == first && std::binary::equal(s[i..i + n], sep)) {
            return some(i);
        }
        i -= 1;
    }
    return none<int>();
}

/// Report whether `subslice` is within `b`.
bool std::binary::contains(uchar[] b, uchar[] subslice) =>
    is_some(std::binary::index(b, subslice));

/// Count the number of non-overlapping instances of `sep` in `s`.
int std::binary::count(uchar[] s, uchar[] sep) {
    if (sep.length == 0) {
        return std::unicode::utf8::rune_count(s) + 1;
    }
    int n = 0;
    int pos = 0;
    while (pos <= s.length) {
        std::Option<int> idx = std::binary::index(s[pos..s.length], sep);
        if (is_none(idx)) {
            break;
        }
        n += 1;
        pos += unwrap_option(idx) + sep.length;
    }
    return n;
}

/// Slice `s` around the first instance of `sep`, returning `(before, after)` or `None`.
std::Option<(uchar[], uchar[])> std::binary::cut(uchar[] s, uchar[] sep) {
    std::Option<int> idx = std::binary::index(s, sep);
    if (is_none(idx)) {
        return none<(uchar[], uchar[])>();
    }
    int pos = unwrap_option(idx);
    return some((s[0..pos], s[pos + sep.length..s.length]));
}

/// Strip `prefix` from `s`, returning `None` if `s` does not begin with `prefix`.
std::Option<uchar[]> std::binary::cut_prefix(uchar[] s, uchar[] prefix) {
    if (!std::binary::has_prefix(s, prefix)) {
        return none<uchar[]>();
    }
    return some(s[prefix.length..s.length]);
}

/// Strip `suffix` from `s`, returning `None` if `s` does not end with `suffix`.
std::Option<uchar[]> std::binary::cut_suffix(uchar[] s, uchar[] suffix) {
    if (!std::binary::has_suffix(s, suffix)) {
        return none<uchar[]>();
    }
    return some(s[0..s.length - suffix.length]);
}
