import std.prelude;
import std.string;
import std.unicode.utf8;
import std.result;
import std.env;
import std.fs.path.core;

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
    auto d = std::unicode::utf8::decode_char_in_string(chunk);
    if ((d.0 == std::unicode::utf8::char_error() && d.1 == 1) || d.1 == 0) {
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
                auto ds = std::unicode::utf8::decode_char_in_string(s);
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
                    return err<(std::string, bool)>(unwrap_error(r_lo));
                }
                auto lo_pair = unwrap(r_lo);
                char lo = lo_pair.0;
                chunk = lo_pair.1;
                char hi = lo;
                if ((chunk[0] as int) == 45) {
                    std::Result<(char, std::string)> r_hi = glob_get_esc(chunk[1..chunk.length]);
                    if (is_error(r_hi)) {
                        return err<(std::string, bool)>(unwrap_error(r_hi));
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
                auto ds = std::unicode::utf8::decode_char_in_string(s);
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
            return err<bool>(unwrap_error(m));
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
                    return err<bool>(unwrap_error(m2));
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
