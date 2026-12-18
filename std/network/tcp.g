import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.string;
import std.convert;
import std.env;

/// Namespace marker for networking and Axum-inspired HTTP server primitives.
struct std::network {}

/// Helper result for listener binding at the Go socket boundary.
struct std::network::TcpListenRes {
    std::any raw;
    std::string addr;
    std::string error;
}

/// Helper result for accepting or dialing TCP connections.
struct std::network::TcpConnRes {
    std::any raw;
    std::string remote_addr;
    std::string local_addr;
    std::string error;
}

/// Helper result for non-blocking/chunked socket reads.
struct std::network::TcpReadRes {
    uchar[] data;
    bool eof;
    std::string error;
}

/// Helper result for socket writes.
struct std::network::TcpWriteRes {
    int count;
    std::string error;
}

/// An active bidirectional TCP byte stream backed by a runtime socket.
struct std::network::TcpStream {
    std::any raw;
    bool closed;
    std::string remote_addr;
    std::string local_addr;
}

/// A bound TCP socket listener waiting for incoming connections.
struct std::network::TcpListener {
    std::any raw;
    bool closed;
    std::string addr;
}

bool net_is_all_digits(std::string s) {
    if (is_empty(s)) {
        return false;
    }
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (ch < 48 || ch > 57) {
            return false;
        }
    }
    return true;
}

/// Normalize listen strings so bare ports (`"8080"`) or `"localhost:8080"` bind cleanly on IPv4/all interfaces.
std::string std::network::normalize_listen_addr(std::string addr) {
    std::string clean = std::string::trim(addr);
    if (is_empty(clean)) {
        return "127.0.0.1:8080";
    }
    if (net_is_all_digits(clean)) {
        return "127.0.0.1:" + clean;
    }
    if (std::string::has_prefix(clean, "localhost:")) {
        return "127.0.0.1:" + clean[10..clean.length];
    }
    if (clean == "localhost") {
        return "127.0.0.1:8080";
    }
    return clean;
}

/// Format an integer TCP port (e.g. `8080`) into a listen address (`"127.0.0.1:8080"`).
std::string std::network::addr_from_port(int port) =>
    "127.0.0.1:" + std::convert::format_int(port);

/// Resolve a user-configured listen address from `--port`, `--addr`, positional arg, or `PORT`/`GLANG_PORT`, falling back to `default_addr`.
std::string std::network::resolve_listen_addr(std::string default_addr) {
    std::string[] argv = std::env::args();
    for (int i = 1; i < argv.length; i += 1) {
        std::string a = argv[i];
        if ((a == "--port" || a == "-p") && i + 1 < argv.length) {
            return std::network::normalize_listen_addr(argv[i + 1]);
        }
        if (std::string::has_prefix(a, "--port=")) {
            return std::network::normalize_listen_addr(a[7..a.length]);
        }
        if ((a == "--addr" || a == "-a") && i + 1 < argv.length) {
            return std::network::normalize_listen_addr(argv[i + 1]);
        }
        if (std::string::has_prefix(a, "--addr=")) {
            return std::network::normalize_listen_addr(a[7..a.length]);
        }
        if (!std::string::has_prefix(a, "-") &&
            (net_is_all_digits(a) || std::string::contains(a, ":"))) {
            return std::network::normalize_listen_addr(a);
        }
    }
    std::string env_port = std::env::var_or("GLANG_PORT", "");
    if (is_empty(env_port)) {
        env_port = std::env::var_or("PORT", "");
    }
    if (!is_empty(env_port)) {
        return std::network::normalize_listen_addr(env_port);
    }
    return std::network::normalize_listen_addr(default_addr);
}

/// Bind and listen for incoming TCP connections on `addr` (e.g. `"127.0.0.1:8080"`, `"8080"`, or `":0"`).
std::Result<std::network::TcpListener> std::network::TcpListener::bind(std::string addr) {
    std::string bind_addr = std::network::normalize_listen_addr(addr);
    auto res = std::low::asm<std::network::TcpListenRes>(
        "func() std__network__TcpListenRes {\n  ln, err := net.Listen(\"tcp\", bind_addr)\n  if err != nil {\n    return std__network__TcpListenRes{error: err.Error()}\n  }\n  return std__network__TcpListenRes{raw: ln, addr: ln.Addr().String()}\n}()"
    );
    if (!is_empty(res.error)) {
        return std::error<std::network::TcpListener>(res.error);
    }
    return std::ok(std::network::TcpListener{
        raw: res.raw,
        closed: false,
        addr: res.addr
    });
}

