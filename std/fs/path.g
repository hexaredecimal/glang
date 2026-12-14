import std.prelude;
import std.string;
import std.binary;
import std.unicode.utf8;
import std.option;
import std.result;
import std.env;

/// Pure Glang cross-platform filesystem path manipulation modeled on Go's
/// `path/filepath` and Rust's `std::path`.
///
/// Supports both POSIX (`/` separator) and Windows (`\` separator, drive letters,
/// UNC shares, and device paths) with zero Go `filepath` dependencies.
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

uchar ascii_to_upper_byte(uchar c) {
    int b = c as int;
    if (b >= 97 && b <= 122) {
        return (b - 32) as uchar;
    }
    return c;
}

bool win_equal_fold(std::string a, std::string b) {
    if (a.length != b.length) {
        return false;
    }
    for (int i = 0; i < a.length; i += 1) {
        if (ascii_to_upper_byte(a[i]) != ascii_to_upper_byte(b[i])) {
            return false;
        }
    }
    return true;
}

bool same_word(std::string a, std::string b) {
    if (std::env::is_windows()) {
        return win_equal_fold(a, b);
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
        } else if (ascii_to_upper_byte(pc) != ascii_to_upper_byte(sc)) {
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
    uchar[] out = [];
    int r = 0;
    int dotdot = 0;

    if (rooted) {
        out = __go_append(out, sep);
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
            if (out.length > dotdot) {
                int w = out.length - 1;
                while (w > dotdot && !std::fs::path::is_path_separator(out[w])) {
                    w -= 1;
                }
                out = out[0..w];
            } else if (!rooted) {
                if (out.length > 0) {
                    out = __go_append(out, sep);
                }
                out = __go_append(out, 46 as uchar);
                out = __go_append(out, 46 as uchar);
                dotdot = out.length;
            }
            continue;
        }
        if ((rooted && out.length != 1) || (!rooted && out.length != 0)) {
            out = __go_append(out, sep);
        }
        while (r < n && !std::fs::path::is_path_separator(rest[r])) {
            out = __go_append(out, rest[r]);
            r += 1;
        }
    }

    if (out.length == 0) {
        out = __go_append(out, 46 as uchar);
    }

    // Windows postClean: prevent relative paths from turning into drive-relative or device paths.
    if (std::env::is_windows() && vol_len == 0) {
        bool need_dot_prefix = false;
        for (int i = 0; i < out.length; i += 1) {
            if (std::fs::path::is_path_separator(out[i])) {
                break;
            }
            if ((out[i] as int) == 58) {
                need_dot_prefix = true;
                break;
            }
        }
        if (need_dot_prefix) {
            uchar[] prefixed = [46 as uchar, sep];
            for (int i = 0; i < out.length; i += 1) {
                prefixed = __go_append(prefixed, out[i]);
            }
            out = prefixed;
        } else if (out.length >= 3 && std::fs::path::is_path_separator(out[0]) &&
                   (out[1] as int) == 63 && (out[2] as int) == 63) {
            uchar[] prefixed = [sep, 46 as uchar];
            for (int i = 0; i < out.length; i += 1) {
                prefixed = __go_append(prefixed, out[i]);
            }
            out = prefixed;
        }
    }

    return std::fs::path::from_slash(vol + std::binary::from_bytes(out));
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
        if (win_equal_fold(base, "CON") || win_equal_fold(base, "PRN") ||
            win_equal_fold(base, "AUX") || win_equal_fold(base, "NUL")) {
            return true;
        }
    }
    if (base.length == 4) {
        std::string head = base[0..3];
        int last = base[3] as int;
        if ((win_equal_fold(head, "COM") || win_equal_fold(head, "LPT")) && last >= 49 && last <= 57) {
            return true;
        }
    }
    if (win_equal_fold(base, "CONIN$") || win_equal_fold(base, "CONOUT$")) {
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

/// Join any number of path elements into a single cleaned path.
std::string std::fs::path::join_all(std::string[] elems) {
    int first_non_empty = -1;
    for (int i = 0; i < elems.length; i += 1) {
        if (elems[i].length > 0) {
            first_non_empty = i;
            break;
        }
    }
    if (first_non_empty < 0) {
        return "";
    }

    if (!std::env::is_windows()) {
        std::string combined = join(elems[first_non_empty..elems.length], "/");
        return std::fs::path::clean(combined);
    }

    // Windows join preserves drive-letter / UNC semantics (Go filepath.join).
    std::string acc = elems[first_non_empty];
    uchar sep = std::fs::path::separator();
    for (int i = first_non_empty + 1; i < elems.length; i += 1) {
        std::string e = elems[i];
        if (e.length == 0) {
            continue;
        }
        if (acc.length == 2 && (acc[1] as int) == 58) {
            acc = acc + e;
        } else {
            uchar last = acc[acc.length - 1];
            if (std::fs::path::is_path_separator(last)) {
                acc = acc + e;
            } else {
                acc = acc + "\\" + e;
            }
        }
    }
    // Note: if acc is e.g. `\\?\c:` or `\\host\share`, Clean handles it accurately.
    return std::fs::path::clean(acc);
}

/// Join `left` and `right` with the platform path separator.
std::string std::fs::path::join(std::string left, std::string right) =>
    std::fs::path::join_all([left, right]);

/// Split `path` immediately following the final path separator into `(dir, file)`.
(std::string, std::string) std::fs::path::split(std::string path) {
    int vol_len = std::fs::path::volume_name_len(path);
    int i = path.length - 1;
    while (i >= vol_len && !std::fs::path::is_path_separator(path[i])) {
        i -= 1;
    }
    return (path[0..i + 1], path[i + 1..path.length]);
}

/// Split a path list joined by the OS-specific `list_separator` (`:` or `;`).
std::string[] std::fs::path::split_list(std::string path) {
    std::string[] list = [];
    if (path.length == 0) {
        return list;
    }
    if (!std::env::is_windows()) {
        return split(path, ":");
    }
    // Windows splitList honors double-quoted entries containing ';'
    int start = 0;
    bool quote = false;
    for (int i = 0; i < path.length; i += 1) {
        int c = path[i] as int;
        if (c == 34) {
            quote = !quote;
        } else if (c == 59 && !quote) {
            list = __go_append(list, replace(path[start..i], "\"", ""));
            start = i + 1;
        }
    }
    list = __go_append(list, replace(path[start..path.length], "\"", ""));
    return list;
}

/// Return the final element of `path`.
///
/// The result is `"."` for an empty path and the separator for a root path.
std::string std::fs::path::file_name(std::string path) {
    if (path.length == 0) {
        return ".";
    }
    while (path.length > 0 && std::fs::path::is_path_separator(path[path.length - 1])) {
        path = path[0..path.length - 1];
    }
    std::string stripped = path[std::fs::path::volume_name_len(path)..path.length];
    int i = stripped.length - 1;
    while (i >= 0 && !std::fs::path::is_path_separator(stripped[i])) {
        i -= 1;
    }
    if (i >= 0) {
        stripped = stripped[i + 1..stripped.length];
    }
    if (stripped.length == 0) {
        return std::env::path_separator_str();
    }
    return stripped;
}

/// Go-style alias for `file_name`.
std::string std::fs::path::base(std::string path) =>
    std::fs::path::file_name(path);

/// Return all but the final element of `path`.
std::string std::fs::path::parent(std::string path) {
    std::string vol = std::fs::path::volume_name(path);
    int i = path.length - 1;
    while (i >= vol.length && !std::fs::path::is_path_separator(path[i])) {
        i -= 1;
    }
    std::string dir = std::fs::path::clean(path[vol.length..i + 1]);
    if (dir == "." && vol.length > 2) {
        return vol;
    }
    return vol + dir;
}

/// Go-style alias for `parent`.
std::string std::fs::path::dir(std::string path) =>
    std::fs::path::parent(path);

/// Return the filename extension of `path`, including the leading dot (or `""`).
std::string std::fs::path::extension(std::string path) {
    int i = path.length - 1;
    while (i >= 0 && !std::fs::path::is_path_separator(path[i])) {
        if ((path[i] as int) == 46) {
            return path[i..path.length];
        }
        i -= 1;
    }
    return "";
}

/// Go-style alias for `extension`.
std::string std::fs::path::ext(std::string path) =>
    std::fs::path::extension(path);

/// Return the filename of `path` without its final extension.
std::string std::fs::path::stem(std::string path) {
    std::string name = std::fs::path::file_name(path);
    if (name == "." || name == "/" || name == "\\") {
        return name;
    }
    std::string e = std::fs::path::extension(name);
    if (e.length == 0) {
        return name;
    }
    return name[0..name.length - e.length];
}

/// Return `path` with its extension replaced by `new_ext` (leading dot optional).
std::string std::fs::path::with_extension(std::string path, std::string new_ext) {
    std::string e = std::fs::path::extension(path);
    std::string root = path[0..path.length - e.length];
    if (new_ext.length == 0) {
        return root;
    }
    if ((new_ext[0] as int) == 46) {
        return root + new_ext;
    }
    return root + "." + new_ext;
}

/// Return an absolute representation of `path`, joining relative paths with the current working directory.
std::Result<std::string> std::fs::path::abs(std::string path) {
    if (std::fs::path::is_absolute(path)) {
        return ok(std::fs::path::clean(path));
    }
    std::Result<std::string> wd = std::env::cwd();
    if (is_error(wd)) {
        return err<std::string>(unwrap_errorwd));
    }
    return ok(std::fs::path::join(unwrap(wd), path));
}

