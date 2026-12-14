import std.prelude;
import std.container.list;
import std.string;
import std.binary;
import std.env;

/// Pure Glang cross-platform filesystem path manipulation modeled on Go's
/// `path/filepath` and Rust's `std::path`.
struct std::fs::path {}

/// Return the platform-native path separator byte (`'\\'` on Windows, `'/'` elsewhere).
uchar std::fs::path::separator() {
    if (std::env::is_windows()) {
        return 92 as uchar;
    }
    return 47 as uchar;
}

/// Return the platform-native path list separator byte (`';'` on Windows, `':'` elsewhere).
uchar std::fs::path::list_separator() {
    if (std::env::is_windows()) {
        return 59 as uchar;
    }
    return 58 as uchar;
}

/// Report whether byte `c` is a directory separator on the current platform.
bool std::fs::path::is_path_separator(uchar c) {
    int b = c as int;
    if (b == 47) {
        return true;
    }
    if (std::env::is_windows() && b == 92) {
        return true;
    }
    return false;
}

uchar std::fs::path::ascii_upper_byte(uchar c) {
    int b = c as int;
    if (b >= 97 && b <= 122) {
        return (b - 32) as uchar;
    }
    return c;
}

bool std::fs::path::win_equal_fold(std::string a, std::string b) {
    if (a.length != b.length) {
        return false;
    }
    for (int i = 0; i < a.length; i += 1) {
        if (std::fs::path::ascii_upper_byte(a[i]) != std::fs::path::ascii_upper_byte(b[i])) {
            return false;
        }
    }
    return true;
}

bool std::fs::path::same_word(std::string a, std::string b) {
    if (std::env::is_windows()) {
        return std::fs::path::win_equal_fold(a, b);
    }
    return a == b;
}

bool path_has_prefix_fold(std::string s, std::string prefix) {
    if (s.length < prefix.length) {
        return false;
    }
    for (int i = 0; i < prefix.length; i += 1) {
        uchar pc = prefix[i];
        uchar sc = s[i];
        if (std::fs::path::is_path_separator(pc)) {
            if (!std::fs::path::is_path_separator(sc)) {
                return false;
            }
        } else if (std::fs::path::ascii_upper_byte(pc) != std::fs::path::ascii_upper_byte(sc)) {
            return false;
        }
    }
    if (s.length > prefix.length && !std::fs::path::is_path_separator(s[prefix.length])) {
        return false;
    }
    return true;
}

int unc_len(std::string path, int prefix_len) {
    int count = 0;
    for (int i = prefix_len; i < path.length; i += 1) {
        if (std::fs::path::is_path_separator(path[i])) {
            count += 1;
            if (count == 2) {
                return i;
            }
        }
    }
    return path.length;
}

/// Return the byte length of the leading volume name in `path` (always `0` on POSIX).
int std::fs::path::volume_name_len(std::string path) {
    if (!std::env::is_windows()) {
        return 0;
    }
    if (path.length >= 2 && (path[1] as int) == 58) {
        return 2;
    }
    if (path.length == 0 || !std::fs::path::is_path_separator(path[0])) {
        return 0;
    }
    if (path_has_prefix_fold(path, "\\\\.\\UNC")) {
        return unc_len(path, 8);
    }
    if (path_has_prefix_fold(path, "\\\\.") || path_has_prefix_fold(path, "\\\\?") || path_has_prefix_fold(path, "\\??")) {
        if (path.length == 3) {
            return 3;
        }
        int i = 4;
        while (i < path.length && !std::fs::path::is_path_separator(path[i])) {
            i += 1;
        }
        return i;
    }
    if (path.length >= 2 && std::fs::path::is_path_separator(path[1])) {
        return unc_len(path, 2);
    }
    return 0;
}

/// Return the leading volume name of `path` (e.g. `"C:"` or `"\\\\host\\share"` on Windows).
std::string std::fs::path::volume_name(std::string path) {
    int n = std::fs::path::volume_name_len(path);
    return path[0..n];
}

std::string replace_byte(std::string s, uchar old_b, uchar new_b) {
    bool found = false;
    for (int i = 0; i < s.length; i += 1) {
        if (s[i] == old_b) {
            found = true;
            break;
        }
    }
    if (!found) {
        return s;
    }
    uchar[] buf = std::binary::to_bytes(s);
    for (int i = 0; i < buf.length; i += 1) {
        if (buf[i] == old_b) {
            buf[i] = new_b;
        }
    }
    return std::binary::from_bytes(buf);
}

/// Replace each platform path separator in `path` with `'/'`.
std::string std::fs::path::to_slash(std::string path) {
    uchar sep = std::fs::path::separator();
    if ((sep as int) == 47) {
        return path;
    }
    return replace_byte(path, sep, 47 as uchar);
}

/// Replace each `'/'` in `path` with the platform path separator.
std::string std::fs::path::from_slash(std::string path) {
    uchar sep = std::fs::path::separator();
    if ((sep as int) == 47) {
        return path;
    }
    return replace_byte(path, 47 as uchar, sep);
}

