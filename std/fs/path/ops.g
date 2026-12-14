import std.prelude;
import std.container.list;
import std.string;
import std.result;
import std.env;
import std.fs.path.core;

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

    std::string acc = elems[first_non_empty];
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
    std::List<std::string> list = std::List<std::string>::new();
    if (path.length == 0) {
        return as_slice(&list);
    }
    if (!std::env::is_windows()) {
        return split(path, ":");
    }
    int start = 0;
    bool quote = false;
    for (int i = 0; i < path.length; i += 1) {
        int c = path[i] as int;
        if (c == 34) {
            quote = !quote;
        } else if (c == 59 && !quote) {
            push(&list, replace(path[start..i], "\"", ""));
            start = i + 1;
        }
    }
    push(&list, replace(path[start..path.length], "\"", ""));
    return as_slice(&list);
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
        return err<std::string>(unwrap_error(wd));
    }
    return ok(std::fs::path::join(unwrap(wd), path));
}

/// Return a relative path that is lexically equivalent to `targpath` when joined to `basepath`.
std::Result<std::string> std::fs::path::rel(std::string basepath, std::string targpath) {
    std::string base_vol = std::fs::path::volume_name(basepath);
    std::string targ_vol = std::fs::path::volume_name(targpath);
    std::string base = std::fs::path::clean(basepath);
    std::string targ = std::fs::path::clean(targpath);
    if (std::fs::path::same_word(targ, base)) {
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
    if (base_slashed != targ_slashed || !std::fs::path::same_word(base_vol, targ_vol)) {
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
        if (!std::fs::path::same_word(targ[t0..ti], base[b0..bi])) {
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

/// Join two paths: `left / right`.
[[infix_operator]]
std::string `/`(std::string left, std::string right) =>
    std::fs::path::join(left, right);