/// Bind and listen for incoming TCP connections on integer `port` (e.g. `8080`).
std::Result<std::network::TcpListener> std::network::TcpListener::bind(int port) {
    if (port < 0 || port > 65535) {
        return std::error<std::network::TcpListener>("network::tcp: invalid port " + std::convert::format_int(port));
    }
    return std::network::TcpListener::bind(std::network::addr_from_port(port));
}

/// Return the bound address string of `self` (useful when bound to `:0`).
std::string addr_str(const std::network::TcpListener* self) => self.addr;

/// Accept the next incoming TCP connection on `self`.
std::Result<std::network::TcpStream> accept(std::network::TcpListener* self) {
    if (self.closed) {
        return std::error<std::network::TcpStream>("network::tcp: listener is closed");
    }
    auto res = std::low::asm<std::network::TcpConnRes>(
        "func() std__network__TcpConnRes {\n  ln, ok := self.raw.(net.Listener)\n  if !ok || ln == nil {\n    return std__network__TcpConnRes{error: \"invalid tcp listener\"}\n  }\n  conn, err := ln.Accept()\n  if err != nil {\n    return std__network__TcpConnRes{error: err.Error()}\n  }\n  raddr := \"\"\n  laddr := \"\"\n  if conn.RemoteAddr() != nil { raddr = conn.RemoteAddr().String() }\n  if conn.LocalAddr() != nil { laddr = conn.LocalAddr().String() }\n  return std__network__TcpConnRes{raw: conn, remote_addr: raddr, local_addr: laddr}\n}()"
    );
    if (!is_empty(res.error)) {
        return std::error<std::network::TcpStream>(res.error);
    }
    return std::ok(std::network::TcpStream{
        raw: res.raw,
        closed: false,
        remote_addr: res.remote_addr,
        local_addr: res.local_addr
    });
}

/// Close the TCP listener, unblocking any concurrent `accept` calls.
std::Result<bool> close(std::network::TcpListener* self) {
    if (self.closed) {
        return std::ok(true);
    }
    self.closed = true;
    std::string err_msg = std::low::asm<std::string>(
        "func() string {\n  ln, ok := self.raw.(net.Listener)\n  if !ok || ln == nil { return \"\" }\n  if err := ln.Close(); err != nil { return err.Error() }\n  return \"\"\n}()"
    );
    if (!is_empty(err_msg)) {
        return std::error<bool>(err_msg);
    }
    return std::ok(true);
}

/// Open an outbound TCP connection to `addr` (e.g. `"127.0.0.1:8080"`).
std::Result<std::network::TcpStream> std::network::TcpStream::connect(std::string addr) {
    auto res = std::low::asm<std::network::TcpConnRes>(
        "func() std__network__TcpConnRes {\n  conn, err := net.Dial(\"tcp\", addr)\n  if err != nil {\n    return std__network__TcpConnRes{error: err.Error()}\n  }\n  raddr := \"\"\n  laddr := \"\"\n  if conn.RemoteAddr() != nil { raddr = conn.RemoteAddr().String() }\n  if conn.LocalAddr() != nil { laddr = conn.LocalAddr().String() }\n  return std__network__TcpConnRes{raw: conn, remote_addr: raddr, local_addr: laddr}\n}()"
    );
    if (!is_empty(res.error)) {
        return std::error<std::network::TcpStream>(res.error);
    }
    return std::ok(std::network::TcpStream{
        raw: res.raw,
        closed: false,
        remote_addr: res.remote_addr,
        local_addr: res.local_addr
    });
}