/// Return the shortest equivalent representation of `path` by lexical processing.
std::string std::fs::path::clean(std::string path) {
    std::string original = path;
    int vol_len = std::fs::path::volume_name_len(path);
    std::string vol = original[0..vol_len];
    std::string rest = path[vol_len..path.length];

    if (rest.length == 0) {
        if (vol_len > 1 && std::fs::path::is_path_separator(original[0]) && std::fs::path::is_path_separator(original[1])) {
            return std::fs::path::from_slash(original);
        }
        return original + ".";
    }

    uchar sep = std::fs::path::separator();
    bool rooted = std::fs::path::is_path_separator(rest[0]);
    int n = rest.length;
    std::List<uchar> out = std::List<uchar>::new();
    int r = 0;
    int dotdot = 0;

    if (rooted) {
        push(&out, sep);
        r = 1;
        dotdot = 1;
    }

    while (r < n) {
        if (std::fs::path::is_path_separator(rest[r])) {
            r += 1;
            continue;
        }
        if ((rest[r] as int) == 46 && (r + 1 == n || std::fs::path::is_path_separator(rest[r + 1]))) {
            r += 1;
            continue;
        }
        if ((rest[r] as int) == 46 && r + 1 < n && (rest[r + 1] as int) == 46 &&
            (r + 2 == n || std::fs::path::is_path_separator(rest[r + 2]))) {
            r += 2;
            if (length(&out) > dotdot) {
                int w = length(&out) - 1;
                while (w > dotdot && !std::fs::path::is_path_separator(out.items[w])) {
                    w -= 1;
                }
                truncate(&out, w);
            } else if (!rooted) {
                if (length(&out) > 0) {
                    push(&out, sep);
                }
                push(&out, 46 as uchar);
                push(&out, 46 as uchar);
                dotdot = length(&out);
            }
            continue;
        }
        if ((rooted && length(&out) != 1) || (!rooted && length(&out) != 0)) {
            push(&out, sep);
        }
        while (r < n && !std::fs::path::is_path_separator(rest[r])) {
            push(&out, rest[r]);
            r += 1;
        }
    }

    if (length(&out) == 0) {
        push(&out, 46 as uchar);
    }

    if (std::env::is_windows() && vol_len == 0) {
        bool need_dot_prefix = false;
        for (int i = 0; i < length(&out); i += 1) {
            if (std::fs::path::is_path_separator(out.items[i])) {
                break;
            }
            if ((out.items[i] as int) == 58) {
                need_dot_prefix = true;
                break;
            }
        }
        if (need_dot_prefix) {
            std::List<uchar> prefixed = std::List<uchar>::new();
            push(&prefixed, 46 as uchar);
            push(&prefixed, sep);
            extend_list(&prefixed, &out);
            out = prefixed;
        } else if (length(&out) >= 3 && std::fs::path::is_path_separator(out.items[0]) &&
                   (out.items[1] as int) == 63 && (out.items[2] as int) == 63) {
            std::List<uchar> prefixed = std::List<uchar>::new();
            push(&prefixed, sep);
            push(&prefixed, 46 as uchar);
            extend_list(&prefixed, &out);
            out = prefixed;
        }
    }

    return std::fs::path::from_slash(vol + std::binary::from_bytes(as_slice(&out)));
}

/// Report whether `path` is absolute.
bool std::fs::path::is_absolute(std::string path) {
    if (!std::env::is_windows()) {
        return path.length > 0 && (path[0] as int) == 47;
    }
    int v = std::fs::path::volume_name_len(path);
    if (v == 0) {
        return false;
    }
    if (path.length >= 2 && std::fs::path::is_path_separator(path[0]) && std::fs::path::is_path_separator(path[1])) {
        return true;
    }
    if (v >= path.length) {
        return false;
    }
    return std::fs::path::is_path_separator(path[v]);
}

bool is_reserved_windows_name(std::string name) {
    std::string base = name;
    for (int i = 0; i < base.length; i += 1) {
        int ch = base[i] as int;
        if (ch == 58 || ch == 46) {
            base = base[0..i];
            break;
        }
    }
    while (base.length > 0 && (base[base.length - 1] as int) == 32) {
        base = base[0..base.length - 1];
    }
    if (base.length == 3) {
        if (std::fs::path::win_equal_fold(base, "CON") || std::fs::path::win_equal_fold(base, "PRN") ||
            std::fs::path::win_equal_fold(base, "AUX") || std::fs::path::win_equal_fold(base, "NUL")) {
            return true;
        }
    }
    if (base.length == 4) {
        std::string head = base[0..3];
        int last = base[3] as int;
        if ((std::fs::path::win_equal_fold(head, "COM") || std::fs::path::win_equal_fold(head, "LPT")) && last >= 49 && last <= 57) {
            return true;
        }
    }
    if (std::fs::path::win_equal_fold(base, "CONIN$") || std::fs::path::win_equal_fold(base, "CONOUT$")) {
        return true;
    }
    return false;
}

/// Report whether `path` lexically refers to a file within the subtree of the base directory.
bool std::fs::path::is_local(std::string path) {
    if (path.length == 0 || std::fs::path::is_absolute(path)) {
        return false;
    }
    if (std::env::is_windows()) {
        if (std::fs::path::is_path_separator(path[0])) {
            return false;
        }
        if (contains(path, ":")) {
            return false;
        }
        int pos = 0;
        while (pos < path.length) {
            int next_sep = pos;
            while (next_sep < path.length && !std::fs::path::is_path_separator(path[next_sep])) {
                next_sep += 1;
            }
            std::string part = path[pos..next_sep];
            if (is_reserved_windows_name(part)) {
                return false;
            }
            pos = next_sep + 1;
        }
    }
    std::string cleaned = std::fs::path::clean(path);
    if (cleaned == "..") {
        return false;
    }
    std::string dotdot_sep = "..\\";
    if (!std::env::is_windows()) {
        dotdot_sep = "../";
    }
    if (has_prefix(cleaned, dotdot_sep)) {
        return false;
    }
    return true;
}