/// Return a relative path that is lexically equivalent to `targpath` when joined to `basepath`.
std::Result<std::string> std::fs::path::rel(std::string basepath, std::string targpath) {
    std::string base_vol = std::fs::path::volume_name(basepath);
    std::string targ_vol = std::fs::path::volume_name(targpath);
    std::string base = std::fs::path::clean(basepath);
    std::string targ = std::fs::path::clean(targpath);
    if (same_word(targ, base)) {
        return ok(".");
    }
    base = base[base_vol.length..base.length];
    targ = targ[targ_vol.length..targ.length];
    std::string sep_str = std::env::path_separator_str();
    if (base == ".") {
        base = "";
    } else if (base == "" && std::fs::path::volume_name_len(base_vol) > 2) {
        base = sep_str;
    }

    uchar sep = std::fs::path::separator();
    bool base_slashed = base.length > 0 && base[0] == sep;
    bool targ_slashed = targ.length > 0 && targ[0] == sep;
    if (base_slashed != targ_slashed || !same_word(base_vol, targ_vol)) {
        return err<std::string>("filepath::rel: cannot make target relative to base");
    }

    int bl = base.length;
    int tl = targ.length;
    int b0 = 0;
    int bi = 0;
    int t0 = 0;
    int ti = 0;
    while (true) {
        while (bi < bl && base[bi] != sep) {
            bi += 1;
        }
        while (ti < tl && targ[ti] != sep) {
            ti += 1;
        }
        if (!same_word(targ[t0..ti], base[b0..bi])) {
            break;
        }
        if (bi < bl) {
            bi += 1;
        }
        if (ti < tl) {
            ti += 1;
        }
        b0 = bi;
        t0 = ti;
    }

    if (base[b0..bi] == "..") {
        return err<std::string>("filepath::rel: cannot traverse above base");
    }

    if (b0 != bl) {
        int seps = 0;
        for (int i = b0; i < bl; i += 1) {
            if (base[i] == sep) {
                seps += 1;
            }
        }
        std::string res = "..";
        for (int i = 0; i < seps; i += 1) {
            res = res + sep_str + "..";
        }
        if (t0 != tl) {
            res = res + sep_str + targ[t0..tl];
        }
        return ok(res);
    }

    return ok(targ[t0..tl]);
}