/// Read up to `max_bytes` from `self`. Returns empty slice on clean EOF.
std::Result<uchar[]> read_some(std::network::TcpStream* self, int max_bytes) {
    if (self.closed) {
        return std::error<uchar[]>("network::tcp: stream is closed");
    }
    int limit = max_bytes;
    if (limit <= 0) {
        limit = 4096;
    }
    auto res = std::low::asm<std::network::TcpReadRes>(
        "func() std__network__TcpReadRes {\n  conn, ok := self.raw.(net.Conn)\n  if !ok || conn == nil {\n    return std__network__TcpReadRes{error: \"invalid tcp stream\"}\n  }\n  buf := make([]uint8, int(limit))\n  n, err := conn.Read(buf)\n  if n > 0 {\n    return std__network__TcpReadRes{data: buf[:n], eof: err == io.EOF}\n  }\n  if err != nil {\n    if err == io.EOF || err.Error() == \"EOF\" {\n      return std__network__TcpReadRes{eof: true}\n    }\n    return std__network__TcpReadRes{error: err.Error()}\n  }\n  return std__network__TcpReadRes{}\n}()"
    );
    if (!is_empty(res.error)) {
        return std::error<uchar[]>(res.error);
    }
    return std::ok(res.data);
}

/// Write the entire `data` slice to `self`, returning the number of bytes written.
std::Result<int> write_bytes(std::network::TcpStream* self, uchar[] data) {
    if (self.closed) {
        return std::error<int>("network::tcp: stream is closed");
    }
    auto res = std::low::asm<std::network::TcpWriteRes>(
        "func() std__network__TcpWriteRes {\n  conn, ok := self.raw.(net.Conn)\n  if !ok || conn == nil {\n    return std__network__TcpWriteRes{error: \"invalid tcp stream\"}\n  }\n  total := 0\n  for total < len(data) {\n    n, err := conn.Write(data[total:])\n    total += n\n    if err != nil {\n      return std__network__TcpWriteRes{count: int32(total), error: err.Error()}\n    }\n  }\n  return std__network__TcpWriteRes{count: int32(total)}\n}()"
    );
    if (!is_empty(res.error)) {
        return std::error<int>(res.error);
    }
    return std::ok(res.count);
}

/// Write UTF-8 string `text` to `self`, returning the number of bytes written.
std::Result<int> write_str(std::network::TcpStream* self, std::string text) {
    if (self.closed) {
        return std::error<int>("network::tcp: stream is closed");
    }
    auto res = std::low::asm<std::network::TcpWriteRes>(
        "func() std__network__TcpWriteRes {\n  conn, ok := self.raw.(net.Conn)\n  if !ok || conn == nil {\n    return std__network__TcpWriteRes{error: \"invalid tcp stream\"}\n  }\n  data := []byte(text)\n  total := 0\n  for total < len(data) {\n    n, err := conn.Write(data[total:])\n    total += n\n    if err != nil {\n      return std__network__TcpWriteRes{count: int32(total), error: err.Error()}\n    }\n  }\n  return std__network__TcpWriteRes{count: int32(total)}\n}()"
    );
    if (!is_empty(res.error)) {
        return std::error<int>(res.error);
    }
    return std::ok(res.count);
}

/// Configure a read deadline on `self` in milliseconds (`ms <= 0` clears deadline).
std::Result<bool> set_read_timeout_ms(std::network::TcpStream* self, int ms) {
    if (self.closed) {
        return std::error<bool>("network::tcp: stream is closed");
    }
    std::string err_msg = std::low::asm<std::string>(
        "func() string {\n  conn, ok := self.raw.(net.Conn)\n  if !ok || conn == nil { return \"invalid tcp stream\" }\n  var dl time.Time\n  if ms > 0 {\n    dl = time.Now().Add(time.Duration(ms) * time.Millisecond)\n  }\n  if err := conn.SetReadDeadline(dl); err != nil { return err.Error() }\n  return \"\"\n}()"
    );
    if (!is_empty(err_msg)) {
        return std::error<bool>(err_msg);
    }
    return std::ok(true);
}

/// Close the TCP stream.
std::Result<bool> close(std::network::TcpStream* self) {
    if (self.closed) {
        return std::ok(true);
    }
    self.closed = true;
    std::string err_msg = std::low::asm<std::string>(
        "func() string {\n  conn, ok := self.raw.(net.Conn)\n  if !ok || conn == nil { return \"\" }\n  if err := conn.Close(); err != nil { return err.Error() }\n  return \"\"\n}()"
    );
    if (!is_empty(err_msg)) {
        return std::error<bool>(err_msg);
    }
    return std::ok(true);
}
