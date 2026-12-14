import std.prelude;
import std.low;
import std.option;
import std.result;
import std.container.list;
import std.binary;
import std.string;
import std.io.print;
import std.io.buffered;

/// Standard input/output utilities and stream helpers.
struct std::io {}

struct std::io::StdinByteResp {
    uchar b;
    bool eof;
    std::string error;
}

struct std::io::StdinBytesResp {
    uchar[] data;
    std::string error;
}

/// Read a single line from standard input (`stdin`), trimming trailing `\n` or `\r\n`.
///
/// Returns `Ok(None)` on EOF.
std::Result<std::Option<std::string>> std::io::read_line() {
    std::List<uchar> buf = std::List<uchar>::new();
    while (true) {
        auto resp = std::low::asm<std::io::StdinByteResp>(
            "func() std__io__StdinByteResp { var b [1]byte; n, err := os.Stdin.Read(b[:]); if n > 0 { return std__io__StdinByteResp{b: b[0]} }; if err != nil && err.Error() == \"EOF\" { return std__io__StdinByteResp{eof: true} }; if err != nil { return std__io__StdinByteResp{error: err.Error()} }; return std__io__StdinByteResp{eof: true} }()");
        if (!is_empty(resp.error)) {
            return err<std::Option<std::string>>(resp.error);
        }
        if (resp.eof) {
            if (is_empty(&buf)) {
                return ok(none<std::string>());
            }
            break;
        }
        if ((resp.b as int) == 10) {
            break;
        }
        push(&buf, resp.b);
    }
    int n = length(&buf);
    if (n > 0 && (buf.items[n - 1] as int) == 13) {
        truncate(&buf, n - 1);
    }
    return ok(some(std::binary::from_bytes(as_slice(&buf))));
}

/// Read all bytes from standard input (`stdin`) until EOF.
std::Result<uchar[]> std::io::read_stdin_bytes() {
    std::List<uchar> out = std::List<uchar>::new();
    while (true) {
        auto resp = std::low::asm<std::io::StdinBytesResp>(
            "func() std__io__StdinBytesResp { b := make([]uint8, 4096); n, err := os.Stdin.Read(b); if n > 0 { return std__io__StdinBytesResp{data: b[:n]} }; if err != nil && err.Error() != \"EOF\" { return std__io__StdinBytesResp{error: err.Error()} }; return std__io__StdinBytesResp{} }()");
        if (!is_empty(resp.error)) {
            return err<uchar[]>(resp.error);
        }
        if (resp.data.length == 0) {
            break;
        }
        extend(&out, resp.data);
    }
    return ok(as_slice(&out));
}

/// Read all text from standard input (`stdin`) until EOF.
std::Result<std::string> std::io::read_stdin() {
    std::Result<uchar[]> raw = std::io::read_stdin_bytes();
    if (is_error(raw)) {
        return err<std::string>(unwrap_error(raw));
    }
    return ok(std::binary::from_bytes(unwrap(raw)));
}

/// Write `text` directly to standard output (`stdout`).
std::Result<bool> std::io::write_stdout(std::string text) {
    std::string error = std::low::asm<std::string>(
        "func() string { _, err := os.Stdout.WriteString(text); if err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return err<bool>(error);
    }
    return ok(true);
}

/// Write `text` directly to standard error (`stderr`).
std::Result<bool> std::io::write_stderr(std::string text) {
    std::string error = std::low::asm<std::string>(
        "func() string { _, err := os.Stderr.WriteString(text); if err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return err<bool>(error);
    }
    return ok(true);
}