std::Result<(char, std::string)> glob_get_esc(std::string chunk) {
    if (chunk.length == 0 || (chunk[0] as int) == 45 || (chunk[0] as int) == 93) {
        return err<(char, std::string)>("syntax error in pattern");
    }
    if ((chunk[0] as int) == 92 && !std::env::is_windows()) {
        chunk = chunk[1..chunk.length];
        if (chunk.length == 0) {
            return err<(char, std::string)>("syntax error in pattern");
        }
    }
    auto d = std::unicode::utf8::decode_rune_in_string(chunk);
    if ((d.0 == std::unicode::utf8::rune_error() && d.1 == 1) || d.1 == 0) {
        return err<(char, std::string)>("syntax error in pattern");
    }
    std::string rem = chunk[d.1..chunk.length];
    if (rem.length == 0) {
        return err<(char, std::string)>("syntax error in pattern");
    }
    return ok((d.0, rem));
}

std::Result<(std::string, bool)> glob_match_chunk(std::string chunk, std::string s) {
    bool failed = false;
    uchar sep = std::fs::path::separator();
    while (chunk.length > 0) {
        if (!failed && s.length == 0) {
            failed = true;
        }
        int c0 = chunk[0] as int;
        if (c0 == 91) {
            char r = 0 as char;
            if (!failed) {
                auto ds = std::unicode::utf8::decode_rune_in_string(s);
                r = ds.0;
                s = s[ds.1..s.length];
            }
            chunk = chunk[1..chunk.length];
            bool negated = false;
            if (chunk.length > 0 && (chunk[0] as int) == 94) {
                negated = true;
                chunk = chunk[1..chunk.length];
            }
            bool matched = false;
            int nrange = 0;
            while (true) {
                if (chunk.length > 0 && (chunk[0] as int) == 93 && nrange > 0) {
                    chunk = chunk[1..chunk.length];
                    break;
                }
                std::Result<(char, std::string)> r_lo = glob_get_esc(chunk);
                if (is_error(r_lo)) {
                    return err<(std::string, bool)>(unwrap_errorr_lo));
                }
                auto lo_pair = unwrap(r_lo);
                char lo = lo_pair.0;
                chunk = lo_pair.1;
                char hi = lo;
                if ((chunk[0] as int) == 45) {
                    std::Result<(char, std::string)> r_hi = glob_get_esc(chunk[1..chunk.length]);
                    if (is_error(r_hi)) {
                        return err<(std::string, bool)>(unwrap_errorr_hi));
                    }
                    auto hi_pair = unwrap(r_hi);
                    hi = hi_pair.0;
                    chunk = hi_pair.1;
                }
                if (lo <= r && r <= hi) {
                    matched = true;
                }
                nrange += 1;
            }
            if (matched == negated) {
                failed = true;
            }
        } else if (c0 == 63) {
            if (!failed) {
                if (s[0] == sep) {
                    failed = true;
                }
                auto ds = std::unicode::utf8::decode_rune_in_string(s);
                s = s[ds.1..s.length];
            }
            chunk = chunk[1..chunk.length];
        } else if (c0 == 92 && !std::env::is_windows()) {
            chunk = chunk[1..chunk.length];
            if (chunk.length == 0) {
                return err<(std::string, bool)>("syntax error in pattern");
            }
            if (!failed) {
                if (chunk[0] != s[0]) {
                    failed = true;
                }
                s = s[1..s.length];
            }
            chunk = chunk[1..chunk.length];
        } else {
            if (!failed) {
                if (chunk[0] != s[0]) {
                    failed = true;
                }
                s = s[1..s.length];
            }
            chunk = chunk[1..chunk.length];
        }
    }
    if (failed) {
        return ok(("", false));
    }
    return ok((s, true));
}

/// Report whether `name` matches the shell filename `pattern` (`*`, `?`, `[a-z]`).
std::Result<bool> std::fs::path::match(std::string pattern, std::string name) {
    uchar sep = std::fs::path::separator();
    std::string sep_str = std::env::path_separator_str();
    std::string pat = pattern;
    std::string s = name;
    while (pat.length > 0) {
        bool star = false;
        while (pat.length > 0 && (pat[0] as int) == 42) {
            pat = pat[1..pat.length];
            star = true;
        }
        bool inrange = false;
        int i = 0;
        while (i < pat.length) {
            int ch = pat[i] as int;
            if (ch == 92 && !std::env::is_windows()) {
                if (i + 1 < pat.length) {
                    i += 1;
                }
            } else if (ch == 91) {
                inrange = true;
            } else if (ch == 93) {
                inrange = false;
            } else if (ch == 42 && !inrange) {
                break;
            }
            i += 1;
        }
        std::string chunk = pat[0..i];
        pat = pat[i..pat.length];

        if (star && chunk.length == 0) {
            return ok(!contains(s, sep_str));
        }

        std::Result<(std::string, bool)> m = glob_match_chunk(chunk, s);
        if (is_error(m)) {
            return err<bool>(unwrap_errorm));
        }
        auto mp = unwrap(m);
        if (mp.1 && (mp.0.length == 0 || pat.length > 0)) {
            s = mp.0;
            continue;
        }

        if (star) {
            bool matched_via_star = false;
            int idx = 0;
            while (idx < s.length && s[idx] != sep) {
                std::Result<(std::string, bool)> m2 = glob_match_chunk(chunk, s[idx + 1..s.length]);
                if (is_error(m2)) {
                    return err<bool>(unwrap_errorm2));
                }
                auto mp2 = unwrap(m2);
                if (mp2.1) {
                    if (pat.length == 0 && mp2.0.length > 0) {
                        idx += 1;
                        continue;
                    }
                    s = mp2.0;
                    matched_via_star = true;
                    break;
                }
                idx += 1;
            }
            if (matched_via_star) {
                continue;
            }
        }
        return ok(false);
    }
    return ok(s.length == 0);
}

/// Join two paths: `left / right`.
[[infix_operator]]
std::string `/`(std::string left, std::string right) =>
    std::fs::path::join(left, right);
